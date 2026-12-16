import Foundation
import Observation

@MainActor
@Observable
final class CleanupModel {
    enum Phase { case idle, scanning, results, cleaning }

    private(set) var phase = Phase.idle
    /// Stops the running scan.
    private(set) var cancel: () -> Void = {}
    private(set) var result = ScanResult()
    private(set) var lastReport: String?
    /// Nothing is ever ticked in advance.
    var ticked: Set<String> = []

    var selected: [JunkItem] { result.items.filter { ticked.contains($0.id) } }

    func items(in category: JunkCategory) -> [JunkItem] {
        result.items.filter { $0.category == category }
    }

    func scan() async {
        phase = .scanning
        lastReport = nil
        await reload()
    }

    /// Call only from the confirmation dialog.
    func clean(_ items: [JunkItem]) async {
        guard phase == .results, !items.isEmpty else { return }
        phase = .cleaning
        let outcome = await Task.detached { JunkEngine().clean(items) }.value

        var lines: [String] = []
        let moved = outcome.removed.filter { $0.category != .trash }
        let erased = outcome.removed.filter { $0.category == .trash }
        if !moved.isEmpty { lines.append("Moved \(Self.format(moved)) to the Trash.") }
        if !erased.isEmpty { lines.append("Permanently deleted \(Self.format(erased)) from the Trash.") }
        if !outcome.failed.isEmpty { lines.append("\(outcome.failed.count) item(s) could not be removed.") }
        await reload()
        lastReport = lines.joined(separator: " ")
    }

    private func reload() async {
        let work = Task.detached { JunkEngine().scan() }
        cancel = { work.cancel() }
        let found = await work.value
        if work.isCancelled {
            phase = .idle
            return
        }
        result = found
        ticked = []
        phase = .results
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func format(_ items: [JunkItem]) -> String {
        format(items.reduce(0) { $0 + $1.size })
    }
}
