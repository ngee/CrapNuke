import Observation
import SwiftUI

@MainActor
@Observable
final class BrowsersModel {
    enum Phase { case idle, busy, results }

    private(set) var phase = Phase.idle
    private(set) var items: [BrowserItem] = []
    private(set) var blocked: [String] = []
    private(set) var message: String?
    var ticked: Set<String> = []

    var selected: [BrowserItem] { items.filter { ticked.contains($0.id) } }

    func scan() async {
        phase = .busy
        message = nil
        await reload()
    }

    /// Call only from the confirmation dialog.
    func clean(_ chosen: [BrowserItem]) async {
        guard phase == .results, !chosen.isEmpty else { return }
        phase = .busy
        let outcome = await Task.detached { BrowserEngine().clean(chosen) }.value
        var report = "Moved \(outcome.removed.count) item(s) to the Trash."
        if !outcome.running.isEmpty {
            report += " Quit \(outcome.running.sorted().joined(separator: " and ")) first, then try again."
        }
        if !outcome.failed.isEmpty { report += " \(outcome.failed.count) could not be removed." }
        await reload()
        message = report
    }

    private func reload() async {
        (items, blocked) = await Task.detached { BrowserEngine().scan() }.value
        ticked = []
        phase = .results
    }
}

struct BrowsersView: View {
    let model: BrowsersModel
    @State private var pending: [BrowserItem] = []
    @State private var confirming = false

    var body: some View {
        switch model.phase {
        case .idle:
            SectionView(section: .browsers) { Task { await model.scan() } }
        case .busy:
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text("Working…").font(.title3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .results:
            results
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Browsers").font(.largeTitle.bold())
            if let message = model.message {
                Text(message).font(.headline)
            }
            Text("Quit a browser before cleaning it. Bookmarks and passwords are never touched.").font(.caption)
            if !model.blocked.isEmpty {
                Text("macOS blocked \(model.blocked.joined(separator: ", ")). It needs Full Disk Access.").font(.caption)
            }
            if model.items.isEmpty {
                Text("No browser data found.").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(model.items) { row($0) }
                    }
                }
            }
            HStack {
                Button("Scan again") { Task { await model.scan() } }
                Spacer()
                Button("Move to Trash…") {
                    pending = model.selected
                    confirming = true
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.selected.isEmpty)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .alert("Remove \(pending.count) item(s) of browser data?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash", role: .destructive) {
                let chosen = pending
                Task { await model.clean(chosen) }
            }
        } message: {
            Text(warning)
        }
    }

    private var warning: String {
        var lines = [pending.map { "\($0.browser): \($0.kind.rawValue)" }.joined(separator: "\n")]
        if pending.contains(where: { $0.kind == .cookies }) { lines.append("Removing cookies signs you out of websites.") }
        if pending.contains(where: { $0.kind == .history }) {
            lines.append("History synced to other devices may be affected, or may come back from your account.")
        }
        return lines.joined(separator: "\n\n")
    }

    private func row(_ item: BrowserItem) -> some View {
        HStack {
            Toggle("\(item.browser): \(item.kind.rawValue)", isOn: Binding(
                get: { model.ticked.contains(item.id) },
                set: { on in
                    if on { model.ticked.insert(item.id) } else { model.ticked.remove(item.id) }
                }))
            Spacer()
            Text(CleanupModel.format(item.size)).monospacedDigit()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
    }
}
