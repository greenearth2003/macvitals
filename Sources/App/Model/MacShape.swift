import Foundation

/// What a Mac looks like from the side, for the drawing on the Ports page.
enum MacShape: CaseIterable {
    case airM1, pro13, neo, air, pro, other

    /// `name` is what the Mac calls itself, such as "MacBook Air (13-inch, M4, 2025)". A MacBook that is newer than this
    /// app is drawn like the known one with the same ports.
    init(name: String, hasMagSafe: Bool, hasHDMI: Bool) {
        self = if !name.hasPrefix("MacBook") { .other }
            else if name.contains("Neo") { .neo }
            else if name.contains("Air"), !hasMagSafe { .airM1 }
            else if name.contains("Air") { .air }
            else if name.contains("14-inch") || name.contains("16-inch") || hasHDMI { .pro }
            else { hasMagSafe ? .air : .pro13 }
    }

    enum Socket {
        case magsafe, usbC, usbA, hdmi, card, headphones, unknown
        /// From the name of a port, such as "USB-C 1".
        init(_ port: String) {
            self = port.hasPrefix("MagSafe") ? .magsafe : port.hasPrefix("USB-C") ? .usbC : port.hasPrefix("USB-A") ? .usbA
                : port.hasPrefix("HDMI") ? .hdmi : port.hasPrefix("SD") ? .card : .unknown
        }
    }
    /// A socket on the Mac: one of the measured ports, by its place in the list, or one that is only drawn.
    enum Slot: Hashable { case port(Int), drawn(Socket) }

    /// The sockets of each side, from the screen outward. All of them are on the left for a Mac without sides.
    /// A MacBook Neo has everything on the left: the headphones are at the front, next to the speaker.
    func slots(_ ports: [(name: String, onRight: Bool)]) -> (left: [Slot], right: [Slot]) {
        let all = ports.enumerated().map { (index: $0.offset, socket: Socket($0.element.name), onRight: $0.element.onRight) }
        if self == .other { return (all.map { .port($0.index) }, []) }
        let left = all.filter { !$0.onRight }.map { Slot.port($0.index) }, right = all.filter(\.onRight)
        if self == .neo { return (left + right.map { .port($0.index) } + [.drawn(.headphones)], []) }
        guard self == .pro else { return (left, right.map { .port($0.index) } + [.drawn(.headphones)]) }
        func measured(_ match: (Socket) -> Bool) -> [Slot] { right.filter { match($0.socket) }.map { .port($0.index) } }
        let hdmi = measured { $0 == .hdmi }, card = measured { $0 == .card }
        return (left + [.drawn(.headphones)],
                (hdmi.isEmpty ? [.drawn(.hdmi)] : hdmi) + measured { $0 != .hdmi && $0 != .card } + (card.isEmpty ? [.drawn(.card)] : card))
    }
}
