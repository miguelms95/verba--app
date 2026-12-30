import AppKit

enum Theme: String, CaseIterable {
    case system, light, dark

    var name: String { rawValue.capitalized }

    /// For every window of the app. The notch stays black either way.
    @MainActor func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
