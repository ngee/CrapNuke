import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Finds photos that look nearly the same, using Apple's image comparison on this Mac.
struct SimilarEngine {
    var places = LargeFileEngine()
    var minimumSize: Int64 = 100_000
    /// Smaller is stricter.
    var threshold: Float = 0.35
    var progress: (Double) -> Void = { _ in }
    /// Called with how many photos are done, out of how many.
    var counted: (Int, Int) -> Void = { _, _ in }
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    private static let types: Set<String> = ["jpg", "jpeg", "png", "heic", "tif", "tiff"]

    func scan() -> [DuplicateGroup] {
        return group(photos(), progress: progress) { file in
            thumbnail(file.url).flatMap(featurePrint)
        }.map { DuplicateGroup(id: $0[0].id, files: $0) }
    }

    /// Puts look-alikes together and returns the groups of two or more.
    func group<Item>(_ items: [Item], progress: (Double) -> Void,
                     print: (Item) -> VNFeaturePrintObservation?) -> [[Item]] {
        var groups: [(print: VNFeaturePrintObservation, items: [Item])] = []
        for (index, item) in items.enumerated() {
            if Task.isCancelled { return [] }
            autoreleasepool {
                guard let fingerprint = print(item) else { return }
                // Only recent groups are compared: similar shots are taken close together.
                // Compared with the first photo of a group, so groups cannot drift apart.
                for i in groups.indices.suffix(60).reversed() {
                    var distance = Float.greatestFiniteMagnitude
                    if (try? groups[i].print.computeDistance(&distance, to: fingerprint)) != nil, distance < threshold {
                        groups[i].items.append(item)
                        return
                    }
                }
                groups.append((fingerprint, [item]))
            }
            counted(index + 1, items.count)
            progress(Double(index + 1) / Double(items.count))
        }
        return groups.filter { $0.items.count > 1 }.map(\.items)
    }

    /// Moves ticked photos to the Trash. Only call this after the user has confirmed.
    /// A group is left alone unless an unticked photo in it still exists.
    func clean(_ groups: [DuplicateGroup], ticked: Set<String>) -> (removed: [DuplicateFile], failed: [DuplicateFile]) {
        var removed: [DuplicateFile] = []
        var failed: [DuplicateFile] = []
        for group in groups {
            let chosen = group.files.filter { ticked.contains($0.id) }
            if chosen.isEmpty { continue }
            let keeper = group.files.contains { !ticked.contains($0.id) && unchanged($0) }
            for file in chosen {
                do {
                    guard keeper, places.isAllowed(file.url), unchanged(file) else { throw CocoaError(.fileWriteNoPermission) }
                    try moveToTrash(file.url)
                    removed.append(file)
                } catch {
                    failed.append(file)
                }
            }
        }
        return (removed, failed)
    }

    private func unchanged(_ file: DuplicateFile) -> Bool {
        let values = try? URL(filePath: file.url.path).resourceValues(forKeys: [.fileSizeKey])
        return values?.fileSize.map(Int64.init) == file.size
    }

    private func photos() -> [DuplicateFile] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .creationDateKey]
        var found: [DuplicateFile] = []
        for folder in LargeFileEngine.folders {
            let walker = FileManager.default.enumerator(
                at: places.home.appending(path: folder, directoryHint: .isDirectory),
                includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while !Task.isCancelled, let url = walker?.nextObject() as? URL {
                if places.isOffLimits(url) { walker?.skipDescendants(); continue }
                // Screenshots look alike without being the same picture.
                let name = url.lastPathComponent
                guard Self.types.contains(url.pathExtension.lowercased()),
                      !name.hasPrefix("Screenshot"), !name.hasPrefix("Screen Shot"), !name.hasPrefix("Bildschirmfoto"),
                      let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true,
                      let size = v.fileSize, size >= minimumSize, isDownloaded(url) else { continue }
                found.append(DuplicateFile(url: url, size: Int64(size), created: v.creationDate ?? .now))
            }
        }
        return found.sorted { ($0.created, $0.id) < ($1.created, $1.id) }
    }

    private func isDownloaded(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) == 0
    }

    private func thumbnail(_ url: URL) -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary
        return CGImageSourceCreateWithURL(url as CFURL, nil)
            .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
    }

    func featurePrint(_ image: CGImage) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return request.results?.first
    }
}
