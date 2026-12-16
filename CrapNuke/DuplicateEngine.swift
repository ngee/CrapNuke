import CryptoKit
import Foundation

struct DuplicateFile: Identifiable, Hashable, Sendable {
    let url: URL
    let size: Int64
    let created: Date

    var id: String { url.path }
}

/// Files with identical contents.
struct DuplicateGroup: Identifiable, Sendable {
    let id: String
    let files: [DuplicateFile]
}

struct DuplicateEngine {
    var places = LargeFileEngine()
    var minimumSize: Int64 = 1_000_000
    var progress: (Double) -> Void = { _ in }
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    func scan() -> [DuplicateGroup] {
        // Only files of equal size can be identical; then compare the start, then everything.
        let sameSize = Dictionary(grouping: candidates(), by: \.size).values.filter { $0.count > 1 }
        let likely = sameSize.flatMap { files in
            Array(Dictionary(grouping: files) { hash($0.url, limit: 65_536) ?? $0.id }.values)
        }.filter { $0.count > 1 }

        let total = max(likely.joined().reduce(0) { $0 + $1.size }, 1)
        var done: Int64 = 0
        var groups: [DuplicateGroup] = []
        for files in likely {
            var byContent: [String: [DuplicateFile]] = [:]
            for file in files {
                if let key = hash(file.url) { byContent[key, default: []].append(file) }
                done += file.size
                progress(Double(done) / Double(total))
            }
            for (key, same) in byContent where same.count > 1 {
                // Oldest first: that is the one suggested to keep.
                groups.append(DuplicateGroup(id: key, files: same.sorted { ($0.created, $0.id) < ($1.created, $1.id) }))
            }
        }
        return groups.sorted { $0.files[0].size * Int64($0.files.count - 1) > $1.files[0].size * Int64($1.files.count - 1) }
    }

    /// Moves ticked copies to the Trash. Only call this after the user has confirmed.
    /// A group is left alone unless an unticked, still identical copy remains.
    func clean(_ groups: [DuplicateGroup], ticked: Set<String>) -> (removed: [DuplicateFile], failed: [DuplicateFile]) {
        var removed: [DuplicateFile] = []
        var failed: [DuplicateFile] = []
        for group in groups {
            let chosen = group.files.filter { ticked.contains($0.id) }
            if chosen.isEmpty { continue }
            let keeperExists = group.files.contains { !ticked.contains($0.id) && hash($0.url) == group.id }
            for file in chosen {
                do {
                    guard keeperExists, places.isAllowed(file.url), hash(file.url) == group.id else {
                        throw CocoaError(.fileWriteNoPermission)
                    }
                    try moveToTrash(file.url)
                    removed.append(file)
                } catch {
                    failed.append(file)
                }
            }
        }
        return (removed, failed)
    }

    private func candidates() -> [DuplicateFile] {
        let keys: Set<URLResourceKey> =
            [.isRegularFileKey, .fileSizeKey, .creationDateKey, .fileResourceIdentifierKey]
        var files: [DuplicateFile] = []
        // The same file can be reached by two names; count it once.
        var seen = Set<NSObject>()
        for folder in LargeFileEngine.folders {
            let walker = FileManager.default.enumerator(
                at: places.home.appending(path: folder, directoryHint: .isDirectory),
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while !Task.isCancelled, let url = walker?.nextObject() as? URL {
                if places.isOffLimits(url) { walker?.skipDescendants(); continue }
                guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true,
                      let size = v.fileSize, size >= minimumSize, isDownloaded(url) else { continue }
                if let id = v.fileResourceIdentifier as? NSObject, !seen.insert(id).inserted { continue }
                files.append(DuplicateFile(url: url, size: Int64(size), created: v.creationDate ?? .now))
            }
        }
        return files
    }

    /// Reading a cloud-only file would download it, so those are skipped.
    private func isDownloaded(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) == 0
    }

    private func hash(_ url: URL, limit: Int = .max) -> String? {
        guard isDownloaded(url), let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        var left = limit
        while left > 0 {
            if Task.isCancelled { return nil }
            let more: Bool? = autoreleasepool {
                do {
                    guard let data = try handle.read(upToCount: min(left, 4_194_304)), !data.isEmpty else { return false }
                    hasher.update(data: data)
                    left -= data.count
                    return true
                } catch {
                    return nil
                }
            }
            guard let more else { return nil }
            if !more { break }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
