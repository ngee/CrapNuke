import ImageIO
import Observation
import Photos
import SwiftUI

@MainActor
@Observable
final class SimilarModel {
    enum Phase { case idle, scanning, results, cleaning }

    private(set) var phase = Phase.idle
    private(set) var groups: [DuplicateGroup] = []
    private(set) var libraryGroups: [LibraryGroup] = []
    /// Why the Photos library is missing or incomplete, if it is.
    private(set) var libraryNote: String?
    /// Picture sizes of the files shown, by file ID.
    private(set) var fileSizes: [String: PixelSize] = [:]
    /// How many photos could go while keeping one of each group.
    var extras: Int {
        groups.reduce(0) { $0 + $1.files.count - 1 } + libraryGroups.reduce(0) { $0 + $1.photos.count - 1 }
    }
    private(set) var progress = 0.0
    /// "120 of 300 photos" while scanning.
    private(set) var status = ""
    /// How many photos the last scan looked at.
    private(set) var scanned = 0
    private(set) var message: String?
    private(set) var ticked: Set<String> = []
    private(set) var cancel: () -> Void = {}

    func canTick(_ file: DuplicateFile, in group: DuplicateGroup) -> Bool {
        ticked.contains(file.id) || group.files.contains { $0.id != file.id && !ticked.contains($0.id) }
    }

    func set(_ file: DuplicateFile, in group: DuplicateGroup, ticked on: Bool) {
        if !on { ticked.remove(file.id) } else if canTick(file, in: group) { ticked.insert(file.id) }
    }

    func set(_ photo: LibraryPhoto, in group: LibraryGroup, ticked on: Bool) {
        if !on { ticked.remove(photo.id) } else if canTick(photo, in: group) { ticked.insert(photo.id) }
    }

    func canTick(_ photo: LibraryPhoto, in group: LibraryGroup) -> Bool {
        ticked.contains(photo.id) || group.photos.contains { $0.id != photo.id && !ticked.contains($0.id) }
    }

    var keepingOldest: Bool {
        !libraryGroups.isEmpty && libraryGroups.allSatisfy { group in
            group.photos.enumerated().allSatisfy { index, photo in ticked.contains(photo.id) == (index > 0) }
        }
    }

    /// Ticks every library photo except the oldest of its group, or unticks them all.
    /// Only ticks: removing still needs the button and both confirmations.
    func keepOldest(_ on: Bool) {
        for group in libraryGroups {
            ticked.subtract(group.photos.map(\.id))
            if on { ticked.formUnion(group.photos.dropFirst().map(\.id)) }
        }
    }

    func scan() async {
        phase = .scanning
        message = nil
        await reload()
    }

    /// Call only from the confirmation dialog.
    func clean(_ chosen: Set<String>) async {
        guard phase == .results, !chosen.isEmpty else { return }
        phase = .cleaning
        let current = groups
        let outcome = await Task.detached { SimilarEngine().clean(current, ticked: chosen) }.value
        let wanted = libraryGroups.flatMap(\.photos).filter { chosen.contains($0.id) }.count
        let removed = wanted > 0 ? await PhotoLibraryEngine().clean(libraryGroups, ticked: chosen) : 0
        var report = "Moved \(outcome.removed.count) file(s) to the Trash and \(removed) photo(s) to Recently Deleted."
        if !outcome.failed.isEmpty { report += " \(outcome.failed.count) file(s) could not be moved." }
        if removed < wanted { report += " \(wanted - removed) library photo(s) were not removed." }
        await reload()
        message = report
    }

    private struct Update: Sendable {
        var fraction = 0.0
        var source = ""
        var done = 0
        var total = 0
    }

