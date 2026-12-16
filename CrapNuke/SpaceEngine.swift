import Foundation

struct SpaceNode: Identifiable, Sendable {
    let url: URL
    let name: String
    var size: Int64
    /// Folders you can open. Packages such as apps and photo libraries count as single items.
    var isFolder = false
    /// Stands for many small items lumped together.
    var isRest = false
    /// Is, or holds, a photo, music or TV library.
    var hasLibrary = false
    var children: [SpaceNode] = []

    var id: String { isRest ? url.path + "/*rest" : url.path }

    /// Takes a removed item out of the tree and corrects the sizes above it.
    mutating func remove(_ id: String) -> Int64 {
        if let i = children.firstIndex(where: { $0.id == id }) {
            let freed = children.remove(at: i).size
            size -= freed
            return freed
        }
        for i in children.indices where id.hasPrefix(children[i].url.path + "/") {
            let freed = children[i].remove(id)
            size -= freed
            return freed
        }
        return 0
    }
}

struct SpaceEngine {
    var home = FileManager.default.homeDirectoryForCurrentUser
    /// Items smaller than this are lumped together.
    var detail: Int64 = 1_000_000
    var includeCloud = false
    /// Called with a rough share of the scan finished, from 0 to 1.
    var progress: (Double) -> Void = { _ in }
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    private static let libraryTypes: Set<String> =
        ["photoslibrary", "musiclibrary", "tvlibrary", "photolibrary", "aplibrary", "migratedphotolibrary"]
    private static let keys: Set<URLResourceKey> =
        [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey]

    /// Measures the home folder. Returns the tree and how many folders macOS would not open.
    func scan() -> (root: SpaceNode, blocked: Int) {
        var blocked = 0
        let root = node(at: home, blocked: &blocked, span: 0...1, depth: 0)
        return (root, blocked)
    }

    private func isCloud(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if path.hasSuffix("/Library/CloudStorage") || path.hasSuffix("/Library/Mobile Documents") { return true }
        // Older sync apps keep their folder directly in the home folder.
        let inHome = url.deletingLastPathComponent().standardizedFileURL.path == home.standardizedFileURL.path
        return inHome && ["Dropbox", "OneDrive", "Google Drive"].contains { url.lastPathComponent.hasPrefix($0) }
    }

    /// `span` is this folder's slice of the progress bar; only the top levels report it.
    private func node(at url: URL, blocked: inout Int, span: ClosedRange<Double>, depth: Int) -> SpaceNode {
        let v = try? url.resourceValues(forKeys: Self.keys)
        var node = SpaceNode(url: url, name: url.lastPathComponent, size: 0)
        node.hasLibrary = Self.libraryTypes.contains(url.pathExtension.lowercased())
        if v?.isSymbolicLink == true || Task.isCancelled { return node }
        guard v?.isDirectory == true else {
            node.size = Int64(v?.totalFileAllocatedSize ?? 0)
            return node
        }
        if !includeCloud && isCloud(url) { return node }
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: Array(Self.keys)) else {
            blocked += 1
            return node
        }
        var rest: Int64 = 0
        let step = (span.upperBound - span.lowerBound) / Double(max(children.count, 1))
        for (index, child) in children.enumerated() {
            let start = span.lowerBound + step * Double(index)
            let n = self.node(at: child, blocked: &blocked, span: start...(start + step), depth: depth + 1)
            if depth < 3 { progress(start + step) }
            node.size += n.size
            node.hasLibrary = node.hasLibrary || n.hasLibrary
            if n.size >= detail { node.children.append(n) } else { rest += n.size }
        }
        if v?.isPackage == true {
            node.children = []
        } else {
            node.isFolder = true
            if rest > 0 {
                node.children.append(SpaceNode(url: url, name: "Smaller items", size: rest, isRest: true))
            }
            node.children.sort { $0.size > $1.size }
        }
        return node
    }

    /// Only ordinary files and folders inside the everyday folders may be removed.
    func mayRemove(_ node: SpaceNode) -> Bool {
        guard !node.isRest, !node.hasLibrary else { return false }
        let path = node.url.resolvingSymlinksInPath().path
        func full(_ folder: String) -> String { home.appending(path: folder).resolvingSymlinksInPath().path }
        let inEveryday = LargeFileEngine.folders.contains { path.hasPrefix(full($0) + "/") }
        let offLimits = LargeFileEngine.offLimits.contains { path == full($0) || path.hasPrefix(full($0) + "/") }
        let insideLibrary = node.url.deletingLastPathComponent().pathComponents.contains {
            Self.libraryTypes.contains(($0 as NSString).pathExtension.lowercased())
        }
        return inEveryday && !offLimits && !insideLibrary
    }

    /// Moves one item to the Trash. Only call this after the user has confirmed.
    func trash(_ item: SpaceNode) throws {
        // Look again: the folder may have changed since the scan.
        var blocked = 0
        let fresh = node(at: item.url, blocked: &blocked, span: 0...1, depth: 3)
        guard blocked == 0, mayRemove(fresh) else { throw CocoaError(.fileWriteNoPermission) }
        try moveToTrash(item.url)
    }
}
