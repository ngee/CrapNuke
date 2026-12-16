import AppKit

struct Orphan: Identifiable, Hashable, Sendable {
    let url: URL
    let appID: String
    let size: Int64

    var id: String { url.path }
}

/// Guesses at files left by apps that are no longer installed. It errs on the side of leaving things alone.
struct OrphanEngine {
    var home = FileManager.default.homeDirectoryForCurrentUser
    /// IDs of everything known to be installed or running.
    var knownIDs: () -> [String] = OrphanEngine.systemIDs
    var isInstalled: (String) -> Bool = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    var now = Date.now

    private static let folders = [
        ("Application Support", ""), ("Caches", ""), ("Preferences", ".plist"), ("Logs", ""),
        ("Saved Application State", ".savedState"), ("HTTPStorages", ""), ("WebKit", ""),
    ]
    private static let starts: Set<String> = ["com", "org", "net", "io", "de", "ch", "app", "co", "me", "uk", "fr", "at"]

    func scan() -> [Orphan] {
        // Anything from a maker with something still installed is left alone.
        let makers = Set(knownIDs().compactMap { maker($0) })
        let sizer = JunkEngine()
        var found: [Orphan] = []
        for (folder, suffix) in Self.folders {
            let root = home.appending(path: "Library/" + folder)
            let children = (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isSymbolicLinkKey])) ?? []
            for url in children where !Task.isCancelled {
                var name = url.lastPathComponent
                if !suffix.isEmpty {
                    guard name.hasSuffix(suffix) else { continue }
                    name.removeLast(suffix.count)
                }
                guard looksLikeAppID(name), let maker = maker(name), !makers.contains(maker), !isKnown(name) else { continue }
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isSymbolicLinkKey])
                // Recently changed means something is probably still using it.
                guard values?.isSymbolicLink != true, let changed = values?.contentModificationDate,
                      now.timeIntervalSince(changed) > 30 * 86400 else { continue }
                found.append(Orphan(url: url, appID: name, size: sizer.size(of: url)))
            }
        }
        return found.sorted { ($0.appID.lowercased(), $0.id) < ($1.appID.lowercased(), $1.id) }
    }

    /// Moves the chosen leftovers to the Trash. Only call this after the user has confirmed.
    func clean(_ chosen: [Orphan]) -> (removed: [Orphan], failed: [Orphan]) {
        let current = Set(scan().map(\.id))
        var removed: [Orphan] = []
        var failed: [Orphan] = []
        for item in chosen {
            do {
                guard current.contains(item.id) else { throw CocoaError(.fileWriteNoPermission) }
                try moveToTrash(item.url)
                removed.append(item)
            } catch {
                failed.append(item)
            }
        }
        return (removed, failed)
    }

    private func looksLikeAppID(_ name: String) -> Bool {
        let parts = name.split(separator: ".")
        let lower = name.lowercased()
        return parts.count >= 3 && Self.starts.contains(parts[0].lowercased()) && !name.contains(" ")
            && !lower.hasPrefix("com.apple.") && !lower.hasPrefix("io.github.crapnuke")
    }

    private func maker(_ id: String) -> String? {
        let parts = id.lowercased().split(separator: ".")
        return parts.count >= 2 ? parts.prefix(2).joined(separator: ".") : nil
    }

    /// Checks the ID and its shorter forms, which catches helpers of installed apps.
    private func isKnown(_ id: String) -> Bool {
        var parts = id.split(separator: ".")
        while parts.count >= 3 {
            if isInstalled(parts.joined(separator: ".")) { return true }
            parts.removeLast()
        }
        return false
    }

    static func systemIDs() -> [String] {
        var ids = UninstallEngine().apps().map(\.bundleID)
        ids += NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        // Background tools without an app of their own.
        let home = FileManager.default.homeDirectoryForCurrentUser
        for folder in [home.appending(path: "Library/LaunchAgents"), URL(filePath: "/Library/LaunchAgents"),
                       URL(filePath: "/Library/LaunchDaemons")] {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            ids += files.filter { $0.hasSuffix(".plist") }.map { String($0.dropLast(6)) }
        }
        return ids
    }
}
