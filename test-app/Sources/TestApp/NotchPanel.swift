import SwiftUI

/// A black panel that grows out of the notch. iOS only lets an app draw here
/// while the app is open.
struct NotchPanel: View {
    @Binding var isOpen: Bool
    let taps: Int

    var body: some View {
        GeometryReader { proxy in
            let notchHeight = proxy.safeAreaInsets.top
            let openWidth = max(proxy.size.width - 24, 0)
            let openHeight = notchHeight + 64

            HStack {
                Label("Hello from the notch", systemImage: "sparkles")
                Spacer()
                Text("\(taps)")
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .padding(.top, notchHeight)
            .frame(width: openWidth, height: openHeight)
            .frame(width: isOpen ? openWidth : 150, height: isOpen ? openHeight : 24)
            .background(.black)
            .clipShape(UnevenRoundedRectangle(
                bottomLeadingRadius: isOpen ? 36 : 16,
                bottomTrailingRadius: isOpen ? 36 : 16
            ))
            .opacity(isOpen ? 1 : 0)
            .onTapGesture { isOpen = false }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(edges: .top)
        }
        .animation(.spring(duration: 0.45, bounce: 0.25), value: isOpen)
        .allowsHitTesting(isOpen)
        .accessibilityHidden(!isOpen)
    }
}
