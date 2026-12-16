import SwiftUI

struct Slice: Shape {
    let start: Angle
    let end: Angle

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        var p = Path()
        p.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
        p.addArc(center: center, radius: radius * 0.58, startAngle: end, endAngle: start, clockwise: true)
        p.closeSubpath()
        return p
    }
}

struct SpaceMapView: View {
    @Bindable var model: SpaceMapModel
    @State private var pending: SpaceNode?
    @State private var confirming = false

    var body: some View {
        switch model.phase {
        case .idle:
            SectionView(section: .spaceMap, options: AnyView(cloudSwitch)) { Task { await model.scan() } }
        case .busy:
            VStack(spacing: 20) {
                if let progress = model.progress {
                    ProgressRing(value: progress)
                    Text("Measuring… this can take a few minutes.").font(.title3)
                    CancelButton { model.cancel() }
                } else {
                    ProgressView().controlSize(.large)
                    Text("Working…").font(.title3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .results:
            if let node = model.current { results(node) }
        }
    }

    private var cloudSwitch: some View {
        Toggle("Include cloud drives", isOn: $model.includeCloud)
            .toggleStyle(.switch)
            .help("iCloud Drive, OneDrive, Google Drive, Dropbox and similar.")
    }

    private func color(_ index: Int) -> Color {
        Color(hue: (Double(index) * 0.13 + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.55, brightness: 0.98)
    }

    private func results(_ node: SpaceNode) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if !model.trail.isEmpty { Button("Back") { model.back() } }
                Text(model.trail.isEmpty ? "Space Map" : node.name).font(.largeTitle.bold()).lineLimit(1)
                Spacer()
                Button("New scan") { model.startOver() }
            }
            if let message = model.message {
                Text(message).font(.headline)
            }
            if model.blocked > 0 {
                Text("macOS blocked \(model.blocked) folder(s), so the real total is higher.").font(.caption)
            }
            HStack(spacing: 18) {
                ring(node).frame(width: 260, height: 260)
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(Array(node.children.enumerated()), id: \.element.id) { row($1, color($0)) }
                    }
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 44)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Move “\(pending?.name ?? "")” to the Trash?", isPresented: $confirming, presenting: pending) { item in
            Button("Cancel", role: .cancel) {}
            Button("Move to Trash", role: .destructive) { Task { await model.trash(item) } }
        } message: { item in
            Text("\(item.url.path(percentEncoded: false))\n\n\(CleanupModel.format(item.size))\(item.isFolder ? ", including everything inside this folder" : ""). If it syncs with iCloud, it also disappears from your other devices.")
        }
    }

    private func ring(_ node: SpaceNode) -> some View {
        let total = max(Double(node.size), 1)
        var angle = -90.0
        let slices = node.children.enumerated().map { index, child in
            let start = angle
            angle += Double(child.size) / total * 360
            return (index: index, child: child, start: start, end: angle)
        }
        return ZStack {
            ForEach(slices, id: \.child.id) { s in
                let shape = Slice(start: .degrees(s.start), end: .degrees(s.end))
                shape.fill(color(s.index))
                    .overlay(shape.stroke(.black.opacity(0.35), lineWidth: 1))
                    .contentShape(shape)
                    .onTapGesture { model.open(s.child) }
                    .help("\(s.child.name): \(CleanupModel.format(s.child.size))")
            }
            Text(CleanupModel.format(node.size)).font(.title2.bold())
        }
    }

    private func row(_ item: SpaceNode, _ dot: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(dot).frame(width: 10, height: 10)
            Button {
                model.open(item)
            } label: {
                HStack {
                    Text(item.name).lineLimit(1).truncationMode(.middle)
                    if item.isFolder { Image(systemName: "chevron.right").font(.caption) }
                    Spacer()
                    Text(CleanupModel.format(item.size)).monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !item.isRest {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .help("Show in Finder")
                Button {
                    pending = item
                    confirming = true
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(!SpaceEngine().mayRemove(item))
                .help("Move to Trash…")
            }
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.22)))
    }
}
