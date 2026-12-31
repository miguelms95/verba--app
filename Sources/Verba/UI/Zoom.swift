import SwiftUI

/// Text size of the main window: ⌘+, ⌘− and ⌥⌘0.
enum Zoom {
    static let key = "zoom"
    static let range = 0.8...1.5

    static func step(_ zoom: Double, by delta: Double) -> Double {
        let next = ((zoom + delta) * 10).rounded() / 10
        return min(max(next, range.lowerBound), range.upperBound)
    }
}

private struct ZoomKey: EnvironmentKey {
    static let defaultValue = 1.0
}

extension EnvironmentValues {
    var zoom: Double {
        get { self[ZoomKey.self] }
        set { self[ZoomKey.self] = newValue }
    }
}

private struct ScaledFont: ViewModifier {
    @Environment(\.zoom) private var zoom
    let size: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View {
        content.font(.system(size: size * zoom, weight: weight))
    }
}

extension View {
    /// A system font that follows the zoom level.
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular) -> some View {
        modifier(ScaledFont(size: size, weight: weight))
    }
}

struct ZoomCommands: Commands {
    let model: AppModel
    @AppStorage(Zoom.key) private var zoom = 1.0

    var body: some Commands {
        let _ = model.appLanguage
        CommandGroup(after: .toolbar) {
            Button(tr("Zoom In")) { zoom = Zoom.step(zoom, by: 0.1) }
                .keyboardShortcut("+", modifiers: .command)
            Button(tr("Zoom Out")) { zoom = Zoom.step(zoom, by: -0.1) }
                .keyboardShortcut("-", modifiers: .command)
            Button(tr("Actual Size")) { zoom = 1 }
                .keyboardShortcut("0", modifiers: [.command, .option])
        }
    }
}
