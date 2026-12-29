// Tests of when an app that runs light gets the performance cores.
@main
struct LightRunTest {
    static func main() {
        var checks = 0, failures = 0
        func check(_ name: String, _ ok: Bool) { checks += 1; if !ok { failures += 1 }; print(ok ? "ok  " : "FAIL", name) }
        func app() -> LightRun { LightRun(name: "App", opened: 0) }
        /// Reads every three seconds from `start` on and returns the seconds it had full speed.
        func run(_ app: inout LightRun, from start: Double, for length: Double, front: Bool = false, awake: Bool = false, demand: (Double) -> Double) -> Double {
            stride(from: start, to: start + length, by: 3).reduce(0) { full, now in
                app.step(inFront: front, keepsAwake: awake, demand: demand(now), now: now)
                return full + (app.speed == .light ? 0 : 3)
            }
        }

        var a = app()
        check("it is light from the click on", a.speed == .light)
        a.step(inFront: false, keepsAwake: false, demand: nil, now: 0)
        check("and stays so before anything is measured", a.speed == .light)
        check("little work never needs more", run(&a, from: 3, for: 3600) { _ in 0.4 } == 0)

        a.step(inFront: true, keepsAwake: false, demand: nil, now: 5000)
        check("full speed the moment it comes to the front", a.speed == .inUse)
        a.step(inFront: false, keepsAwake: false, demand: 0, now: 5010)
        check("and for a while after", a.speed == .inUse)
        a.step(inFront: false, keepsAwake: false, demand: 0, now: 5021)
        check("then it is light again", a.speed == .light)
        check("it has no limit while it is in use", run(&a, from: 6000, for: 3600, front: true) { _ in 4 } == 3600)

        a = app()
        check("nor while it plays or is in a call", run(&a, from: 0, for: 3600, awake: true) { _ in 1 } == 3600 && a.speed == .awake)
        a.step(inFront: false, keepsAwake: false, demand: 0, now: 3610)
        check("the pause between two songs changes nothing", a.speed == .awake)
        a.step(inFront: false, keepsAwake: false, demand: 0, now: 3630)
        check("the end of a call does", a.speed == .light)

        a = app()
        a.step(inFront: false, keepsAwake: false, demand: 3, now: 0)
        check("one busy moment is no heavy work", a.speed == .light)
        a.step(inFront: false, keepsAwake: false, demand: 3, now: 3)
        check("a second one is", a.speed == .working)
        a.step(inFront: false, keepsAwake: false, demand: 0.1, now: 6)
        check("a gap in the work is not its end", a.speed == .working)
        a.step(inFront: false, keepsAwake: false, demand: 0.1, now: 9)
        check("a longer one is", a.speed == .light)
        a.step(inFront: false, keepsAwake: false, demand: 1, now: 12)
        a.step(inFront: false, keepsAwake: false, demand: 1, now: 15)
        check("work that ended leaves the next one its full turn at once", a.speed == .working)

        a = app()
        let hour = run(&a, from: 0, for: 3600) { _ in 1 }
        check("work without end gets a minute in five", hour > 600 && hour < 800)
        a = app()
        check("the first minute comes at once", run(&a, from: 0, for: 66) { _ in 1 } >= 57)
        check("then there is a pause", run(&a, from: 66, for: 230) { _ in 1 } == 0)
        a.step(inFront: true, keepsAwake: false, demand: 1, now: 300)
        check("but not for the user", a.speed == .inUse)

        a = app()
        a.step(inFront: false, keepsAwake: false, demand: 1, now: 0)
        a.step(inFront: false, keepsAwake: false, demand: nil, now: 1)
        check("a reading that is too short says nothing", a.speed == .light)
        a.step(inFront: false, keepsAwake: false, demand: 1, now: 3)
        a.step(inFront: false, keepsAwake: false, demand: nil, now: 4)
        check("and ends nothing", a.speed == .working)

        print("\(checks) checks, \(failures) failed")
        if failures > 0 { fatalError() }
    }
}