    /// Reads the picture's size from its header, without opening the whole picture.
    nonisolated static func pixels(of url: URL) -> PixelSize {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return PixelSize() }
        return PixelSize(width: info[kCGImagePropertyPixelWidth] as? Int ?? 0,
                         height: info[kCGImagePropertyPixelHeight] as? Int ?? 0)
    }

    private func reload() async {
        progress = 0
        status = ""
        scanned = 0
        let allowed = await PhotoLibraryEngine.requestAccess()
        let (updates, sender) = AsyncStream.makeStream(of: Update.self, bufferingPolicy: .bufferingNewest(1))
        let work = Task.detached {
            var engine = SimilarEngine()
            let share = allowed ? 0.3 : 1
            var update = Update()
            var total = 0
            engine.counted = { done, of in
                total = of
                update = Update(fraction: Double(done) / Double(of) * share, source: "In your folders", done: done, total: of)
                sender.yield(update)
            }
            let files = engine.scan()
            var looked = total
            var library: (groups: [LibraryGroup], skipped: Int) = ([], 0)
            if allowed && !Task.isCancelled {
                var photos = PhotoLibraryEngine()
                var inLibrary = 0
                photos.similar.counted = { done, of in
                    inLibrary = of
                    sender.yield(Update(fraction: 0.3 + Double(done) / Double(of) * 0.7,
                                        source: "In your Photos library", done: done, total: of))
                }
                library = photos.scan()
                looked += inLibrary
            }
            sender.finish()
            return (files, library, looked)
        }
        cancel = { work.cancel() }
        for await update in updates {
            progress = min(update.fraction, 1)
            status = "\(update.source): \(update.done.formatted()) of \(update.total.formatted()) photos"
        }
        let (files, library, looked) = await work.value
        if work.isCancelled {
            phase = .idle
            return
        }
        fileSizes = await Task.detached {
            Dictionary(files.flatMap(\.files).map { ($0.id, Self.pixels(of: $0.url)) }, uniquingKeysWith: { a, _ in a })
        }.value
        groups = files
        libraryGroups = library.groups
        scanned = looked
        libraryNote = !allowed
            ? "Your Photos library is not included. Allow CrapNuke under System Settings › Privacy & Security › Photos, then scan again."
            : library.skipped > 0 ? "\(library.skipped) library photo(s) have no picture on this Mac and were not compared." : nil
        ticked = []
        phase = .results
    }
}

struct LibraryThumbnail: View {
    let id: String
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.black.opacity(0.25)
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
        }
        .frame(width: 130, height: 100)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: id) {
            let id = id
            image = await Task.detached {
                PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
                    .flatMap { PhotoLibraryEngine.image(of: $0, side: 260) }
            }.value
        }
    }
}

struct Thumbnail: View {
    let url: URL
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.black.opacity(0.25)
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
        }
        .frame(width: 130, height: 100)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: url) {
            let url = url
            image = await Task.detached {
                let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                               kCGImageSourceCreateThumbnailWithTransform: true,
                               kCGImageSourceThumbnailMaxPixelSize: 260] as CFDictionary
                return CGImageSourceCreateWithURL(url as CFURL, nil)
                    .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
            }.value
        }
    }
}

struct SimilarView: View {
    let model: SimilarModel
    @State private var pending: Set<String> = []
    @State private var confirming = false

