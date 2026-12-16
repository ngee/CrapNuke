import Observation
import SwiftUI

/// Runs the checks of the other pages, one after the other. It shares their models,
/// so what it finds is already there when you open a page.
struct LastScan: Codable {
    let numbers: CrapResults.Numbers
    let date: Date

    static func load() -> LastScan? {
        UserDefaults.standard.data(forKey: "lastScan").flatMap { try? JSONDecoder().decode(LastScan.self, from: $0) }
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "lastScan")
    }
}

@MainActor
@Observable
final class CrapScanModel {
    /// The check running now (0 to 2), or nil.
    private(set) var step: Int?
    private(set) var finished = false
    /// The numbers of the last finished scan, kept between launches. No file names are stored.
    private(set) var last = LastScan.load()
    private(set) var helperCount = 0
    private var cancelled = false
    private var cancelCurrent: () -> Void = {}

    static let steps = ["Looking for junk…", "Looking for large files…", "Comparing files for duplicates…", "Comparing photos… (that might take a while)", "Checking apps and startup items…"]

    func startOver() { finished = false }

    func remember(_ numbers: CrapResults.Numbers) {
        last = LastScan(numbers: numbers, date: .now)
        last?.save()
    }

    func cancel() {
        cancelled = true
        cancelCurrent()
    }

    func scan(_ cleanup: CleanupModel, _ largeFiles: LargeFilesModel, _ duplicates: DuplicatesModel,
              _ similar: SimilarModel, _ uninstaller: UninstallModel) async {
        guard step == nil else { return }
        finished = false
        cancelled = false
        // Also stops if a scan is cancelled from its own page.
        defer { step = nil }

        step = 0
        cancelCurrent = { cleanup.cancel() }
        await cleanup.scan()
        guard !cancelled, cleanup.phase == .results else { return }
        step = 1
        cancelCurrent = { largeFiles.cancel() }
        await largeFiles.scan()
        guard !cancelled, largeFiles.phase == .results else { return }
        step = 2
        cancelCurrent = { duplicates.cancel() }
        await duplicates.scan()
        guard !cancelled, duplicates.phase == .results else { return }
        step = 3
        cancelCurrent = { similar.cancel() }
        await similar.scan()
        guard !cancelled, similar.phase == .results else { return }
        step = 4
        cancelCurrent = {}
        await uninstaller.scan()
        helperCount = await Task.detached { StartupEngine().helpers().count }.value
        finished = !cancelled
    }
}

struct CrapScanView: View {
    let model: CrapScanModel
    let cleanup: CleanupModel
    let largeFiles: LargeFilesModel
    let duplicates: DuplicatesModel
    let similar: SimilarModel
    let uninstaller: UninstallModel
    let open: (AppSection) -> Void
    @State private var pending: [JunkItem] = []
    @State private var confirming = false
    @State private var cleanupTicked = true

    /// What Run removes. Never the Trash, and not installers: those are your own downloads.
    private var junk: [JunkItem] {
        cleanup.result.items.filter(\.category.isJunk)
    }

    var body: some View {
        if let step = model.step {
            VStack(spacing: 20) {
                ProgressRing(value: (Double(step) + (step == 2 ? duplicates.progress : step == 3 ? similar.progress : 0)) / 5)
                Text(CrapScanModel.steps[step]).font(.title3)
                if step == 3 {
                    Text(similar.status).monospacedDigit()
                }
                Text("Step \(step + 1) of 5").font(.caption)
                CancelButton { model.cancel() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            summary
        }
    }

    private func scan() {
        Task { await model.scan(cleanup, largeFiles, duplicates, similar, uninstaller) }
    }

    private var summary: some View {
        let busy = cleanup.phase == .cleaning || cleanup.phase == .scanning
        let numbers = CrapResults.Numbers(
            junk: CleanupModel.format(junk),
            largeFiles: LargeFilesModel.format(largeFiles.files),
            helpers: model.helperCount,
            apps: uninstaller.apps.count,
            duplicates: duplicates.groups.reduce(0) { $0 + $1.files.count - 1 },
            similar: similar.extras)

        return CrapResults(
            numbers: model.finished ? numbers : (model.last?.numbers ?? numbers), scanned: model.finished,
            lastScan: model.finished ? nil : model.last?.date, report: model.finished ? cleanup.lastReport : nil, busy: busy,
            cleanupTicked: $cleanupTicked, canRun: !model.finished || (cleanupTicked && !junk.isEmpty),
            startOver: { model.startOver() }, review: open,
            run: {
                guard model.finished else { return scan() }
                pending = junk
                confirming = true
            })
            .onChange(of: model.finished ? numbers : nil, initial: true) { _, fresh in
                if let fresh { model.remember(fresh) }
            }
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
