import SwiftUI

/// How large the small text is. Headline numbers are large already and stay as they are.
enum TextSize: Int, CaseIterable {
    case normal = 100, large = 120, largest = 150
    static let key = "textSize"
    private(set) static var current = TextSize(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .normal

    static var scale: Double { Double(current.rawValue) / 100 }
    /// The width or height of something that holds small text.
    static func fit(_ size: Double) -> Double { size * scale }
    /// `size`, and this much more for each doubling of the text.
    static func grow(_ size: Double, by more: Double) -> Double { size + (scale - 1) * more }
    /// Whether two parts no longer fit side by side in a window this wide.
    static func stacks(in width: Double) -> Bool { width < 900 * scale }

    func apply() {
        Self.current = self
        UserDefaults.standard.set(rawValue, forKey: Self.key)
    }
}

extension Font {
    /// The size is what it is at 100%. From 17 points on, text only grows once the small text catches up with it.
    static func text(_ size: Double, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size <= 16 ? TextSize.fit(size) : max(size, TextSize.fit(16)), weight: weight)
    }
}

/// True where larger text leaves no room for two parts side by side.
private struct StackedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var stacked: Bool {
        get { self[StackedKey.self] }
        set { self[StackedKey.self] = newValue }
    }
}
private struct StackedReader: ViewModifier {
    @State private var stacked = false
    func body(content: Content) -> some View {
        content.environment(\.stacked, stacked).onGeometryChange(for: Bool.self) { TextSize.stacks(in: $0.size.width) } action: { stacked = $0 }
    }
}
extension View {
    func readsStacked() -> some View { modifier(StackedReader()) }

    /// For buttons that are small at 100%.
    @ViewBuilder func smallControl() -> some View {
        switch TextSize.current {
        case .normal: controlSize(.small)
        case .large: controlSize(.regular).font(.text(11))
        case .largest: controlSize(.large).font(.text(11))
        }
    }
}

/// Two cards next to each other, or one above the other where larger text leaves no room for that.
struct Pair<Content: View>: View {
    @Environment(\.stacked) private var stacked
    @ViewBuilder let content: Content
    var body: some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(spacing: 14))
        layout { content }
    }
}
