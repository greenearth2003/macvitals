// Tests how the clock speeds of the GPU are grouped. Usage: gpu_pace_test
import Foundation

@main
struct GPUPaceTest {
    static func main() {
        var failed = 0
        func check(_ ok: Bool, _ what: String) {
            print(ok ? "ok   " : "FAIL ", what)
            if !ok { failed += 1 }
        }
        func clocks(_ ghz: [Double], _ shares: [Double] = []) -> [GPUPace.Clock] {
            ghz.enumerated().map { (ghz: $1, share: $0 < shares.count ? shares[$0] : 0) }
        }
        let m5 = clocks([0.3, 0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6], [0.03, 0, 0.07, 0.1, 0, 0, 0, 0.2, 0, 0, 0, 0.5])
        let pace = GPUPace(m5)
        check(pace.slow.map(\.ghz) == [0.3, 0.6, 0.7] && pace.medium.map(\.ghz) == [0.8, 0.9, 1.0, 1.1] && pace.fast.map(\.ghz) == [1.2, 1.3, 1.4, 1.5, 1.6],
              "each group covers a third of the range")
        check(abs(GPUPace.share(pace.slow) - 0.1) < 1e-9 && abs(GPUPace.share(pace.medium) - 0.1) < 1e-9 && abs(GPUPace.share(pace.fast) - 0.7) < 1e-9, "time in a group is the time at all of its speeds")
        for count in 1...16 {
            let all = clocks((0..<count).map { 0.4 + Double($0) * 0.1 }), groups = GPUPace(all)
            check((groups.slow + groups.medium + groups.fast).map(\.ghz) == all.map(\.ghz), "\(count) clock speeds: each is in one group")
        }
        let one = GPUPace(clocks([1.4], [1]))
        check(one.slow.isEmpty && one.medium.isEmpty && one.fast.count == 1, "a single clock speed is the fastest")
        let none = GPUPace([])
        check(none.slow.isEmpty && none.medium.isEmpty && none.fast.isEmpty, "no clock speeds, no groups")
        check(GPUPace.share(clocks([1, 2], [0.7, 0.3000001])) == 1, "never more than all of the time")
        print("\(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
