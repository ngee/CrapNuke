import SwiftUI

/// The Crap Scan screen, before and after scanning. It only displays; all actions are passed in.
struct CrapResults: View {
    struct Numbers: Codable, Equatable {
        var junk = "", largeFiles = "", helpers = 0, apps = 0, duplicates = 0
        /// Optional so that numbers saved before this existed still load.
        var similar: Int?
    }

    let numbers: Numbers
    /// False until a scan has finished: numbers show as dashes and the round button says Scan.
    var scanned = true
    /// When the numbers shown come from an earlier run of the app.
    var lastScan: Date?
    private var hasNumbers: Bool { scanned || lastScan != nil }
    var report: String?
    var busy = false
    @Binding var cleanupTicked: Bool
    var canRun = true
    let startOver: () -> Void
    let review: (AppSection) -> Void
    let run: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Text("Crap Scan").font(.headline).foregroundStyle(.white.opacity(0.7))
                HStack {
                    Button(action: startOver) {
                        Label("Start Over", systemImage: "arrow.counterclockwise")
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .opacity(scanned ? 1 : 0)
                    Spacer()
                }
            }
            Text(headline)
                .font(.system(size: 24, weight: .medium))
                .multilineTextAlignment(.center)
            if let report {
                Text(report).font(.callout).multilineTextAlignment(.center)
            }

            HStack(spacing: 14) {
                card(.cleanup, "Cleanup", hasNumbers ? numbers.junk + " of junk" : "–", "to clean", .green, ticked: $cleanupTicked)
                card(.largeFiles, "Large Files", hasNumbers ? numbers.largeFiles : "–", "in big files", .orange)
                card(.speed, "Performance", count(numbers.helpers, "item"), "starting by itself", .red)
            }
            HStack(spacing: 14) {
                card(.uninstaller, "Applications", count(numbers.apps, "app"), "installed", .blue)
                card(.duplicates, "My Clutter", count(numbers.duplicates, "duplicate"), "to review", .teal)
                card(.similarPhotos, "Photos", numbers.similar.map { count($0, "look-alike") } ?? "–", "to compare", .pink)
            }

            Button(action: run) {
                Group {
                    if busy { ProgressView() } else { Text(scanned ? "Run" : "Scan").font(.title2.weight(.semibold)) }
                }
                .frame(width: 84, height: 84)
                .background(Circle().fill(LinearGradient(
                    colors: [Color(red: 0.85, green: 0.28, blue: 0.92), Color(red: 0.55, green: 0.12, blue: 0.70)],
                    startPoint: .top, endPoint: .bottom)))
                .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 2))
                .shadow(color: .purple.opacity(0.8), radius: 16)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canRun || busy)
            .opacity(canRun || busy ? 1 : 0.4)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 16)
    }

    private var headline: String {
        if scanned { return "Your crap is ready to nuke. Look what we found:" }
        guard let lastScan else { return "Ready to find your crap? Press Scan." }
        return "Last scan: \(lastScan.formatted(date: .abbreviated, time: .shortened)). Press Scan to refresh."
    }

    private func count(_ n: Int, _ word: String) -> String {
        hasNumbers ? "\(n) \(word)\(n == 1 ? "" : "s")" : "–"
    }

    private func card(_ section: AppSection, _ title: String, _ headline: String, _ detail: String,
                      _ tint: Color, ticked: Binding<Bool>? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let ticked {
                    Button { ticked.wrappedValue.toggle() } label: {
                        Image(systemName: ticked.wrappedValue ? "checkmark.square.fill" : "square")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                }
                Text(title).font(.headline).foregroundStyle(.white.opacity(0.8))
            }
            Spacer(minLength: 30)
            Text(headline)
                .font(.system(size: 26, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.5)
            HStack {
                Text(detail).foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                Button { review(section) } label: {
                    Text("Review")
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 9).fill(.white.opacity(0.18)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 130, maxHeight: .infinity, alignment: .topLeading)
        .background(alignment: .topTrailing) { badge(section.symbol, tint) }
        .background(LinearGradient(colors: [.white.opacity(0.07), tint.opacity(0.35)],
                                   startPoint: .leading, endPoint: .topTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.15)))
    }

    /// Our own glossy icon, peeking out of the card's corner.
    private func badge(_ symbol: String, _ tint: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28)
                .fill(LinearGradient(colors: [tint, tint.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.35), lineWidth: 2))
                .rotationEffect(.degrees(18))
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .bold))
                .shadow(radius: 4, y: 3)
        }
        .frame(width: 92, height: 92)
        .shadow(color: .black.opacity(0.35), radius: 8, y: 5)
        .offset(x: 14, y: -14)
    }
}
