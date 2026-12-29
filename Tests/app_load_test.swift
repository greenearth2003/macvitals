// Tests of when MacVitals suggests to quit or reopen an app.
@main
struct AppLoadTest {
    static func main() {
        var checks = 0, failures = 0
        func check(_ name: String, _ ok: Bool) { checks += 1; if !ok { failures += 1 }; print(ok ? "ok  " : "FAIL", name) }
        let gb = 1024.0 * 1024 * 1024, hour = 3600.0
        let calm = Strain(totalMemory: 16 * gb), short = Strain(totalMemory: 16 * gb, memoryShort: true), hot = Strain(totalMemory: 16 * gb, hot: true)
        func app(_ id: Int32 = 1, memory: Double = 1, cpu: Double? = 0, idle: Double = 0, growth: AppLoad.Growth? = nil, tools: String? = nil, block: AppLoad.Block? = nil) -> AppLoad {
            AppLoad(id: id, name: "App", memory: memory * gb, processes: 1, cpu: cpu, open: 5 * hour, idle: idle, growth: growth, tools: tools, block: block)
        }

        check("an app in use is left alone", app(memory: 6, cpu: 300).judged(under: calm) == nil)
        check("a big one that nobody uses can go", app(idle: 2 * hour).judged(under: calm) == .quitUnused)
        check("not after half an hour", app(idle: hour / 2).judged(under: calm) == nil)
        check("unless memory is short", app(idle: hour / 2).judged(under: short) == .quitUnused)
        check("a small one that nobody uses may stay", app(memory: 0.2, idle: 9 * hour).judged(under: calm) == nil)
        check("one that works in the background is named", app(memory: 0.2, cpu: 80, idle: hour / 2).judged(under: calm) == .runLight)
        check("a hot Mac is less patient", app(memory: 0.2, cpu: 30, idle: hour / 2).judged(under: hot) == .runLight && app(memory: 0.2, cpu: 30, idle: hour / 2).judged(under: calm) == nil)
        check("unknown load is no reason", app(memory: 0.2, cpu: nil, idle: hour / 2).judged(under: hot) == nil)
        check("one that has grown is better reopened, even if it is in use", app(memory: 3, growth: .init(bytes: 1.4 * gb, seconds: 3 * hour)).judged(under: calm) == .reopenGrown)
        check("growth within an hour is only use", app(memory: 3, growth: .init(bytes: 1.4 * gb, seconds: hour / 2)).judged(under: calm) == nil)
        check("a little growth of a big one is nothing", app(memory: 6, growth: .init(bytes: 0.6 * gb, seconds: 9 * hour)).judged(under: calm) == nil)
        check("nor is shrinking", app(memory: 1, growth: .init(bytes: -2 * gb, seconds: 9 * hour)).judged(under: calm) == nil)
        check("one that runs light already needs no advice about it", app(memory: 0.2, cpu: 80, idle: hour).judged(under: hot, light: true) == nil && app(cpu: 80, idle: 2 * hour).judged(under: calm, light: true) == .quitUnused)
        check("work in a terminal can run light, but not be quit", app(memory: 9, cpu: 80, idle: 9 * hour, tools: "node", block: .terminal).judged(under: calm) == .runLight)
        for block in [AppLoad.Block.sound, .microphone, .screen, .awake("Downloading"), .guardian] {
            check("never one that is \(block)", app(memory: 9, cpu: 300, idle: 9 * hour, block: block).judged(under: short) == nil)
        }
        check("nor one that runs other programs", app(memory: 9, idle: 9 * hour, tools: "node").judged(under: short) == nil && app(memory: 9, idle: 9 * hour, tools: "").judged(under: short) == nil && app(memory: 9, idle: 9 * hour, block: .terminal).judged(under: short) == nil)
        check("what is heavy depends on the Mac", Strain(totalMemory: 8 * gb).heavy < 320e6 && Strain(totalMemory: 64 * gb).heavy > 2e9)

        var advised = app(4, memory: 0.6); advised.advice = .quitUnused
        let order = AppLoad.heaviest([app(1, memory: 1), app(2, memory: 4), app(3, memory: 0.5, cpu: 500), advised, app(5, memory: 2)], totalMemory: 16 * gb, cores: 10, count: 3)
        check("advice comes first, then the heaviest by memory and processor", order.map(\.id) == [4, 3, 2])
        check("equal ones keep their order", AppLoad.heaviest([app(9, memory: 1.001), app(8, memory: 1)], totalMemory: 16 * gb, cores: 10, count: 2).map(\.id) == [8, 9])

        var track = AppTrack(opened: 0, now: 1000)
        track.add(memory: gb, seconds: 0, open: 60, now: 1000)
        check("nothing is known at first", track.cpu(at: 1000) == nil && !track.seen && track.growth(of: gb, at: 1000) == nil && track.idle(at: 1000) == 0)
        track.add(memory: 2 * gb, seconds: 30, open: 360, now: 1300)
        check("growth counts from when it had started", track.growth(of: 3 * gb, at: 1300 + hour) == .init(bytes: gb, seconds: hour))
        check("the load is an average", track.cpu(at: 1300).map { abs($0 - 10) < 0.01 } == true)
        for i in 1...60 { track.add(memory: 2 * gb, seconds: 10, open: 400, now: 1300 + Double(i) * 10) }
        check("over the last five minutes, however often it is read", track.cpu(at: 1900).map { abs($0 - 100) < 1 } == true)
        track.inFront(at: 1500)
        check("it was unused since it was last in front", track.idle(at: 1900) == 400 && track.seen)

        print("\(checks) checks, \(failures) failed")
        if failures > 0 { fatalError() }
    }
}
