import Foundation

struct LargeFile: Identifiable, Hashable {
    let url: URL
    let size: Int64
    let modified: Date

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    /// Not changed for 3 months or more.
    var isOld: Bool { modified < Calendar.current.date(byAdding: .month, value: -3, to: .now)! }
}

struct LargeFileEngine {
    static let folders = ["Downloads", "Documents", "Desktop", "Movies", "Music", "Pictures"]
    /// Media that Apple's apps manage themselves. Removing files there can break their libraries.
    static let offLimits = ["Music/Music", "Music/iTunes", "Movies/TV", "Pictures/Photo Booth Library"]

    var home = FileManager.default.homeDirectoryForCurrentUser
    var minimumSize: Int64 = 100_000_000
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    private static let keys: Set<URLResourceKey> =
        [.isRegularFileKey, .totalFileAllocatedSizeKey, .contentModificationDateKey]

    func scan() -> (files: [LargeFile], denied: [String]) {
        var files: [LargeFile] = []
        var denied: [String] = []
        for folder in Self.folders {
            let root = home.appending(path: folder, directoryHint: .isDirectory)
            guard FileManager.default.fileExists(atPath: root.path) else { continue }
            if (try? FileManager.default.contentsOfDirectory(atPath: root.path)) == nil {
                denied.append(folder)
                continue
            }
            // Packages (Photos library and the like) are never opened; links are not followed.
            let walker = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: Array(Self.keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while !Task.isCancelled, let url = walker?.nextObject() as? URL {
                if isOffLimits(url) {
                    walker?.skipDescendants()
                } else if let file = largeFile(at: url) {
                    files.append(file)
                }
            }
        }
        files.sort { $0.size > $1.size }
        return (files, denied)
    }

    /// Moves exactly the given files to the Trash. Only call this after the user has confirmed.
    func clean(_ files: [LargeFile]) -> (removed: [LargeFile], failed: [LargeFile]) {
        var removed: [LargeFile] = []
        var failed: [LargeFile] = []
        for file in files {
            do {
                guard isAllowed(file.url) else { throw CocoaError(.fileWriteNoPermission) }
                try moveToTrash(file.url)
                removed.append(file)
            } catch {
                failed.append(file)
            }
        }
        return (removed, failed)
    }

    private func largeFile(at url: URL) -> LargeFile? {
        // Files that only live in iCloud take no space here, so their allocated size leaves them out.
        guard let v = try? url.resourceValues(forKeys: Self.keys), v.isRegularFile == true,
              let size = v.totalFileAllocatedSize, size >= minimumSize else { return nil }
        return LargeFile(url: url, size: Int64(size), modified: v.contentModificationDate ?? .now)
    }

    func isOffLimits(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        return Self.offLimits.contains {
            path == home.appending(path: $0).resolvingSymlinksInPath().path
        }
    }

    /// A file may only be removed if it really is inside an everyday folder and outside the off-limits ones.
    func isAllowed(_ url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().path
        func inside(_ folder: String) -> Bool {
            path.hasPrefix(home.appending(path: folder).resolvingSymlinksInPath().path + "/")
        }
        return Self.folders.contains(where: inside) && !Self.offLimits.contains(where: inside)
    }
}
