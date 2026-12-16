import Observation
import SwiftUI

@main
struct CrapNukeApp: App {
    @AppStorage("menuBarMonitor") private var showMonitor = true
    @State private var monitor = MenuMonitor()

    var body: some Scene {
        Window("CrapNuke", id: "main") {
            ContentView()
                .frame(minWidth: 900, minHeight: 620)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra(isInserted: $showMonitor) {
            MonitorMenu(monitor: monitor)
        } label: {
            Text("☢︎ \(Int(monitor.stats.cpu * 100))%")
        }
    }
}

/// Reads the system every few seconds for the menu bar.
@MainActor
@Observable
final class MenuMonitor {
    private(set) var stats = SystemStats()

    init() {
        Task { [weak self] in
            var reader = SystemMonitor()
            while let self {
                self.stats = reader.read()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }
}

struct MonitorMenu: View {
    let monitor: MenuMonitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("Processor: \(Int(monitor.stats.cpu * 100))%")
        Text("Memory: \(Int(monitor.stats.memory * 100))%")
        Text("Disk: \(Int(monitor.stats.disk * 100))% full")
        Divider()
        Button("Open CrapNuke") {
            openWindow(id: "main")
            NSApplication.shared.activate()
        }
        Button("Quit CrapNuke") { NSApplication.shared.terminate(nil) }
    }
}
