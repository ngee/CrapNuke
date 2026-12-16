import Observation
import SwiftUI

@MainActor
@Observable
final class OrphansModel {
    enum Phase { case idle, busy, results }

    private(set) var phase = Phase.idle
    private(set) var items: [Orphan] = []
    private(set) var message: String?
    var ticked: Set<String> = []

    var selected: [Orphan] { items.filter { ticked.contains($0.id) } }

    func scan() async {
        phase = .busy
        message = nil
        await reload()
    }

    /// Call only from the confirmation dialog.
    func clean(_ chosen: [Orphan]) async {
        guard phase == .results, !chosen.isEmpty else { return }
        phase = .busy
        let outcome = await Task.detached { OrphanEngine().clean(chosen) }.value
        var report = "Moved \(outcome.removed.count) item(s) to the Trash."
        if !outcome.failed.isEmpty { report += " \(outcome.failed.count) could not be moved." }
        await reload()
        message = report
    }

    private func reload() async {
        items = await Task.detached { OrphanEngine().scan() }.value
        ticked = []
        phase = .results
    }
}

struct OrphansView: View {
    let model: OrphansModel
    @State private var pending: [Orphan] = []
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Leftovers").font(.largeTitle.bold())
            Text("Files that seem to belong to apps you no longer have. This is a guess: check each one before ticking it.")
                .font(.caption)
            if let message = model.message {
                Text(message).font(.headline)
            }
            switch model.phase {
            case .idle:
                Spacer()
                ScanButton { Task { await model.scan() } }.frame(maxWidth: .infinity)
                Spacer()
            case .busy:
                ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .results:
                results
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .alert("Move \(pending.count) item(s) to the Trash?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash", role: .destructive) {
                let chosen = pending
                Task { await model.clean(chosen) }
            }
        } message: {
            Text("These may include settings or data. You can restore them from the Trash until you empty it.")
        }
    }

    @ViewBuilder private var results: some View {
        if model.items.isEmpty {
            Text("No leftovers found.").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(model.items) { item in
                        HStack {
                            Toggle("", isOn: Binding(
                                get: { model.ticked.contains(item.id) },
                                set: { on in
                                    if on { model.ticked.insert(item.id) } else { model.ticked.remove(item.id) }
                                }))
                                .labelsHidden()
                            VStack(alignment: .leading) {
                                Text(item.appID).lineLimit(1)
                                Text(item.url.path(percentEncoded: false)).font(.caption)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Text(CleanupModel.format(item.size)).monospacedDigit()
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
                    }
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
}
