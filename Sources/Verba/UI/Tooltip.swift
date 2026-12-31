import SwiftUI

/// A tooltip drawn by the app: the system's `.help` doesn't reliably show under the hidden title bar.
private struct Tooltip: ViewModifier {
    let text: String
    /// For controls at the bottom of the window.
    let above: Bool
    @State private var hovering = false
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering = $0 }
            .task(id: hovering) {
                if hovering { try? await Task.sleep(for: .milliseconds(350)) }
                if !Task.isCancelled { visible = hovering }
            }
            .overlay(alignment: above ? .top : .bottomTrailing) {
                if visible {
                    Text(text)
                        .scaledFont(11)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.1)))
                        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                        .offset(y: above ? -28 : 28)
                        .allowsHitTesting(false)
                }
            }
            .accessibilityHint(text)
    }
}

extension View {
    func tooltip(_ text: String, above: Bool = false) -> some View {
        modifier(Tooltip(text: text, above: above))
    }
}
