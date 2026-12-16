import Foundation

/// The kinds of junk CrapNuke looks for.
enum JunkCategory: String, CaseIterable, Identifiable {
    case caches, logs, developer, installers, backups, trash

    var id: Self { self }

    /// Safe for Crap Scan's Run button: things that get made again by themselves.
    var isJunk: Bool { self == .caches || self == .logs || self == .developer }

    var title: String {
        switch self {
        case .caches: "App caches"
        case .logs: "Logs"
        case .developer: "Developer leftovers"
        case .installers: "Old installers"
        case .backups: "iPhone and iPad backups"
        case .trash: "Trash"
        }
    }

    var note: String {
        switch self {
        case .caches: "Temporary files. Quit your apps before cleaning."
        case .logs: "Diaries apps keep. Mostly useful for troubleshooting."
        case .developer: "Xcode build files. The next build takes longer."
        case .installers: "Installer files in Downloads and Desktop. Keep any you cannot download again."
        case .backups: "May be the only copy of a phone's data. Tick them one by one."
        case .trash: "Deleted for good. This cannot be undone."
        }
    }

    /// Folders, relative to the home folder, whose contents belong to this category.
    var folders: [String] {
        switch self {
        case .caches: ["Library/Caches"]
        case .logs: ["Library/Logs"]
        case .developer: [
            "Library/Developer/Xcode/DerivedData",
            "Library/Developer/Xcode/iOS DeviceSupport",
            "Library/Developer/CoreSimulator/Caches",
        ]
        case .installers: ["Downloads", "Desktop"]
        case .backups: ["Library/Application Support/MobileSync/Backup"]
        case .trash: [".Trash"]
        }
    }
}

struct JunkItem: Identifiable, Hashable {
    let url: URL
    let category: JunkCategory
    let size: Int64
    /// A readable name, where the file name says nothing.
    var label: String?

    var id: String { url.path }
    var name: String { label ?? url.lastPathComponent }
}

struct ScanResult {
    var items: [JunkItem] = []
    /// Categories macOS did not let us read.
    var denied: Set<JunkCategory> = []
}

struct CleanResult {
    var removed: [JunkItem] = []
    var failed: [JunkItem] = []
}

struct JunkEngine {
    var home = FileManager.default.homeDirectoryForCurrentUser
    /// How ordinary junk is removed: into the Trash, so it can be restored.
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    func scan() -> ScanResult {
        var result = ScanResult()
        for category in JunkCategory.allCases {
            for folder in category.folders {
                let root = home.appending(path: folder, directoryHint: .isDirectory)
                guard FileManager.default.fileExists(atPath: root.path) else { continue }
                do {
                    let children = try FileManager.default.contentsOfDirectory(
                        at: root, includingPropertiesForKeys: [.isSymbolicLinkKey])
                    for url in children where !Task.isCancelled && isCandidate(url, category) {
                        let size = size(of: url)
                        if size > 0 || category == .trash {
                            result.items.append(JunkItem(url: url, category: category, size: size,
                                                         label: category == .backups ? backupName(url) : nil))
                        }
                    }
                } catch {
                    result.denied.insert(category)
                }
            }
        }
        result.items.sort { $0.size > $1.size }
        return result
    }

    /// Removes exactly the given items. Only call this after the user has confirmed.
    func clean(_ items: [JunkItem]) -> CleanResult {
        var result = CleanResult()
        // The Trash goes first, so junk moved there afterwards can still be restored.
        let ordered = items.filter { $0.category == .trash } + items.filter { $0.category != .trash }
        for item in ordered {
            guard isInsideAllowedFolder(item), item.category == .trash || isCandidate(item.url, item.category) else {
                result.failed.append(item)
                continue
            }
            do {
                if item.category == .trash {
                    try FileManager.default.removeItem(at: item.url)
                } else {
                    try moveToTrash(item.url)
                }
                result.removed.append(item)
            } catch {
                result.failed.append(item)
            }
        }
        return result
    }

    private func isCandidate(_ url: URL, _ category: JunkCategory) -> Bool {
        if category == .trash { return url.lastPathComponent != ".DS_Store" }
        // In your own folders, only installer files count.
        if category == .installers && !["dmg", "pkg", "xip"].contains(url.pathExtension.lowercased()) { return false }
        if category == .backups {
            return FileManager.default.fileExists(atPath: url.appending(path: "Info.plist").path)
        }
        // Links could point anywhere, and macOS manages Apple's own caches.
        if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { return false }
        let name = url.lastPathComponent
        return !(name.hasPrefix("com.apple.") || name == "CloudKit" || name == ".DS_Store")
    }

    private func backupName(_ url: URL) -> String {
        let info = NSDictionary(contentsOf: url.appending(path: "Info.plist"))
        let device = info?["Device Name"] as? String ?? "Unknown device"
        guard let date = info?["Last Backup Date"] as? Date else { return device }
        return "\(device), backed up \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    /// An item may only be removed if it sits directly inside one of its category's folders.
    private func isInsideAllowedFolder(_ item: JunkItem) -> Bool {
        let parent = item.url.deletingLastPathComponent().standardizedFileURL.path
        return item.category.folders.contains {
            home.appending(path: $0).standardizedFileURL.path == parent
        }
    }

    func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let values = try? url.resourceValues(forKeys: keys), values.isSymbolicLink != true else { return 0 }
        if values.isDirectory != true { return Int64(values.totalFileAllocatedSize ?? 0) }

        var total: Int64 = 0
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        while !Task.isCancelled, let file = walker?.nextObject() as? URL {
            if let v = try? file.resourceValues(forKeys: keys), v.isRegularFile == true {
                total += Int64(v.totalFileAllocatedSize ?? 0)
            }
        }
        return total
    }
}
