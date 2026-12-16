import AppKit

struct BrowserItem: Identifiable, Hashable, Sendable {
    enum Kind: String, CaseIterable { case cache = "Cache", history = "History", cookies = "Cookies" }

    let browser: String
    let bundleID: String
    let kind: Kind
    let urls: [URL]
    let size: Int64

    var id: String { browser + kind.rawValue }
}

/// Finds browser caches, history and cookies. Bookmarks and passwords are never touched.
struct BrowserEngine {
    var home = FileManager.default.homeDirectoryForCurrentUser
    var isRunning: (String) -> Bool = { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }
    var moveToTrash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    private static let chromium = [
        ("Google Chrome", "com.google.Chrome", "Google/Chrome"),
        ("Microsoft Edge", "com.microsoft.edgemac", "Microsoft Edge"),
        ("Brave", "com.brave.Browser", "BraveSoftware/Brave-Browser"),
    ]

    func scan() -> (items: [BrowserItem], blocked: [String]) {
        var items: [BrowserItem] = []
        var blocked: [String] = []
        func add(_ browser: String, _ id: String, _ kind: BrowserItem.Kind, _ urls: [URL]) {
            let found = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
            if found.isEmpty { return }
            let sizer = JunkEngine()
            items.append(BrowserItem(browser: browser, bundleID: id, kind: kind, urls: found,
                                     size: found.reduce(0) { $0 + sizer.size(of: $1) }))
        }
        func with(_ file: URL, _ suffixes: [String]) -> [URL] {
            [file] + suffixes.map { URL(filePath: file.path + $0) }
        }

        for (name, id, folder) in Self.chromium {
            let data = home.appending(path: "Library/Application Support/" + folder)
            let profiles = children(of: data).filter {
                $0.lastPathComponent == "Default" || $0.lastPathComponent.hasPrefix("Profile ")
            }
            add(name, id, .cache, children(of: home.appending(path: "Library/Caches/" + folder)))
            add(name, id, .history, profiles.flatMap { with($0.appending(path: "History"), ["-journal"]) })
            add(name, id, .cookies, profiles.flatMap {
                with($0.appending(path: "Cookies"), ["-journal"]) + with($0.appending(path: "Network/Cookies"), ["-journal"])
            })
        }

        // Firefox keeps history in the same file as bookmarks, so its history is left alone.
        let firefox = children(of: home.appending(path: "Library/Application Support/Firefox/Profiles"))
        add("Firefox", "org.mozilla.firefox", .cache, children(of: home.appending(path: "Library/Caches/Firefox/Profiles")))
        add("Firefox", "org.mozilla.firefox", .cookies, firefox.flatMap {
            with($0.appending(path: "cookies.sqlite"), ["-wal", "-shm"])
        })

        let safari = home.appending(path: "Library/Safari")
        if FileManager.default.fileExists(atPath: safari.path) {
            if (try? FileManager.default.contentsOfDirectory(atPath: safari.path)) == nil {
                blocked.append("Safari")
            } else {
                add("Safari", "com.apple.Safari", .history, with(safari.appending(path: "History.db"), ["-wal", "-shm"]))
            }
        }
        return (items, blocked)
    }

    /// Moves the chosen data to the Trash. Only call this after the user has confirmed.
    /// A browser that is still open is skipped, as removing its files then can damage them.
    func clean(_ chosen: [BrowserItem]) -> (removed: [BrowserItem], failed: [BrowserItem], running: Set<String>) {
        let current = Dictionary(uniqueKeysWithValues: scan().items.map { ($0.id, $0) })
        var removed: [BrowserItem] = []
        var failed: [BrowserItem] = []
        var running: Set<String> = []
        for item in chosen {
            guard let fresh = current[item.id] else { failed.append(item); continue }
            if isRunning(fresh.bundleID) {
                running.insert(fresh.browser)
                continue
            }
            var ok = true
            for url in fresh.urls {
                do { try moveToTrash(url) } catch { ok = false }
            }
            if ok { removed.append(fresh) } else { failed.append(fresh) }
        }
        return (removed, failed, running)
    }

    private func children(of folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent != ".DS_Store" }
    }
}
