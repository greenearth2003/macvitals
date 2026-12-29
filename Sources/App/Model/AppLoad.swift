import Foundation

/// How much an open app weighs on the Mac, and what would help.
/// Judged by what is measured alone, so it works for any app.
struct AppLoad: Identifiable, Equatable {
    /// What has to end before it can be quit or reopened, however much it takes. `awake` holds the reason that the app gives itself, or "".
    enum Block: Equatable { case microphone, sound, screen, awake(String), terminal, guardian }
    enum Advice: Equatable { case quitUnused, runLight, reopenGrown }
    struct Growth: Equatable { var bytes: Double, seconds: Double }

    let id: Int32
    var name: String
    var memory: Double          // bytes, as in Activity Monitor
    var processes: Int
    var cpu: Double?            // percent of one core, over the last minutes
    var open: Double            // seconds since it was opened
    var idle: Double            // seconds since it was last in front, or since MacVitals began to watch
    var seen = true             // false if it has not been in front since then, so nothing is known about its use yet
    var growth: Growth?         // since the first reading of it
    var tools: String?          // names of programs that it started, "" if they are not known, nil without any
    var block: Block?
    var advice: Advice?
}

/// What the Mac is short of. Then smaller loads are worth mentioning.
struct Strain: Equatable {
    var totalMemory: Double, memoryShort = false, hot = false
    /// Memory worth getting back: 3% of what the Mac has, so 500 MB of 16 GB.
    var heavy: Double { max(300e6, totalMemory * 0.03) * (memoryShort ? 0.5 : 1) }
    /// Percent of one core that an app in the background has no business using.
    var working: Double { hot ? 25 : 50 }
    var unused: Double { memoryShort ? 900 : 3600 }
}

extension AppLoad {
    func judged(under strain: Strain, light: Bool = false) -> Advice? {
        let closable = block == nil && tools == nil
        if closable, idle >= strain.unused, memory >= strain.heavy { return .quitUnused }
        if !light, block == nil || block == .terminal, idle >= 900, let cpu, cpu >= strain.working { return .runLight }
        if closable, let growth, growth.seconds >= 3600, growth.bytes >= strain.heavy, growth.bytes >= (memory - growth.bytes) / 2 { return .reopenGrown }
        return nil
    }

    /// Those with advice first, then the ones that take most. Memory and processor count alike, as shares of what the Mac has.
    static func heaviest(_ apps: [AppLoad], totalMemory: Double, cores: Int, count: Int) -> [AppLoad] {
        // In steps, with ties in a fixed order, so that they do not swap places all the time.
        func weight(_ app: AppLoad) -> Double { ((app.memory / totalMemory + (app.cpu ?? 0) / 100 / Double(max(cores, 1))) * 50).rounded() }
        return Array(apps.sorted { (($0.advice == nil ? 0 : 1), weight($0), $1.id) > (($1.advice == nil ? 0 : 1), weight($1), $0.id) }.prefix(count))
    }
}

/// What MacVitals remembers of an app while it is open. Times are in seconds of the Mac being awake, so a night with the lid closed does not count as unused.
struct AppTrack {
    let opened: Int
    private(set) var used: Double, seen = false
    private var first: (at: Double, memory: Double)?
    private var work = 0.0, marks: [(at: Double, work: Double)] = []

    init(opened: Int, now: Double) { (self.opened, used) = (opened, now) }

    mutating func inFront(at now: Double) { (used, seen) = (max(used, now), true) }

    /// `open`: seconds since the app was opened. `seconds`: of processor time since the last reading.
    mutating func add(memory: Double, seconds: Double, open: Double, now: Double) {
        // An app that is still starting would seem to grow.
        if first == nil, open >= 300 { first = (now, memory) }
        work += seconds
        marks.append((now, work))
        // Keeps one mark that is at least five minutes old.
        while marks.count > 2, now - marks[1].at >= 300 { marks.removeFirst() }
    }
    func idle(at now: Double) -> Double { max(0, now - used) }
    func growth(of memory: Double, at now: Double) -> AppLoad.Growth? { first.map { .init(bytes: memory - $0.memory, seconds: now - $0.at) } }
    /// Nil until four minutes are known: every app is busy for a moment now and then.
    func cpu(at now: Double) -> Double? {
        guard let oldest = marks.first, now - oldest.at >= 240 else { return nil }
        return (work - oldest.work) / (now - oldest.at) * 100
    }
}
