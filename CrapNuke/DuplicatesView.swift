import SwiftUI

struct DuplicatesView: View {
    let model: DuplicatesModel
    @State private var pending: Set<String> = []
    @State private var confirming = false

    var body: some View {
        switch model.phase {
        case .idle:
            SectionView(section: .duplicates) { Task { await model.scan() } }
        case .scanning:
            VStack(spacing: 20) {
                ProgressRing(value: model.progress)
                Text("Comparing files… this can take a few minutes.").font(.title3)
                CancelButton { model.cancel() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .cleaning:
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text("Moving to Trash…").font(.title3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .results:
            results
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Duplicates").font(.largeTitle.bold())
            if let report = model.lastReport {
                Text(report).font(.headline)
            }
            Text("Some programs and projects need their own copy, so check the folder before ticking.")
                .font(.caption)

            if model.groups.isEmpty {
                Text("No duplicates of 1 MB or more found.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Toggle("Select all extra copies (keeps one of each)", isOn: Binding(
                    get: { model.allExtrasTicked },
                    set: { model.setAllExtras($0) }))
                    .padding(.leading, 14)
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(model.groups) { card($0) }
                    }
                }
            }

            HStack {
                Button("Scan again") { Task { await model.scan() } }
                Spacer()
                Text("Ticked: \(model.selected.count), \(CleanupModel.format(model.selected.reduce(0) { $0 + $1.size }))")
                Button("Move to Trash…") {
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Move \(pending.count) copies to the Trash?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash", role: .destructive) {
                let chosen = pending
                Task { await model.clean(chosen) }
            }
        } message: {
            Text("At least one copy of each file stays. If these folders sync with iCloud, the removed copies also disappear from your other devices. Copies made on this Mac may share storage, so you might get back less space than shown.")
        }
    }

    private func card(_ group: DuplicateGroup) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(group.files.count) identical copies, \(CleanupModel.format(group.files[0].size)) each")
                .font(.headline)
            ForEach(group.files) { file in
                HStack {
                    Toggle("", isOn: Binding(
                        get: { model.ticked.contains(file.id) },
                        set: { model.set(file, in: group, ticked: $0) }))
                        .labelsHidden()
                        .disabled(!model.canTick(file, in: group))
                    Text(file.url.path(percentEncoded: false))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
    }
}
