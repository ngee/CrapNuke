import SwiftUI

struct CleanupView: View {
    let model: CleanupModel
    /// The items waiting for the user's confirmation.
    @State private var pending: [JunkItem] = []
    @State private var confirming = false

    var body: some View {
        switch model.phase {
        case .idle:
            SectionView(section: .cleanup) { Task { await model.scan() } }
        case .scanning:
            VStack {
                busy("Looking for junk…")
                CancelButton { model.cancel() }.padding(.bottom, 36)
            }
        case .cleaning:
            busy("Cleaning…")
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
            Text("Cleanup").font(.largeTitle.bold())
            if let report = model.lastReport {
                Text(report).font(.headline)
            }

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(JunkCategory.allCases) { CategoryCard(model: model, category: $0) }
                }
            }

            HStack {
                Button("Scan again") { Task { await model.scan() } }
                Spacer()
                Text("Ticked: \(CleanupModel.format(model.selected))")
                Button("Clean…") {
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
        .alert("Remove \(pending.count) item(s)?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button(pending.contains { $0.category == .trash } ? "Delete and Clean" : "Move to Trash",
                   role: .destructive) {
                let items = pending
                Task { await model.clean(items) }
            }
        } message: {
            Text(confirmationMessage)
        }
    }

    private var confirmationMessage: String {
        let junk = pending.filter { $0.category != .trash }
        let trash = pending.filter { $0.category == .trash }
        var lines: [String] = []
        if !junk.isEmpty {
            lines.append("\(CleanupModel.format(junk)) will be moved to the Trash. You can restore it from there.")
        }
        if junk.contains(where: { $0.category == .installers }) {
            lines.append("If Downloads or Desktop sync with iCloud, installers also disappear from your other devices.")
        }
        if junk.contains(where: { $0.category == .backups }) {
            lines.append("You ticked a device backup. Without it you may not be able to restore that phone or tablet.")
        }
        if !trash.isEmpty {
            lines.append("\(CleanupModel.format(trash)) already in the Trash will be PERMANENTLY deleted. This cannot be undone.")
        }
        return lines.joined(separator: "\n\n")
    }
}

struct CategoryCard: View {
    let model: CleanupModel
    let category: JunkCategory
    @State private var expanded = false

    var body: some View {
        let items = model.items(in: category)
        let allTicked = !items.isEmpty && items.allSatisfy { model.ticked.contains($0.id) }

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(
                    get: { allTicked },
                    set: { on in
                        for item in items {
                            if on { model.ticked.insert(item.id) } else { model.ticked.remove(item.id) }
                        }
                    }))
                    .labelsHidden()
                    .disabled(items.isEmpty || category == .backups)

                VStack(alignment: .leading) {
                    Text(category.title).font(.headline)
                    Text(category.note).font(.caption).foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                Text(model.result.denied.contains(category) ? "No access" : CleanupModel.format(items))
                Button {
                    expanded.toggle()
                } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .disabled(items.isEmpty)
            }

            if model.result.denied.contains(category) {
                Text("macOS blocked this. Allow CrapNuke under System Settings › Privacy & Security › Full Disk Access, then scan again.")
                    .font(.caption)
            }

            if expanded {
                ForEach(items) { item in
                    HStack {
                        Toggle(item.name, isOn: Binding(
                            get: { model.ticked.contains(item.id) },
                            set: { on in
                                if on { model.ticked.insert(item.id) } else { model.ticked.remove(item.id) }
                            }))
                            .lineLimit(1)
                            .help(item.url.path)
                        Spacer()
                        Text(CleanupModel.format(item.size)).monospacedDigit()
                    }
                    .padding(.leading, 30)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
    }
}
