import AppKit
import Observation

@MainActor
@Observable
final class UninstallModel {
    enum Phase { case idle, busy, list, detail }

    private(set) var phase = Phase.idle
    private(set) var apps: [InstalledApp] = []
    private(set) var app: InstalledApp?
    private(set) var parts: [AppPart] = []
    private(set) var message: String?
    var ticked: Set<String> = []

    var selected: [AppPart] { parts.filter { ticked.contains($0.id) } }

    func scan() async {
        phase = .busy
        message = nil
        await reload()
    }

    func choose(_ chosen: InstalledApp) async {
        phase = .busy
        message = nil
        parts = await Task.detached { UninstallEngine().parts(of: chosen) }.value
        app = chosen
        // The user picked this app on purpose, so its parts start ticked.
        ticked = Set(parts.map(\.id))
        phase = .detail
    }

    func back() {
        message = nil
        phase = .list
    }

    var isRunning: Bool {
        guard let app else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
    }

    /// Asks the app to quit, the same as choosing Quit in the app. It is never forced.
    /// Call only after the user has agreed. Returns true once it has closed.
    func quit() async -> Bool {
        guard let app else { return false }
        message = "Quitting \(app.name)…"
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).forEach { $0.terminate() }
        for _ in 0..<20 where isRunning {
            try? await Task.sleep(for: .milliseconds(250))
        }
        message = isRunning ? "\(app.name) did not quit. Quit it yourself, then press Uninstall again." : nil
        return !isRunning
    }

    /// Call only from the confirmation dialog.
    func uninstall(_ chosen: [AppPart]) async {
        guard phase == .detail, let app, !chosen.isEmpty else { return }
        if isRunning {
            message = "\(app.name) started again. Press Uninstall once more."
            return
        }
        phase = .busy
        let outcome = await Task.detached { UninstallEngine().uninstall(app, parts: chosen) }.value
        var report = "\(app.name): moved \(outcome.removed.count) item(s) to the Trash."
        if !outcome.failed.isEmpty {
            report += " Could not move: " + outcome.failed.map(\.url.lastPathComponent).joined(separator: ", ")
                + ". macOS may require an administrator or Full Disk Access."
        }
        await reload()
        message = report
    }

    private func reload() async {
        apps = await Task.detached { UninstallEngine().apps() }.value
        app = nil
        parts = []
        ticked = []
        phase = .list
    }
}
