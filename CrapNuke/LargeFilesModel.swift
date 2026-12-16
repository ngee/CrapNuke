import Foundation
import Observation

@MainActor
@Observable
final class LargeFilesModel {
    enum Phase { case idle, scanning, results, cleaning }

    private(set) var phase = Phase.idle
    /// Stops the running scan.
    private(set) var cancel: () -> Void = {}
    private(set) var files: [LargeFile] = []
    private(set) var denied: [String] = []
    private(set) var lastReport: String?
    var ticked: Set<String> = []
    var oldOnly = false {
        // Never keep a hidden file ticked.
        didSet { ticked.formIntersection(visible.map(\.id)) }
    }

    var visible: [LargeFile] { oldOnly ? files.filter(\.isOld) : files }
    var selected: [LargeFile] { visible.filter { ticked.contains($0.id) } }

    func scan() async {
        phase = .scanning
        lastReport = nil
        await reload()
    }

    /// Call only from the confirmation dialog.
    func clean(_ chosen: [LargeFile]) async {
        guard phase == .results, !chosen.isEmpty else { return }
        phase = .cleaning
        let outcome = await Task.detached { LargeFileEngine().clean(chosen) }.value
        var report = "Moved \(outcome.removed.count) file(s), \(Self.format(outcome.removed)), to the Trash."
        if !outcome.failed.isEmpty { report += " \(outcome.failed.count) could not be moved." }
        await reload()
        lastReport = report
    }

    private func reload() async {
        let work = Task.detached { LargeFileEngine().scan() }
        cancel = { work.cancel() }
        let found = await work.value
        if work.isCancelled {
            phase = .idle
            return
        }
        (files, denied) = found
        ticked = []
        phase = .results
    }

    static func format(_ files: [LargeFile]) -> String {
        CleanupModel.format(files.reduce(0) { $0 + $1.size })
    }
}
