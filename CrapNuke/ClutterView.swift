import Observation
import Photos
import SwiftUI

@MainActor
@Observable
final class ClutterModel {
    enum Phase { case idle, scanning, results, cleaning }

    private(set) var phase = Phase.idle
    private(set) var found: [ClutterKind: [LibraryPhoto]] = [:]
    private(set) var progress = 0.0
    private(set) var status = ""
    private(set) var scanned = 0
    private(set) var message: String?
    private(set) var cancel: () -> Void = {}
    var ticked: Set<String> = []

    func scan() async {
        message = nil
        guard await PhotoLibraryEngine.requestAccess() else {
            message = "Allow CrapNuke under System Settings › Privacy & Security › Photos, then scan again."
            phase = .results
            return
        }
        phase = .scanning
        progress = 0
        status = ""
        let (updates, sender) = AsyncStream.makeStream(of: (Int, Int).self, bufferingPolicy: .bufferingNewest(1))
        let work = Task.detached {
            var engine = ClutterEngine()
            engine.progress = { sender.yield(($0, $1)) }
            let result = engine.scan()
            sender.finish()
            return result
        }
        cancel = { work.cancel() }
        for await (done, total) in updates {
            progress = Double(done) / Double(total)
            status = "\(done.formatted()) of \(total.formatted()) photos"
        }
        let result = await work.value
        if work.isCancelled {
            phase = .idle
            return
        }
        found = result.found
        scanned = result.scanned
        ticked = []
        phase = .results
    }

    /// Call only from the confirmation dialog.
    func clean(_ ids: Set<String>) async {
        guard phase == .results, !ids.isEmpty else { return }
        phase = .cleaning
        let removed = await ClutterEngine().clean(ids)
        for kind in found.keys {
            found[kind]?.removeAll { removed.contains($0.id) }
        }
        ticked.subtract(removed)
        message = "Moved \(removed.count) photo(s) to Recently Deleted."
        if removed.count < ids.count { message! += " \(ids.count - removed.count) were not removed." }
        phase = .results
    }
}

struct ClutterView: View {
    let model: ClutterModel
    @State private var open: Set<ClutterKind> = []
    @State private var preview: LibraryPhoto?
    @State private var pending: Set<String> = []
    @State private var confirming = false

    var body: some View {
        switch model.phase {
        case .idle:
            SectionView(section: .photoClutter) { Task { await model.scan() } }
        case .scanning:
            VStack(spacing: 20) {
                ProgressRing(value: model.progress)
                Text("Sorting photos… (that might take a while)").font(.title3)
                Text(model.status).monospacedDigit()
                CancelButton { model.cancel() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .cleaning:
            ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .results:
            results
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Photo Clutter").font(.largeTitle.bold())
            Text("\(model.scanned.formatted()) photos scanned. Favorites are never listed.").font(.headline)
            if let message = model.message {
                Text(message).font(.headline)
            }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(ClutterKind.allCases) { group($0) }
                }
            }
            HStack {
                Button("Scan again") { Task { await model.scan() } }
                Spacer()
                Text("Ticked: \(model.ticked.count)")
                Button("Remove…") {
                    pending = model.ticked
                    confirming = true
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.ticked.isEmpty)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(item: $preview) { photo in
            VStack(spacing: 12) {
                LargePhoto(id: photo.id)
                Text(photo.date.formatted(date: .long, time: .shortened))
                Button("Close") { preview = nil }.keyboardShortcut(.cancelAction)
            }
            .padding(20)
        }
        .alert("Remove \(pending.count) photo(s)?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                let ids = pending
                Task { await model.clean(ids) }
            }
        } message: {
            Text("They go to Recently Deleted in Photos, and macOS will ask you again. With iCloud Photos they also leave your iPhone and other devices.")
        }
    }

    private func group(_ kind: ClutterKind) -> some View {
        let photos = model.found[kind] ?? []
        let allTicked = !photos.isEmpty && photos.allSatisfy { model.ticked.contains($0.id) }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(
                    get: { allTicked },
                    set: { on in
                        if on { model.ticked.formUnion(photos.map(\.id)) } else { model.ticked.subtract(photos.map(\.id)) }
                    }))
                    .labelsHidden()
                    .disabled(photos.isEmpty)
                VStack(alignment: .leading) {
                    Text(kind.title).font(.headline)
                    Text(kind.note).font(.caption).foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                Text(photos.count.formatted()).monospacedDigit()
                Button(open.contains(kind) ? "Hide" : "Show") {
                    if open.contains(kind) { open.remove(kind) } else { open.insert(kind) }
                }
                .disabled(photos.isEmpty)
            }
            if open.contains(kind) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 10) {
                    ForEach(photos) { card($0) }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
    }

    private func card(_ photo: LibraryPhoto) -> some View {
        VStack(spacing: 4) {
            LibraryThumbnail(id: photo.id)
                .onTapGesture { preview = photo }
                .help("Click to see it larger.")
            Toggle(photo.date.formatted(date: .abbreviated, time: .omitted), isOn: Binding(
                get: { model.ticked.contains(photo.id) },
                set: { on in
                    if on { model.ticked.insert(photo.id) } else { model.ticked.remove(photo.id) }
                }))
                .lineLimit(1)
        }
    }
}

struct LargePhoto: View {
    let id: String
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() } else { ProgressView() }
        }
        .frame(width: 560, height: 420)
        .task {
            let id = id
            image = await Task.detached {
                PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
                    .flatMap { PhotoLibraryEngine.image(of: $0, side: 1200) }
            }.value
        }
    }
}
