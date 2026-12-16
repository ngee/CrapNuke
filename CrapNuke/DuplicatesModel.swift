import Foundation
import Observation

@MainActor
@Observable
final class DuplicatesModel {
    enum Phase { case idle, scanning, results, cleaning }

    private(set) var phase = Phase.idle
    /// Stops the running scan.
    private(set) var cancel: () -> Void = {}
    private(set) var groups: [DuplicateGroup] = []
    private(set) var progress = 0.0
    private(set) var lastReport: String?
    private(set) var ticked: Set<String> = []

    var selected: [DuplicateFile] { groups.flatMap(\.files).filter { ticked.contains($0.id) } }
    var allExtrasTicked: Bool {
        !groups.isEmpty && groups.allSatisfy { group in group.files.filter { !ticked.contains($0.id) }.count == 1 }
    }

    /// The last unticked copy of a group cannot be ticked.
    func canTick(_ file: DuplicateFile, in group: DuplicateGroup) -> Bool {
        ticked.contains(file.id) || group.files.contains { $0.id != file.id && !ticked.contains($0.id) }
    }

    func set(_ file: DuplicateFile, in group: DuplicateGroup, ticked on: Bool) {
        if !on { ticked.remove(file.id) } else if canTick(file, in: group) { ticked.insert(file.id) }
    }

    func setAllExtras(_ on: Bool) {
        ticked = on ? Set(groups.flatMap { $0.files.dropFirst().map(\.id) }) : []
    }

    func scan() async {
        phase = .scanning
        lastReport = nil
        await reload()
    }

    /// Call only from the confirmation dialog.
    func clean(_ chosen: Set<String>) async {
        guard phase == .results, !chosen.isEmpty else { return }
        phase = .cleaning
        let current = groups
        let outcome = await Task.detached { DuplicateEngine().clean(current, ticked: chosen) }.value
        let bytes = outcome.removed.reduce(0) { $0 + $1.size }
        var report = "Moved \(outcome.removed.count) copies (\(CleanupModel.format(bytes))) to the Trash."
        if !outcome.failed.isEmpty { report += " \(outcome.failed.count) could not be moved." }
        await reload()
        lastReport = report
    }

    private func reload() async {
        progress = 0
        let (updates, sender) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        let work = Task.detached {
            var engine = DuplicateEngine()
            engine.progress = { sender.yield($0) }
            let found = engine.scan()
            sender.finish()
            return found
        }
        cancel = { work.cancel() }
        for await value in updates { progress = min(value, 1) }
        let found = await work.value
        if work.isCancelled {
            phase = .idle
            return
        }
        groups = found
        ticked = []
        phase = .results
    }
}
