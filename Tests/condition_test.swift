// Tests of which condition the overview names when there are several.
@main
struct ConditionTest {
    static func judge(ready: Bool = true, _ parts: [Condition.Part: Condition.Level] = [:], slowdown: Int = 0, memory: Condition.Level = .normal, storage: Condition.Level = .normal, batteryLow: Bool = false) -> Condition {
        .judge(ready: ready, parts: parts, slowdown: slowdown, memory: memory, storage: storage, batteryLow: batteryLow)
    }
    static func main() {
        let cases: [(String, Condition, Condition)] = [
            ("nothing measured yet", judge(ready: false, [.cpu: .hot], slowdown: 3), .measuring),
            ("nothing wrong", judge([.cpu: .normal, .battery: .normal]), .fine),
            ("unknown thermal state is not a problem", judge(slowdown: -1), .fine),
            ("a hot part comes before everything", judge([.battery: .hot, .cpu: .warm], slowdown: 3, memory: .hot, storage: .hot, batteryLow: true), .tooHot(.battery)),
            ("strong throttling before memory", judge(slowdown: 2, memory: .hot), .slowed),
            ("memory that ran out before a full drive", judge(slowdown: 1, memory: .hot, storage: .hot), .memoryShort),
            ("a full drive before a low battery", judge(storage: .hot, batteryLow: true), .storageFull),
            ("a low battery before slight throttling", judge(slowdown: 1, batteryLow: true), .batteryLow),
            ("slight throttling explains a warm part", judge([.cpu: .warm], slowdown: 1, memory: .warm), .slowedSlightly),
            ("memory getting short before a warm part", judge([.gpu: .warm], memory: .warm), .memoryShort),
            ("warm parts in a fixed order", judge([.battery: .warm, .gpu: .warm]), .gettingHot(.gpu)),
            ("a drive that is filling up is left to its card", judge(storage: .warm), .fine),
        ]
        var failures = 0
        for (name, got, wanted) in cases {
            print(got == wanted ? "ok  " : "FAIL", name, got == wanted ? "" : "got \(got), wanted \(wanted)")
            if got != wanted { failures += 1 }
        }
        print("\(cases.count) checks, \(failures) failed")
        if failures > 0 { fatalError() }
    }
}
