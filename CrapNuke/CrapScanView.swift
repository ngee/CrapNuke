import Observation
import SwiftUI

/// Runs the checks of the other pages, one after the other. It shares their models,
/// so what it finds is already there when you open a page.
@MainActor
@Observable
final class CrapScanModel {
    /// The check running now (0 to 2), or nil.
    private(set) var step: Int?
    private(set) var finished = false
    private(set) var helperCount = 0

    static let steps = ["Looking for junk…", "Looking for large files…", "Comparing files for duplicates…", "Checking apps and startup items…"]

    func startOver() { finished = false }

    func scan(_ cleanup: CleanupModel, _ largeFiles: LargeFilesModel, _ duplicates: DuplicatesModel,
              _ uninstaller: UninstallModel) async {
        guard step == nil else { return }
        finished = false
        step = 0
        await cleanup.scan()
        step = 1
        await largeFiles.scan()
        step = 2
        await duplicates.scan()
        step = 3
        await uninstaller.scan()
        helperCount = await Task.detached { StartupEngine().helpers().count }.value
        step = nil
        finished = true
    }
}

struct CrapScanView: View {
    let model: CrapScanModel
    let cleanup: CleanupModel
    let largeFiles: LargeFilesModel
    let duplicates: DuplicatesModel
    let uninstaller: UninstallModel
    let open: (AppSection) -> Void
    @State private var pending: [JunkItem] = []
    @State private var confirming = false
    @State private var cleanupTicked = true

    /// What Run removes. Never the Trash, and not installers: those are your own downloads.
    private var junk: [JunkItem] {
        cleanup.result.items.filter { $0.category != .trash && $0.category != .installers }
    }

    var body: some View {
        if let step = model.step {
            VStack(spacing: 20) {
                ProgressRing(value: (Double(step) + (step == 2 ? duplicates.progress : 0)) / 4)
                Text(CrapScanModel.steps[step]).font(.title3)
                Text("Step \(step + 1) of 4").font(.caption)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            summary
        }
    }

    private func scan() {
        Task { await model.scan(cleanup, largeFiles, duplicates, uninstaller) }
    }

    private var summary: some View {
        let busy = cleanup.phase == .cleaning || cleanup.phase == .scanning
        let numbers = CrapResults.Numbers(
            junk: CleanupModel.format(junk),
            largeFiles: LargeFilesModel.format(largeFiles.files),
            helpers: model.helperCount,
            apps: uninstaller.apps.count,
            duplicates: duplicates.groups.reduce(0) { $0 + $1.files.count - 1 })

        return CrapResults(
            numbers: numbers, scanned: model.finished, report: model.finished ? cleanup.lastReport : nil, busy: busy,
            cleanupTicked: $cleanupTicked, canRun: !model.finished || (cleanupTicked && !junk.isEmpty),
            startOver: { model.startOver() }, review: open,
            run: {
                guard model.finished else { return scan() }
                pending = junk
                confirming = true
            })
            .alert("Move \(CleanupModel.format(pending)) of junk to the Trash?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Move to Trash", role: .destructive) {
                    let items = pending
                    Task { await cleanup.clean(items) }
                }
            } message: {
                Text("\(pending.count) items: app caches, logs and developer leftovers. Quit your other apps first. You can restore them from the Trash. Disk space is freed once you empty it.")
            }
    }
}
