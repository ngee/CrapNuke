import SwiftUI

struct SpeedView: View {
    @State private var stats = SystemStats()
    @State private var helpers: [StartupHelper] = []
    @State private var pending: StartupHelper?
    @State private var confirming = false
    @State private var message: String?
    @AppStorage("menuBarMonitor") private var showMonitor = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Speed").font(.largeTitle.bold())
                Spacer()
                Toggle("Show in menu bar", isOn: $showMonitor).toggleStyle(.switch)
            }

            HStack(spacing: 24) {
                gauge("Processor", stats.cpu, "in use right now")
                gauge("Memory", stats.memory, amount(stats.memoryUsed, of: stats.memoryTotal, style: .memory))
                gauge("Disk", stats.disk, amount(stats.diskUsed, of: stats.diskTotal, style: .file))
            }
            .frame(maxWidth: .infinity)

            Text("Startup helpers").font(.title2.bold())
            Text("A switched-off helper stays off from your next login. Nothing is deleted.")
                .font(.caption)
            if let message {
                Text(message).font(.headline)
            }
            if helpers.isEmpty {
                Text("No startup helpers are installed for your account.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(helpers) { row($0) }
                    }
                }
            }
            Button("Open Login Items in System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Both stop when the page is closed.
        .task { helpers = await Task.detached { StartupEngine().helpers() }.value }
        .task {
            var monitor = SystemMonitor()
            _ = monitor.read()
            var pause = Duration.milliseconds(500)
            while !Task.isCancelled {
                try? await Task.sleep(for: pause)
                stats = monitor.read()
                pause = .seconds(2)
            }
        }
        .alert("Switch \(pending?.enabled == true ? "off" : "on") this helper?",
               isPresented: $confirming, presenting: pending) { helper in
            Button("Cancel", role: .cancel) {}
            Button(helper.enabled ? "Switch Off" : "Switch On") { change(helper) }
        } message: { helper in
            Text("\(helper.name): \(helper.purpose.lowercased()).\n\n" + (helper.enabled
                ? "Its app may stop updating or syncing in the background. You can switch it back on here."
                : "It may run in the background again from your next login."))
        }
    }

    private func change(_ helper: StartupHelper) {
        let wanted = !helper.enabled
        Task {
            let (ok, fresh) = await Task.detached {
                let engine = StartupEngine()
                return (engine.set(helper.label, enabled: wanted), engine.helpers())
            }.value
            helpers = fresh
            message = ok ? "Switched \(wanted ? "on" : "off"). Takes full effect at your next login."
                         : "macOS did not allow that change."
        }
    }

    private func amount(_ used: Int64, of total: Int64, style: ByteCountFormatter.CountStyle) -> String {
        "\(ByteCountFormatter.string(fromByteCount: used, countStyle: style)) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: style))"
    }

    private func gauge(_ title: String, _ value: Double, _ detail: String) -> some View {
        VStack(spacing: 10) {
            ProgressRing(value: value)
            Text(title).font(.headline)
            Text(detail).font(.caption)
        }
    }

    private func row(_ helper: StartupHelper) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(helper.name).lineLimit(1)
                Text(helper.purpose).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
            // The switch only moves once the change has been confirmed and made.
            Toggle("", isOn: Binding(get: { helper.enabled }, set: { _ in
                pending = helper
                confirming = true
            }))
            .labelsHidden()
            .toggleStyle(.switch)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
        // The technical details, for those who want them.
        .help("\(helper.label)\n\(helper.program)")
    }
}
