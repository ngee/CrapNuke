import SwiftUI

/// A page with two views and a switch between them.
struct TabbedPage<First: View, Second: View>: View {
    let titles: (String, String)
    @Binding var second: Bool
    @ViewBuilder let firstView: First
    @ViewBuilder let secondView: Second

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $second) {
                Text(titles.0).tag(false)
                Text(titles.1).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 14)
            if second { secondView } else { firstView }
        }
    }
}
