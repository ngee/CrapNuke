import SwiftUI

struct ContentView: View {
    @State private var selection = AppSection.smartScan
    @State private var cleanup = CleanupModel()
    @State private var largeFiles = LargeFilesModel()
    @State private var uninstaller = UninstallModel()
    @State private var spaceMap = SpaceMapModel()
    @State private var duplicates = DuplicatesModel()
    @State private var similar = SimilarModel()
    @State private var clutter = ClutterModel()
    @State private var orphans = OrphansModel()
    @State private var browsers = BrowsersModel()
    @State private var showOrphans = false
    @State private var crapScan = CrapScanModel()

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(selection: $selection)
            if selection == .smartScan {
                CrapScanView(model: crapScan, cleanup: cleanup, largeFiles: largeFiles,
                             duplicates: duplicates, similar: similar, uninstaller: uninstaller) { selection = $0 }
            } else if selection == .cleanup {
                CleanupView(model: cleanup)
            } else if selection == .largeFiles {
                LargeFilesView(model: largeFiles)
            } else if selection == .uninstaller {
                TabbedPage(titles: ("Installed apps", "Leftovers"), second: $showOrphans) {
                    UninstallView(model: uninstaller)
                } secondView: {
                    OrphansView(model: orphans)
                }
            } else if selection == .spaceMap {
                SpaceMapView(model: spaceMap)
            } else if selection == .duplicates {
                DuplicatesView(model: duplicates)
            } else if selection == .similarPhotos {
                SimilarView(model: similar)
            } else if selection == .photoClutter {
                ClutterView(model: clutter)
            } else if selection == .browsers {
                BrowsersView(model: browsers)
            } else if selection == .speed {
                SpeedView()
            }
        }
        .background(
            LinearGradient(colors: selection.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: selection)
    }
}

struct Sidebar: View {
    @Binding var selection: AppSection

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("CrapNuke")
                .font(.title2.bold())
                .padding(.horizontal, 12)
                .padding(.bottom, 16)

            ForEach(AppSection.allCases) { section in
                Button {
                    selection = section
                } label: {
                    Label(section.title, systemImage: section.symbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 9)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(.white.opacity(selection == section ? 0.18 : 0))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 52)
        .frame(width: 210)
        .background(.black.opacity(0.28))
    }
}

struct SectionView: View {
    let section: AppSection
    /// Settings to choose before scanning, shown above the Scan button.
    var options: AnyView? = nil
    let scan: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Spacer()

            ZStack {
                Circle().fill(.white.opacity(0.08)).frame(width: 230, height: 230)
                Circle().fill(.white.opacity(0.10)).frame(width: 170, height: 170)
                Image(systemName: section.symbol)
                    .font(.system(size: 78, weight: .light))
            }

            Text(section.title)
                .font(.system(size: 34, weight: .bold))
            Text(section.subtitle)
                .font(.title3)
                .foregroundStyle(.white.opacity(0.75))

            Spacer()

            if let options { options }
            ScanButton(action: scan)
            .padding(.bottom, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ScanButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("Scan")
                .font(.title2.weight(.semibold))
                .frame(width: 104, height: 104)
                .background(Circle().fill(.white.opacity(hovering ? 0.30 : 0.18)))
                .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering ? 1.06 : 1)
        .animation(.spring(duration: 0.3), value: hovering)
        .onHover { hovering = $0 }
    }
}

struct ProgressRing: View {
    let value: Double

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.2), lineWidth: 14)
            Circle().trim(from: 0, to: value)
                .stroke(.white, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int(value * 100))%").font(.system(size: 34, weight: .bold)).monospacedDigit()
        }
        .frame(width: 170, height: 170)
        .animation(.linear(duration: 0.2), value: value)
    }
}

/// Stops a scan. Never offered while files are being removed.
struct CancelButton: View {
    let action: () -> Void

    var body: some View {
        Button("Cancel", action: action)
            .controlSize(.large)
            .keyboardShortcut(.cancelAction)
    }
}
