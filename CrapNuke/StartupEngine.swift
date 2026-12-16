import AppKit

/// A background helper installed for this user (a "launch agent").
struct StartupHelper: Identifiable, Hashable, Sendable {
    let label: String
    /// The program it starts, to help recognize it.
    let program: String
    var enabled: Bool
    /// Plain-language name and what it is for.
    var name = ""
    var purpose = ""

    var id: String { label }
}

struct StartupEngine {
    var folder = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/LaunchAgents")
    var userID = getuid()
    /// Runs launchctl and returns what it printed, or nil if it failed.
    var launchctl: ([String]) -> String? = StartupEngine.run
    /// The name of the installed app with this ID, if there is one.
    var appName: (String) -> String? = {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.deletingPathExtension().lastPathComponent
    }

    func helpers() -> [StartupHelper] {
        let off = disabledLabels()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let helpers = files.filter { $0.pathExtension == "plist" }.compactMap { url -> StartupHelper? in
            guard let info = NSDictionary(contentsOf: url), let label = info["Label"] as? String,
                  isSafe(label) else { return nil }
            let program = (info["Program"] as? String) ?? (info["ProgramArguments"] as? [String])?.first ?? ""
            var helper = StartupHelper(label: label, program: program, enabled: !off.contains(label))
            let ids = (info["AssociatedBundleIdentifiers"] as? [String])
                ?? (info["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? []
            helper.name = friendlyName(label: label, program: program, appIDs: ids)
            helper.purpose = purpose(of: label + " " + program)
            return helper
        }
        let sorted = helpers.sorted { ($0.name.lowercased(), $0.label) < ($1.name.lowercased(), $1.label) }
        // Number helpers that would otherwise look the same.
        let titles = sorted.map { $0.name + $0.purpose }
        return sorted.enumerated().map { index, helper in
            guard titles.filter({ $0 == titles[index] }).count > 1 else { return helper }
            var numbered = helper
            numbered.name += " (\(titles[...index].filter { $0 == titles[index] }.count))"
            return numbered
        }
    }

    private func friendlyName(label: String, program: String, appIDs: [String]) -> String {
        let text = (label + " " + program).lowercased()
        if text.contains("com.google.") { return "Google" }
        if let name = appIDs.lazy.compactMap(appName).first { return name }
        let parts = program.split(separator: "/").map(String.init)
        // The folder under Application Support is usually the product's name.
        if let i = parts.firstIndex(of: "Application Support"), i + 1 < parts.count { return parts[i + 1] }
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        // Otherwise use the maker's part of the ID: com.maker.thing
        let pieces = label.split(separator: ".")
        return String(pieces.count > 1 ? pieces[1] : pieces[0]).capitalized
    }

    private func purpose(of text: String) -> String {
        let text = text.lowercased()
        let meanings = [
            ("uninstall", "Tidies up when you remove the app"),
            ("updat", "Keeps apps up to date"),
            ("keystone", "Keeps apps up to date"),
            ("clean", "Cleans up old files"),
            ("sync", "Keeps files in sync"),
            ("backup", "Makes backups"),
        ]
        return meanings.first { text.contains($0.0) }?.1 ?? "Runs in the background"
    }

    /// Switches a helper on or off from the next login. Only call this after the user has confirmed.
    /// Nothing is deleted or stopped.
    func set(_ label: String, enabled: Bool) -> Bool {
        guard helpers().contains(where: { $0.label == label }) else { return false }
        return launchctl([enabled ? "enable" : "disable", "gui/\(userID)/\(label)"]) != nil
    }

    private func disabledLabels() -> Set<String> {
        let output = launchctl(["print-disabled", "gui/\(userID)"]) ?? ""
        return Set(output.split(separator: "\n").compactMap { line -> String? in
            let parts = line.components(separatedBy: "\"")
            guard parts.count >= 3, parts[2].hasSuffix("disabled") || parts[2].hasSuffix("true") else { return nil }
            return parts[1]
        })
    }

    private func isSafe(_ label: String) -> Bool {
        !label.isEmpty && !label.contains("/") && !label.hasPrefix("com.apple.")
    }

    static func run(_ arguments: [String]) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = Pipe()
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
