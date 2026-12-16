import Photos
import Vision

enum ClutterKind: String, CaseIterable, Identifiable, Sendable {
    case screenshots, snapshots, poor

    var id: Self { self }

    var title: String {
        switch self {
        case .screenshots: "Screenshots"
        case .snapshots: "Snapshots of things"
        case .poor: "Poor shots"
        }
    }

    var note: String {
        switch self {
        case .screenshots: "Labelled as screenshots by Photos."
        case .snapshots: "Looks like receipts, documents, notes or signs. A guess: you may still need some."
        case .poor: "Looks blurry or accidental. A rough guess: check every one."
        }
    }
}

/// Finds screenshots and throwaway pictures in the Photos library. Favorites are never listed.
struct ClutterEngine {
    /// Apple rates pictures from -1 to 1. Below this counts as a poor shot.
    static let poorScore: Float = -0.4

    var progress: (Int, Int) -> Void = { _, _ in }

    static func kind(screenshot: Bool, favorite: Bool, utility: Bool, score: Float) -> ClutterKind? {
        if favorite { return nil }
        if screenshot { return .screenshots }
        if utility { return .snapshots }
        return score < poorScore ? .poor : nil
    }

    /// Apple's on-device picture rating. Needs macOS 15.
    static func rate(_ image: CGImage) -> (utility: Bool, score: Float)? {
        guard #available(macOS 15, *) else { return nil }
        let request = VNCalculateImageAestheticsScoresRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results?.first).map { ($0.isUtility, $0.overallScore) }
    }

    func scan() -> (found: [ClutterKind: [LibraryPhoto]], scanned: Int) {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let assets = PHAsset.fetchAssets(with: .image, options: options)
        var found: [ClutterKind: [LibraryPhoto]] = [:]
        var scanned = 0
        for index in 0..<assets.count {
            if Task.isCancelled { break }
            autoreleasepool {
                let asset = assets.object(at: index)
                let screenshot = asset.mediaSubtypes.contains(.photoScreenshot)
                var rating: (utility: Bool, score: Float) = (false, 0)
                if !screenshot && !asset.isFavorite, let image = PhotoLibraryEngine.image(of: asset, side: 360),
                   let result = Self.rate(image) {
                    rating = result
                }
                if let kind = Self.kind(screenshot: screenshot, favorite: asset.isFavorite,
                                        utility: rating.utility, score: rating.score) {
                    found[kind, default: []].append(LibraryPhoto(
                        id: asset.localIdentifier, date: asset.creationDate ?? .distantPast, favorite: false,
                        pixels: PixelSize(width: asset.pixelWidth, height: asset.pixelHeight)))
                }
                scanned += 1
                progress(index + 1, assets.count)
            }
        }
        return (found, scanned)
    }

    /// Moves the chosen photos to Recently Deleted. macOS asks the user to confirm as well.
    /// Only call this after the user has confirmed in CrapNuke. Returns the IDs removed.
    func clean(_ ids: Set<String>) async -> Set<String> {
        var chosen: [PHAsset] = []
        PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: nil)
            .enumerateObjects { asset, _, _ in
                // A photo made a favorite since the scan stays.
                if !asset.isFavorite { chosen.append(asset) }
            }
        if chosen.isEmpty { return [] }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(chosen as NSArray)
            }
            return Set(chosen.map(\.localIdentifier))
        } catch {
            return []
        }
    }
}