    var body: some View {
        if model.phase == .idle {
            SectionView(section: .similarPhotos) { Task { await model.scan() } }
        } else {
            page
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Similar Photos").font(.largeTitle.bold())
            Text("Photos that look nearly the same. Look at them before ticking: small differences can matter.")
                .font(.caption)
            if let message = model.message {
                Text(message).font(.headline)
            }
            switch model.phase {
            case .idle:
                EmptyView()
            case .scanning:
                VStack(spacing: 20) {
                    ProgressRing(value: model.progress)
                    Text("Comparing photos… (that might take a while)")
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
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .alert("Move \(pending.count) photo(s) to the Trash?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash", role: .destructive) {
                let chosen = pending
                Task { await model.clean(chosen) }
            }
        } message: {
            Text(favoritesWarning + "At least one photo of each group stays. Files go to the Trash. Library photos go to Recently Deleted, and macOS will ask you again. With iCloud Photos or iCloud Drive, they also disappear from your other devices.")
        }
    }

    private var favoritesWarning: String {
        let count = model.libraryGroups.flatMap(\.photos).filter { $0.favorite && pending.contains($0.id) }.count
        return count == 0 ? "" : "\(count) of them are Favorites. "
    }

    @ViewBuilder private var results: some View {
        Text("\(model.scanned.formatted()) photos scanned").font(.headline)
        if let note = model.libraryNote {
            Text(note).font(.caption)
        }
        if model.groups.isEmpty && model.libraryGroups.isEmpty {
            Text("No similar photos found.").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !model.libraryGroups.isEmpty {
                        HStack {
                            Text("Photos library").font(.headline)
                            Spacer()
                            Toggle("Keep only the oldest in every group", isOn: Binding(
                                get: { model.keepingOldest },
                                set: { model.keepOldest($0) }))
                        }
                    }
                    ForEach(model.libraryGroups) { group in
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(group.photos) { card($0, in: group) }
                            }
                            .padding(10)
                        }
                        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
                    }
                    if !model.groups.isEmpty { Text("Your folders").font(.headline) }
                    ForEach(model.groups) { group in
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(group.files) { card($0, in: group) }
                            }
                            .padding(10)
                        }
                        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
                    }
                }
            }
        }
        HStack {
            Button("Scan again") { Task { await model.scan() } }
            Spacer()
            Text("Ticked: \(model.ticked.count)")
            Button("Move to Trash…") {
                pending = model.ticked
                confirming = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.ticked.isEmpty)
        }
        .controlSize(.large)
    }

    /// Only worth saying when the pictures in a group differ in size.
    private func isLargest(_ size: PixelSize, among all: [PixelSize]) -> Bool {
        let areas = all.map(\.area)
        return size.area == areas.max() && areas.min() != areas.max()
    }

    private func badges(oldest: Bool, largest: Bool, favorite: Bool) -> some View {
        HStack(spacing: 4) {
            if oldest { badge("Oldest") }
            if largest { badge("Largest") }
            if favorite { badge("♥") }
        }
        .frame(height: 18)
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.caption2.bold())
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(.white.opacity(0.22)))
    }

    private func card(_ photo: LibraryPhoto, in group: LibraryGroup) -> some View {
        VStack(spacing: 4) {
            LibraryThumbnail(id: photo.id)
            Toggle(photo.date.formatted(date: .abbreviated, time: .shortened), isOn: Binding(
                get: { model.ticked.contains(photo.id) },
                set: { model.set(photo, in: group, ticked: $0) }))
                .lineLimit(1)
                .disabled(!model.canTick(photo, in: group))
            Text(photo.pixels.text).font(.caption)
            badges(oldest: photo.id == group.photos.first?.id,
                   largest: isLargest(photo.pixels, among: group.photos.map(\.pixels)),
                   favorite: photo.favorite)
        }
        .frame(width: 140)
    }

    private func card(_ file: DuplicateFile, in group: DuplicateGroup) -> some View {
        VStack(spacing: 4) {
            Thumbnail(url: file.url)
                .onTapGesture(count: 2) { NSWorkspace.shared.open(file.url) }
                .help("\(file.url.path(percentEncoded: false))\nDouble-click to open.")
            Toggle(file.url.lastPathComponent, isOn: Binding(
                get: { model.ticked.contains(file.id) },
                set: { model.set(file, in: group, ticked: $0) }))
                .lineLimit(1)
                .disabled(!model.canTick(file, in: group))
            Text("\(model.fileSizes[file.id]?.text ?? "") · \(CleanupModel.format(file.size))")
                .font(.caption).lineLimit(1).minimumScaleFactor(0.7)
            badges(oldest: file.id == group.files.first?.id,
                   largest: isLargest(model.fileSizes[file.id] ?? PixelSize(),
                                      among: group.files.map { model.fileSizes[$0.id] ?? PixelSize() }),
                   favorite: false)
        }
        .frame(width: 140)
    }
}
