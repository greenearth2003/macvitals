import SwiftUI

extension Color {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        func ns(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark) : ns(light) })
    }
    static let page = dynamic(0xf5f5f7, 0x0e0e10)
    static let card = dynamic(0xffffff, 0x191919)
    static let hairline = dynamic(0xe7e7e7, 0x303030)
    static let track = dynamic(0xececee, 0x2a2a2c)
    static let chosen = dynamic(0xe3e3e7, 0x2e2e31)      // the open tab
    static let ink = dynamic(0x191919, 0xefefef)
    static let ink2 = dynamic(0x666666, 0x9c9c9c)
    static let metalLight = dynamic(0xeceef1, 0x5a5c61), metal = dynamic(0xd3d6db, 0x46484c), metalDark = dynamic(0xb9bdc4, 0x323437)
    static let socket = dynamic(0x34363a, 0x0d0d0e)
    // Series colors, in fixed order (validated for color blindness as a set).
    static let blue1 = dynamic(0x257de0, 0x338ced)
    static let orange2 = dynamic(0xf47230, 0xe76624)
    static let green4 = dynamic(0x2ea043, 0x3fb950)
    static let aqua3 = dynamic(0x00b894, 0x00a888)
    // Status colors: always shown with an icon or a word.
    static let good = Color(red: 0.04, green: 0.67, blue: 0.14)
    static let warning = Color(red: 0.98, green: 0.70, blue: 0.08)
    static let critical = Color(red: 0.86, green: 0.24, blue: 0.24)
}

/// Corners come in three sizes. What lies inside a card is rounded less than the card, so that the corners run side by side.
enum Radius { static let card = 14.0, inner = 8.0, small = 5.0 }

extension Condition.Level {
    /// Blue is for data. Yellow and red only ever mean that something needs attention.
    var color: Color {
        switch self {
        case .normal: .blue1
        case .warm: .warning
        case .hot: .critical
        }
    }
}

extension Condition {
    var icon: String {
        switch self {
        case .measuring: "hourglass"
        case .tooHot: "flame.fill"
        case .fine: "checkmark.circle.fill"
        case .batteryLow: "battery.25percent"
        default: "exclamationmark.triangle.fill"
        }
    }
    var color: Color {
        switch self {
        case .measuring: .ink2
        case .fine: .good
        case .tooHot, .storageFull, .batteryLow: .critical
        default: .warning
        }
    }
    var sentence: String {
        switch self {
        case .measuring: tr("Measuring…")
        case .tooHot(let part): tr("%@ is too hot", part.name)
        case .slowed: tr("Slowed down a lot to cool off")
        case .slowedSlightly: tr("Slowed down a little to stay cool")
        case .memoryShort: tr("Memory is running short")
        case .storageFull: tr("Storage is almost full")
        case .batteryLow: tr("The battery is almost empty")
        case .gettingHot(let part): tr("%@ is getting hot", part.name)
        case .fine: tr("Everything looks good")
        }
    }
}
extension Condition {
    /// Whether quitting an app may help.
    var comesFromApps: Bool {
        switch self {
        case .memoryShort, .slowed, .slowedSlightly, .tooHot(.cpu), .gettingHot(.cpu), .tooHot(.gpu), .gettingHot(.gpu): true
        default: false
        }
    }
}
extension Condition.Part {
    var name: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .ssd: "SSD"
        case .battery: tr("Battery")
        }
    }
}

extension Animation {
    static let value = Animation.spring(duration: 0.5, bounce: 0.12)
    static let page = Animation.spring(duration: 0.38, bounce: 0.14)
}

/// True when animations should stay off: Reduce Motion, or Low Power Mode.
private struct CalmKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var calm: Bool {
        get { self[CalmKey.self] }
        set { self[CalmKey.self] = newValue }
    }
}
private struct CalmReader: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    func body(content: Content) -> some View {
        content.environment(\.calm, reduceMotion || lowPower)
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
    }
}
extension View {
    /// Goes on the root view of every window.
    func readsCalm() -> some View { modifier(CalmReader()) }
}

