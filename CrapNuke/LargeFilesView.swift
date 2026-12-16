import SwiftUI

struct LargeFilesView: View {
    @Bindable var model: LargeFilesModel
    @State private var pending: [LargeFile] = []
    @State private var confirming = false

    var body: some View {
        switch model.phase {
        case .idle:
            SectionView(section: .largeFiles) { Task { await model.scan() } }
        case .scanning:
            VStack {
                busy("Looking for large files…")
                CancelButton { model.cancel() }.padding(.bottom, 36)
            }
        case .cleaning:
            busy("Moving to Trash…")
        case .results:
            results
        }
    }

    private func busy(_ text: String) -> some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text(text).font(.title3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Large Files").font(.largeTitle.bold())
                Spacer()
                Toggle("Only old files", isOn: $model.oldOnly).toggleStyle(.switch)
            }
            Text("Old = not changed for 3 months or more. You may still have opened it recently.")
                .font(.caption).foregroundStyle(.white.opacity(0.75))
                .frame(maxWidth: .infinity, alignment: .trailing)
            if let report = model.lastReport {
                Text(report).font(.headline)
            }
            if !model.denied.isEmpty {
                Text("macOS blocked: \(model.denied.joined(separator: ", ")). Allow CrapNuke under System Settings › Privacy & Security, then scan again.")
                    .font(.caption)
            }

            if !model.visible.isEmpty {
                // Ticks only the files currently shown.
                Toggle("Select all (\(model.visible.count))", isOn: Binding(
                    get: { model.selected.count == model.visible.count },
                    set: { model.ticked = $0 ? Set(model.visible.map(\.id)) : [] }))
                    .padding(.leading, 12)
            }

            if model.visible.isEmpty {
                Text("No files of 100 MB or more found here.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(model.visible) { row($0) }
                    }
                }
            }

            HStack {
                Button("Scan again") { Task { await model.scan() } }
                Spacer()
                Text("Ticked: \(LargeFilesModel.format(model.selected))")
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Move \(pending.count) file(s) to the Trash?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash", role: .destructive) {
                let chosen = pending
                Task { await model.clean(chosen) }
            }
        } message: {
            Text(pending.prefix(5).map(\.name).joined(separator: "\n")
                 + (pending.count > 5 ? "\n…and \(pending.count - 5) more" : "")
                 + "\n\n\(LargeFilesModel.format(pending)) in total. If these folders sync with iCloud, the files also disappear from your other devices.")
        }
    }

    private func row(_ file: LargeFile) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { model.ticked.contains(file.id) },
                set: { on in
                    if on { model.ticked.insert(file.id) } else { model.ticked.remove(file.id) }
                }))
                .labelsHidden()
            VStack(alignment: .leading) {
                Text(file.name).lineLimit(1)
                Text(file.url.deletingLastPathComponent().path(percentEncoded: false))
                    .font(.caption).foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            if file.isOld {
                Text("Old").font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(0.22)))
            }
            Text(CleanupModel.format(file.size)).monospacedDigit()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
    }
}
