/// An app that runs light: on the efficiency cores, but with the performance cores whenever it needs them.
/// macOS only offers "all cores" and "no performance cores", so this decides from moment to moment which of the two the app gets.
struct LightRun: Equatable {
    /// All but `light` are full speed, and say why.
    enum Speed: Equatable { case light, inUse, awake, working }

    /// After it was used or played, so that a short look at another app or the pause between two songs changes nothing.
    static let grace = 20.0
    /// Heavy work gets full speed for this long. Most work is done by then. What is not may well never end, so it has to pause before it gets more.
    static let turn = 60.0, pause = 240.0

    let name: String, opened: Int
    private(set) var speed = Speed.light
    private var used = -Double.infinity, awake = -Double.infinity
    private var hungry = 0, calm = 0, turnBegan: Double?, nextTurn = -Double.infinity

    init(name: String, opened: Int) { (self.name, self.opened) = (name, opened) }

    /// `keepsAwake`: it plays, is in a call or does something else that must not stall.
    /// `demand`: how many cores its hungriest process could use since the last reading, or nil if that is too short ago to tell.
    mutating func step(inFront: Bool, keepsAwake: Bool, demand: Double?, now: Double) {
        if inFront { used = now }
        if keepsAwake { awake = now }
        if now - used < Self.grace { return settle(.inUse) }
        if now - awake < Self.grace { return settle(.awake) }
        guard let demand else { return speed == .light || speed == .working ? () : settle(.light) }
        if let began = turnBegan {
            calm = demand < 0.5 ? calm + 1 : 0
            if calm >= 2 { return settle(.light) }
            if now - began >= Self.turn { nextTurn = now + Self.pause; return settle(.light) }
            return
        }
        // One busy moment is no heavy work.
        hungry = demand >= 0.9 ? hungry + 1 : 0
        if hungry >= 2, now >= nextTurn { settle(.working); turnBegan = now } else { speed = .light }
    }
    private mutating func settle(_ new: Speed) { (speed, turnBegan, hungry, calm) = (new, nil, 0, 0) }
}
