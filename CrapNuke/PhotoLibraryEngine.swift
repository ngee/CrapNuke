import AppKit
import Photos
import Vision

struct LibraryPhoto: Identifiable, Hashable, Sendable {
    let id: String
    let date: Date
    let favorite: Bool
    var pixels = PixelSize()
}

struct PixelSize: Hashable, Sendable {
    var width = 0
    var height = 0
    var area: Int { width * height }
    var text: String { area > 0 ? "\(width) × \(height)" : "" }
}

struct LibraryGroup: Identifiable, Sendable {
    let id: String
    let photos: [LibraryPhoto]
}

/// Looks through the Photos library using Apple's own access, never by touching the library's files.
struct PhotoLibraryEngine {
    var similar = SimilarEngine()
    var progress: (Double) -> Void = { _ in }

    /// Shows the macOS permission question the first time.
    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    /// Screenshots are left out. `skipped` counts photos with no picture stored on this Mac.
    func scan() -> (groups: [LibraryGroup], skipped: Int) {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        var photos: [LibraryPhoto] = []
        var assets: [String: PHAsset] = [:]
        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
            if asset.mediaSubtypes.contains(.photoScreenshot) { return }
            photos.append(LibraryPhoto(id: asset.localIdentifier, date: asset.creationDate ?? .distantPast,
                                       favorite: asset.isFavorite,
                                       pixels: PixelSize(width: asset.pixelWidth, height: asset.pixelHeight)))
            assets[asset.localIdentifier] = asset
        }

        var skipped = 0
        let groups = similar.group(photos, progress: progress) { photo in
            guard let asset = assets[photo.id], let image = Self.image(of: asset, side: 512) else {
                skipped += 1
                return nil
            }
            return similar.featurePrint(image)
        }
        return (groups.map { LibraryGroup(id: $0[0].id, photos: $0) }, skipped)
    }

    /// Which ticked photos may go: only from groups where an unticked photo still exists.
    static func removable(_ groups: [LibraryGroup], ticked: Set<String>, existing: Set<String>) -> [String] {
        groups.flatMap { group -> [String] in
            guard group.photos.contains(where: { !ticked.contains($0.id) && existing.contains($0.id) }) else { return [] }
            return group.photos.map(\.id).filter { ticked.contains($0) && existing.contains($0) }
        }
    }

    /// Moves ticked photos to Recently Deleted. macOS asks the user to confirm as well.
    /// Only call this after the user has confirmed in CrapNuke. Returns how many were removed.
    func clean(_ groups: [LibraryGroup], ticked: Set<String>) async -> Int {
        let all = PHAsset.fetchAssets(withLocalIdentifiers: groups.flatMap { $0.photos.map(\.id) }, options: nil)
        var existing: [String: PHAsset] = [:]
        all.enumerateObjects { asset, _, _ in existing[asset.localIdentifier] = asset }
        let chosen = Self.removable(groups, ticked: ticked, existing: Set(existing.keys)).compactMap { existing[$0] }
        if chosen.isEmpty { return 0 }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(chosen as NSArray)
            }
            return chosen.count
        } catch {
            return 0
        }
    }

    /// A picture of the photo from what is stored on this Mac. Nothing is downloaded.
    static func image(of asset: PHAsset, side: CGFloat) -> CGImage? {
        for mode in [PHImageRequestOptionsDeliveryMode.highQualityFormat, .fastFormat] {
            let options = PHImageRequestOptions()
            options.isSynchronous = true
            options.isNetworkAccessAllowed = false
            options.deliveryMode = mode
            var result: CGImage?
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side),
                                                  contentMode: .aspectFit, options: options) { image, _ in
                result = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            if let result { return result }
        }
        return nil
    }
}
