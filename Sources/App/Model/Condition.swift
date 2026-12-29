/// The one thing worth knowing about the Mac right now.
enum Condition: Equatable {
    enum Part: CaseIterable { case cpu, gpu, ssd, battery }
    enum Level: Int, Comparable {
        case normal, warm, hot
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }
    case measuring, tooHot(Part), slowed, slowedSlightly, memoryShort, storageFull, batteryLow, gettingHot(Part), fine

    /// The most urgent one: what can do harm first, then what slows the Mac down, then what may soon do either.
    /// `slowdown` is the thermal state of macOS: 0 is none, negative is unknown.
    static func judge(ready: Bool, parts: [Part: Level], slowdown: Int, memory: Level, storage: Level, batteryLow: Bool) -> Condition {
        guard ready else { return .measuring }
        let first = { (level: Level) in Part.allCases.first { parts[$0] == level } }
        if let part = first(.hot) { return .tooHot(part) }
        if slowdown >= 2 { return .slowed }
        if memory == .hot { return .memoryShort }
        if storage == .hot { return .storageFull }
        if batteryLow { return .batteryLow }
        if slowdown == 1 { return .slowedSlightly }
        if memory == .warm { return .memoryShort }
        if let part = first(.warm) { return .gettingHot(part) }
        return .fine
    }
}
