import Foundation

/// Decides when a temperature deserves a warning: above the limit for a while, once per hot spell.
struct HeatAlarm {
    let cooling: Double                     // °C it has to drop below the limit before the next warning
    let sustained = 10.0, pause = 600.0     // seconds above the limit first, and at least between warnings
    private(set) var limit = Double.infinity
    private(set) var hot = false            // above the limit right now, and for a while already
    private var since: Date?, last: Date?
    private var armed = true

    init(cooling: Double) { self.cooling = cooling }

    mutating func check(_ temp: Double?, limit new: Double, at now: Date) -> Bool {
        if new != limit { (limit, since, last, armed) = (new, nil, nil, true) }     // a new limit starts afresh
        guard let temp, temp > limit else {
            (since, hot) = (nil, false)
            if let temp, temp <= limit - cooling { armed = true }
            return false
        }
        let start = since ?? now
        since = start
        hot = now.timeIntervalSince(start) >= sustained
        guard armed, hot, last.map({ now.timeIntervalSince($0) >= pause }) ?? true else { return false }
        (armed, last) = (false, now)
        return true
    }
}