enum Format {
    /// Memory counts in 1024s; pass 1000 for disk sizes, as Finder does.
    static func bytes(_ b: Double, unit base: Double = 1024) -> String {
        var v = b, unit = 0
        while v >= 1000, unit < 4 { v /= base; unit += 1 }
        return (unit > 0 && v < 10 ? fmt("%.1f", v) : fmt("%.0f", v)) + " " + ["B", "KB", "MB", "GB", "TB"][unit]
    }
    static func rate(_ b: Double) -> String { bytes(b) + "/s" }
    /// Speed of a cable or link.
    static func link(_ bits: Double) -> String { bits >= 1e9 ? fmt("%.*f Gbps", bits.truncatingRemainder(dividingBy: 1e9) == 0 ? 0 : 1, bits / 1e9) : fmt("%.*f Mbps", bits < 1e7 ? 1 : 0, bits / 1e6) }
    static func percent(_ f: Double) -> String { fmt("%.0f%%", f * 100) }
    /// Temperatures come in °C and are shown in the unit chosen in Settings.
    static func temp(_ t: Double?, decimals: Int = 0, space: String = "") -> String {
        let unit = TemperatureUnit.current
        return t.map { fmt("%.*f", decimals, unit.from(celsius: $0)) + space + unit.symbol } ?? "–"
    }
    static func temp0(_ t: Double) -> String { temp(t, space: " ") }
    static func temp1(_ t: Double?) -> String { temp(t, decimals: 1, space: " ") }
    static func watts(_ w: Double?) -> String { w.map { fmt("%.1f W", $0) } ?? "–" }
    static func duration(_ minutes: Int) -> String { minutes >= 48 * 60 ? tr("%d days %d h", minutes / 1440, minutes % 1440 / 60) : minutes >= 60 ? tr("%d h %d min", minutes / 60, minutes % 60) : tr("%d min", minutes) }
    /// "9 h", or "3 days": how long something has lasted, without more detail than anyone needs.
    static func span(_ seconds: Double) -> String {
        seconds < 3600 ? tr("%d min", Int(seconds / 60)) : seconds < 48 * 3600 ? tr("%d h", Int(seconds / 3600)) : tr("%d days", Int(seconds / 86400))
    }
    static func age(_ years: Double) -> String {
        let months = Int(years * 12)
        return years >= 1 ? tr("%.1f years", years) : months > 1 ? tr("%d months", months) : months == 1 ? tr("1 month") : tr("Less than a month")
    }
    /// To five minutes, for what is only an estimate.
    static func rough(_ minutes: Int) -> String { duration(max(5, (minutes + 2) / 5 * 5)) }
    /// "3 min ago", to half a minute.
    static func ago(_ seconds: Double) -> String {
        let minutes = (seconds / 30).rounded() / 2
        if minutes >= 60 { return tr("%@ ago", duration(Int(minutes))) }
        return minutes < 0.5 ? " " : tr("%@ min ago", fmt(minutes == minutes.rounded() ? "%.0f" : "%.1f", minutes))
    }
    static func month(_ d: Date) -> String {
        guard Language.isVietnamese else { return d.formatted(.dateTime.month(.abbreviated).year().locale(Language.locale)) }
        let c = Calendar(identifier: .gregorian).dateComponents([.month, .year], from: d)
        return "\(c.month ?? 1)/\(c.year ?? 0)"
    }
    static func day(_ d: Date) -> String { d.formatted(.dateTime.day().month(Language.isVietnamese ? .defaultDigits : .abbreviated).year().locale(Language.locale)) }
}

/// Number that changes with every sample. Shown as is: SwiftUI's rolling digits rebuild the window on
/// every frame. Headline numbers use Ticker, which rolls without that cost.
struct Live: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).monospacedDigit() }
}

struct Card<Content: View, Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.ink)
                Spacer(minLength: 8)
                trailing.font(.system(size: 12)).foregroundStyle(Color.ink2)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(CardSurface())
    }
}

/// Says that something can be clicked: it gets darker (in the dark look, lighter) under the pointer.
private struct Hover<S: Shape>: ViewModifier {
    let shape: S, on: Bool, strength: Double
    @State private var over = false
    @Environment(\.isEnabled) private var enabled
    func body(content: Content) -> some View {
        content
            .contentShape(shape)
            .overlay { shape.fill(Color.ink.opacity(strength)).opacity(over && on && enabled ? 1 : 0).animation(.easeOut(duration: 0.12), value: over).allowsHitTesting(false) }
            .onHover { over = $0 }
            .onChange(of: enabled) { over = false }     // a click may have led to another page
    }
}
extension View {
    /// For the label of a `.plain` button. The whole shape can be clicked. The label of a `.borderless` one never learns where the pointer is.
    func hover(_ shape: some Shape, on: Bool = true, strength: Double = 0.08) -> some View { modifier(Hover(shape: shape, on: on, strength: strength)) }
    /// The same around a few words or an icon, without taking more room than they do.
    func hoverWords() -> some View {
        padding(.horizontal, 7).padding(.vertical, 4).hover(.rect(cornerRadius: Radius.inner, style: .continuous)).padding(.horizontal, -7).padding(.vertical, -4)
    }
}

/// One quiet outline. A card does nothing when clicked, so it does not move under the pointer either.
struct CardSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.hairline))
    }
}

extension Card where Trailing == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}
