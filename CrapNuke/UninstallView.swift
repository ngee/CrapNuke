import SwiftUI

struct UninstallView: View {
    @Bindable var model: UninstallModel
    @State private var pending: [AppPart] = []
    @State private var confirming = false
    @State private var askingToQuit = false

    var body: some View {
        switch model.phase {
        case .idle:
            SectionView(section: .uninstaller) { Task { await model.scan() } }
        case .busy:
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text("Working…").font(.title3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .list:
            page { list }
        case .detail:
            page { detail }
        }
    }

    private func page(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.app?.name ?? "Uninstaller").font(.largeTitle.bold())
            if let message = model.message {
                Text(message).font(.headline)
            }
            content()
        }
        .controlSize(.large)
        .padding(.horizontal, 28)
        .padding(.top, 44)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var list: some View {
        Text("Pick an app to remove. Apple's apps are not listed.").font(.caption)
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(model.apps) { app in
                    Button {
                        Task { await model.choose(app) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                .resizable().frame(width: 28, height: 28)
                            Text(app.name)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        Button("Scan again") { Task { await model.scan() } }
    }

    @ViewBuilder private var detail: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(model.parts) { part in
                    HStack {
                        Toggle("", isOn: Binding(
                            get: { model.ticked.contains(part.id) },
                            set: { on in
                                if on { model.ticked.insert(part.id) } else { model.ticked.remove(part.id) }
                            }))
                            .labelsHidden()
                        VStack(alignment: .leading) {
                            Text(part.isApp ? "The app" : "Leftover").font(.headline)
                            Text(part.url.path(percentEncoded: false))
                                .font(.caption).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text(CleanupModel.format(part.size)).monospacedDigit()
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.22)))
                }
            }
        }
        HStack {
            Button("Back") { model.back() }
            Spacer()
            Text("Ticked: \(CleanupModel.format(model.selected.reduce(0) { $0 + $1.size }))")
            Button("Uninstall…") {
                if model.isRunning {
                    askingToQuit = true
                } else {
                    pending = model.selected
                    confirming = true
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.selected.isEmpty)
        }
        .alert("\(model.app?.name ?? "This app") is running. Quit it now?", isPresented: $askingToQuit) {
            Button("Cancel", role: .cancel) {}
            Button("Quit App") {
                Task {
                    guard await model.quit() else { return }
                    // Removing still needs its own confirmation.
                    pending = model.selected
                    confirming = true
                }
            }
        } message: {
            Text("Save any open work in it first. Nothing is removed until you confirm the next step.")
        }
        .alert("Move \(pending.count) item(s) of \(model.app?.name ?? "this app") to the Trash?",
               isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash", role: .destructive) {
                let chosen = pending
                Task { await model.uninstall(chosen) }
            }
        } message: {
            Text("Leftovers can include your settings and data for this app. You can restore them from the Trash until you empty it.")
        }
    }
}
