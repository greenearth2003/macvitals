import AppKit

/// Light, dark, or whatever macOS uses. Applies to every window at once.
enum Look: String, CaseIterable {
    case system, light, dark
    static let key = "appearance"
    static var saved: Look { UserDefaults.standard.string(forKey: key).flatMap(Look.init) ?? .system }
    @MainActor func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
