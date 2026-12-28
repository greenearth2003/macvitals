// Tests which drawing a Mac gets, and where its sockets are. Usage: mac_shape_test
import Foundation

@main
struct MacShapeTest {
    static func main() {
        var failed = 0
        func check(_ ok: Bool, _ what: String) {
            print(ok ? "ok   " : "FAIL ", what)
            if !ok { failed += 1 }
        }
        let left = [("USB-C 1", false), ("USB-C 2", false)], air = [("MagSafe", false)] + left, pro = air + [("USB-C 3", true), ("HDMI", true)]
        func shape(_ name: String, _ ports: [(String, Bool)]) -> MacShape {
            MacShape(name: name, hasMagSafe: ports.contains { $0.0 == "MagSafe" }, hasHDMI: ports.contains { $0.0 == "HDMI" })
        }
        let macs: [(String, [(String, Bool)], MacShape)] = [
            ("MacBook Air (M1, 2020)", left, .airM1), ("MacBook Pro (13-inch, M1, 2020)", left, .pro13), ("MacBook Pro (13-inch, M2, 2022)", left, .pro13),
            ("MacBook Air (M2, 2022)", air, .air), ("MacBook Air (15-inch, M3, 2024)", air, .air), ("MacBook Air (13-inch, M4, 2025)", air, .air),
            ("MacBook Pro (14-inch, 2021)", pro, .pro), ("MacBook Pro (16-inch, 2023)", pro, .pro), ("MacBook Pro (14-inch, M5)", pro, .pro),
            ("MacBook Pro (14-inch, M3, Nov 2023)", air, .pro), ("MacBook Neo", left, .neo), ("MacBook Neo (13-inch, A18 Pro, 2026)", left, .neo),
            ("Mac mini (2024)", [("USB-C 1", false)], .other), ("Mac Studio (2025)", [("HDMI", false)], .other), ("", air, .other),
            ("MacBook", left, .pro13), ("MacBook Ultra (18-inch)", pro, .pro), ("MacBook Next", air, .air),
        ]
        for (name, ports, want) in macs { check(shape(name, ports) == want, "\"\(name)\" is drawn as \(want)") }

        let named = { (ports: [(String, Bool)]) in ports.map { (name: $0.0, onRight: $0.1) } }
        check(MacShape.air.slots(named(air)) == ([.port(0), .port(1), .port(2)], [.drawn(.headphones)]), "MacBook Air: MagSafe and USB-C left, headphones right")
        check(MacShape.neo.slots(named(left)) == ([.port(0), .port(1), .drawn(.headphones)], []), "MacBook Neo: everything on the left")
        check(MacShape.pro.slots(named(pro)) == ([.port(0), .port(1), .port(2), .drawn(.headphones)], [.port(4), .port(3), .drawn(.card)]),
              "MacBook Pro: headphones left; HDMI, USB-C and the card slot right")
        check(MacShape.pro.slots(named(air)).right == [.drawn(.hdmi), .drawn(.card)], "MacBook Pro whose HDMI port macOS does not mention")
        check(MacShape.other.slots(named([("USB-C 1", false), ("USB-A 1", true)])) == ([.port(0), .port(1)], []), "other Macs: every port in a row")
        print("\(failed) failed")
        exit(failed == 0 ? 0 : 1)
    }
}
