import SwiftUI

/// Menu bar text, apart from the model so the menu bar redraws only when the text changes.
@MainActor
final class MenuTitle: ObservableObject {
    @Published private(set) var text = ""
    @Published private(set) var hot = false
    func set(_ new: String) { if new != text { text = new } }
    func set(hot new: Bool) { if new != hot { hot = new } }
}

/// What one window shows. Each window has its own, so one that is hidden is not rebuilt because another is open.
@MainActor
final class Feed: ObservableObject {
    @Published private(set) var now = Snapshot()
    private(set) var history = History()      // changes together with `now`
    fileprivate func show(_ snapshot: Snapshot, _ past: History) {
        history = past
        now = snapshot
    }
}

@MainActor
final class Model: ObservableObject {
    @Published private(set) var battery: Battery?
    @Published private(set) var supported = true
    @Published var section = Section.overview { didSet { updateDemand() } }

    enum Viewer { case main, menu, floating, pill }     // pill: the floating window at its compact size
    private let mainFeed = Feed(), menuFeed = Feed(), floatingFeed = Feed()
    func feed(_ viewer: Viewer) -> Feed {
        switch viewer {
        case .main: mainFeed
        case .menu: menuFeed
        case .floating, .pill: floatingFeed
        }
    }
    /// False once the main window is closed, so its contents can be let go.
    @Published var mainOpen = true
    private var viewers: Set<Viewer> = []
    private var latest = Snapshot(), latestHistory = History()

    let chip: String
    let menuTitle = MenuTitle(), alerts = HeatAlerts()
    private var titleChanged = Date.distantPast
    private let sampler = Sampler()
    private var icons: [Int32: NSImage?] = [:]
    /// Replaces process names in screenshots, so they never show what is running on this Mac.
    static let demo = CommandLine.arguments.contains("--snapshot")

    enum Section: String, CaseIterable, Identifiable {
        case overview = "Overview", battery = "Battery", ports = "Ports", processes = "Processes"
        var id: Self { self }
        var title: String {
            switch self {
            case .overview: tr("Overview")
            case .battery: tr("Battery")
            case .ports: tr("Ports")
            case .processes: tr("Processes")
            }
        }
        var icon: String {
            switch self {
            case .overview: "gauge.with.dots.needle.50percent"
            case .battery: "battery.75percent"
            case .ports: "cable.connector"
            case .processes: "list.bullet.rectangle"
            }
        }
    }

    init() {
        var brand = [CChar](repeating: 0, count: 64), size = 64
        sysctlbyname("machdep.cpu.brand_string", &brand, &size, nil, 0)
        chip = String(cString: brand)
        updateDemand()
        sampler.start(supported: { [weak self] in self?.supported = $0 }) { [weak self] snapshot, sampled, battery in
            self?.receive(snapshot, sampled, battery)
        }
    }

    private static var interval: Double {
        let saved = UserDefaults.standard.double(forKey: "interval")
        return demo ? 2 : saved >= 1 ? saved : 2
    }

    private func receive(_ snapshot: Snapshot, _ sampled: Int, _ battery: Battery?) {
        if let battery { self.battery = battery }
        guard snapshot.tick > latest.tick else { return }
        let before = latest.ports
        latest = snapshot
        latest.ports = snapshot.ports ?? before      // the page opens with the last known ports instead of nothing
        if Self.demo {
            let names = ["Xcode", "Safari", "WindowServer", "Music", "kernel_task", "Mail", "Photos", "Finder", "Spotlight", "Terminal", "Notes", "Maps"]
            latest.processes = snapshot.processes.prefix(names.count).enumerated().map {
                ProcessRow(id: Int32(400 + $0.offset * 37), name: names[$0.offset], cpu: $0.element.cpu, memory: $0.element.memory)
            }
        }
        if Self.demo {      // nor what is plugged in
            for i in (latest.ports ?? []).indices {
                latest.ports![i].devices = latest.ports![i].devices.map { DeviceReading(id: $0.id, kind: $0.kind, name: "", maker: "", depth: $0.depth, link: $0.link, read: $0.read, write: $0.write, screen: $0.screen) }
            }
        }
        latestHistory.append(latest, sampled: sampled)
        // Redrawing the menu bar costs more than measuring, so it keeps to a slow pulse.
        if Date().timeIntervalSince(titleChanged) >= 4.5 { updateMenuTitle() }
        if !Self.demo {
            alerts.check(latest, busiest: sampler.busiest)
            menuTitle.set(hot: alerts.hot)
        }
        for viewer in viewers { feed(viewer).show(latest, latestHistory) }
    }

    var hasBattery: Bool { !latest.ready || latest.batteryPercent != nil }

    func updateMenuTitle() {
        guard latest.ready else { return }
        titleChanged = Date()
        let temp = Format.temp(latest.sensor(T_PCPU)?.now ?? latest.sensor(T_SOC)?.now), cpu = Format.percent(latest.cpu)
        switch UserDefaults.standard.string(forKey: "menuBar") {
        case "temp": menuTitle.set(temp)
        case "cpu": menuTitle.set(cpu)
        case "icon": menuTitle.set("")
        default: menuTitle.set("\(temp) \(cpu)")
        }
    }

    func setViewers(_ new: Set<Viewer>) {
        guard new != viewers else { return }
        let appeared = new.subtracting(viewers)
        viewers = new
        updateDemand()
        if latest.ready { for viewer in appeared { feed(viewer).show(latest, latestHistory) } }
    }

    /// Asks the sampler for what is on screen and nothing else.
    func updateDemand() {
        var demand = Sampler.Demand(what: 0, seconds: Self.interval)
        for viewer in viewers {
            let shown: Int = switch viewer {
            case .main where Self.demo: S_ALL     // no gaps in the charts of the screenshots
            case .main: S_ALL & ~(section == .processes ? 0 : S_PROCS) & ~(section == .ports ? 0 : S_PORTS)
            case .menu: S_CPU | S_MEM | S_GPU | S_TEMP_CPU | S_THERMAL | S_BATTERY | S_PROCS
            case .floating: S_CPU | S_MEM | S_GPU | S_TEMP_CPU | S_THERMAL | S_BATTERY | S_NET | S_POWER
            case .pill: S_CPU | S_MEM | S_TEMP_CPU | S_THERMAL
            }
            demand.what |= shown
        }
        // The menu bar alone does not need a fast pulse.
        if viewers.isEmpty { demand.seconds = max(demand.seconds, 5) }
        switch UserDefaults.standard.string(forKey: "menuBar") {
        case "temp": demand.what |= S_TEMP_CPU
        case "cpu": demand.what |= S_CPU
        case "icon": if viewers.isEmpty { demand.seconds = HeatAlerts.enabled ? 10 : 60 }     // only alerts and the battery log are left
        default: demand.what |= S_CPU | S_TEMP_CPU
        }
        if HeatAlerts.enabled { demand.what |= S_TEMP_CPU | S_TEMP_BATT }
        sampler.setDemand(demand)
    }

    func setSince(_ date: Date) {
        sampler.setSince(date) { [weak self] in self?.battery = $0 }
    }

    func icon(for pid: Int32) -> NSImage? {
        if Self.demo { return nil }
        if let known = icons[pid] { return known }
        if icons.count > 500 { icons.removeAll() }
        let icon = NSRunningApplication(processIdentifier: pid)?.icon
        icons[pid] = .some(icon)
        return icon
    }
}
