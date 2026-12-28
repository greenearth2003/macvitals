// Tests of when a heat warning is sent.
import Foundation

@main
struct HeatAlarmTest {
    /// Feeds stretches of (seconds, temperature, limit), one reading every `step` seconds, and returns when warnings fired.
    static func warnings(cooling: Double = 8, step: Int = 2, _ stretches: [(Int, Double?, Double)]) -> [Int] {
        var alarm = HeatAlarm(cooling: cooling), time = 0, fired: [Int] = []
        for (seconds, temp, limit) in stretches {
            for _ in 0..<(seconds / step) {
                if alarm.check(temp, limit: limit, at: Date(timeIntervalSince1970: Double(time))) { fired.append(time) }
                time += step
            }
        }
        return fired
    }

    static func main() {
        let cases: [(String, [Int], [Int])] = [
            ("silent at exactly the limit", warnings([(100, 90, 90)]), []),
            ("one warning after 10 seconds", warnings([(2000, 95, 90)]), [10]),
            ("short spikes are ignored", warnings([(8, 99, 90), (10, 70, 90), (8, 99, 90), (10, 70, 90)]), []),
            ("wobbling around the limit is one hot spell", warnings([(20, 95, 90), (700, 88, 90), (40, 95, 90)]), [10]),
            ("warns again after cooling down", warnings([(20, 95, 90), (700, 70, 90), (40, 95, 90)]), [10, 730]),
            ("at most one warning in 10 minutes", warnings([(20, 95, 90), (100, 70, 90), (600, 95, 90)]), [10, 610]),
            ("uses the limit it is given", warnings([(60, 75, 70)]), [10]),
            ("a lowered limit warns again", warnings([(20, 95, 90), (40, 95, 80)]), [10, 30]),
            ("a raised limit stays silent", warnings([(8, 95, 90), (60, 95, 100)]), []),
            ("battery just above its limit", warnings(cooling: 3, [(20, 44, 45), (30, 46, 45)]), [30]),
            ("no sensor, no warning", warnings([(60, nil, 45)]), []),
            ("works with one reading every 10 seconds", warnings(step: 10, [(60, 95, 90)]), [10]),
        ]
        var alarm = HeatAlarm(cooling: 8)
        for t in 0..<12 { _ = alarm.check(95, limit: 90, at: Date(timeIntervalSince1970: Double(t))) }
        let hot = alarm.hot
        _ = alarm.check(89, limit: 90, at: Date(timeIntervalSince1970: 12))
        var failures = 0
        func report(_ name: String, _ ok: Bool) {
            print(ok ? "ok  " : "FAIL", name)
            if !ok { failures += 1 }
        }
        for (name, got, want) in cases { report(name, got == want) }
        report("the menu bar flame goes out below the limit", hot && !alarm.hot)
        print("\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
