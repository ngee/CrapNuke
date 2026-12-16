import Foundation

struct InstalledApp: Identifiable, Hashable {
    let url: URL
    let bundleID: String

    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }
}

struct AppPart: Identifiable, Hashable {
    let url: URL
    let size: Int64
    let isApp: Bool

    var id: String { url.path }
}

struct UninstallEngine {
    var home = FileManager.default.homeDirectoryForCurrentUser
    var appFolders = [
        URL(filePath: "/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
    ]
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    /// Places where macOS files an app's data under its unique ID. Only exact matches count.
    private static let leftoverPatterns = [
        "Application Support/%", "Caches/%", "Preferences/%.plist", "Containers/%",
        "Application Scripts/%", "Saved Application State/%.savedState", "Logs/%",
        "HTTPStorages/%", "HTTPStorages/%.binarycookies", "WebKit/%",
        "Cookies/%.binarycookies", "LaunchAgents/%.plist",
    ]

    /// Installed apps, without Apple's own and without CrapNuke.
    func apps() -> [InstalledApp] {
        appFolders.flatMap { bundles(in: $0, depth: 1) }
            .filter { !$0.bundleID.lowercased().hasPrefix("com.apple.") && $0.bundleID != Bundle.main.bundleIdentifier }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The app itself followed by its leftovers.
    func parts(of app: InstalledApp) -> [AppPart] {
        let sizer = JunkEngine()
        var parts = [AppPart(url: app.url, size: sizer.size(of: app.url), isApp: true)]
        // With a second copy installed, the data is still in use.
        guard isSafeID(app.bundleID), apps().filter({ $0.bundleID == app.bundleID }).count == 1 else { return parts }
        for pattern in Self.leftoverPatterns {
            let url = home.appending(path: "Library/" + pattern.replacingOccurrences(of: "%", with: app.bundleID))
            if FileManager.default.fileExists(atPath: url.path) {
                parts.append(AppPart(url: url, size: sizer.size(of: url), isApp: false))
            }
        }
        return parts
    }

    /// Moves the chosen parts to the Trash. Only call this after the user has confirmed.
    func uninstall(_ app: InstalledApp, parts chosen: [AppPart]) -> (removed: [AppPart], failed: [AppPart]) {
        let allowed = apps().contains(app) ? Set(parts(of: app).map(\.url.path)) : []
        var removed: [AppPart] = []
        var failed: [AppPart] = []
        // The app goes first. If it cannot be moved, its data stays untouched.
        let ordered = chosen.filter(\.isApp) + chosen.filter { !$0.isApp }
        for (index, part) in ordered.enumerated() {
            do {
                guard allowed.contains(part.url.path) else { throw CocoaError(.fileWriteNoPermission) }
                try moveToTrash(part.url)
                removed.append(part)
            } catch {
                failed.append(part)
                if part.isApp {
                    failed += ordered.dropFirst(index + 1)
                    break
                }
            }
        }
        return (removed, failed)
    }

    private func bundles(in folder: URL, depth: Int) -> [InstalledApp] {
        let children = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: .skipsHiddenFiles)) ?? []
        return children.flatMap { url -> [InstalledApp] in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values?.isDirectory == true, values?.isSymbolicLink != true else { return [] }
            if url.pathExtension == "app" {
                let info = NSDictionary(contentsOf: url.appending(path: "Contents/Info.plist"))
                guard let id = info?["CFBundleIdentifier"] as? String else { return [] }
                return [InstalledApp(url: url, bundleID: id)]
            }
            return depth > 0 ? bundles(in: url, depth: depth - 1) : []
        }
    }

    /// Guards against an ID that would point somewhere other than the app's own folder.
    private func isSafeID(_ id: String) -> Bool {
        id.contains(".") && !id.contains("/") && !id.hasPrefix(".") && !id.hasSuffix(".")
    }
}
