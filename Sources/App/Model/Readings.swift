import Foundation

struct SensorReading: Identifiable, Equatable {
    let id: Int
    let name: String
    let now: Double?
    let max: Double?
    let warn: Double
    let crit: Double
    let stale: Bool

    typealias Level = Condition.Level
    var level: Level {
        guard let now, !stale else { return .normal }
        return now >= crit ? .hot : now >= warn ? .warm : .normal
    }
    /// 0 at room temperature, 1 at the critical point.
    var heat: Double {
        guard let now else { return 0 }
        return Swift.min(1, Swift.max(0, (now - 25) / (crit - 25)))
    }
}

struct ProcessRow: Identifiable, Equatable {
    let id: Int32
    let name: String
    let cpu: Double         // percent of one core
    let gpu: Double?        // percent of the whole GPU
    let memory: Double
}

/// What the Mac is running on right now.
enum PowerSource: Int32 {
    case battery, charging, charger, both
    var icon: String {
        switch self {
        case .battery: "battery.75percent"
        case .charging: "battery.100percent.bolt"
        case .charger: "powerplug.fill"
        case .both: "bolt.trianglebadge.exclamationmark"
        }
    }
    var short: String {
        switch self {
        case .battery: tr("On battery")
        case .charging: tr("Charging")
        case .charger: tr("Charger only")
        case .both: tr("Charger + battery")
        }
    }
    var name: String {
        switch self {
        case .battery: tr("Battery")
        case .charging: tr("Charger, charging")
        case .charger: tr("Charger, battery idle")
        case .both: tr("Charger + battery")
        }
    }
    var explanation: String {
        switch self {
        case .battery: tr("The battery alone powers the Mac.")
        case .charging: tr("The charger powers the Mac and fills the battery.")
        case .charger: tr("The charger powers the Mac directly. The battery is idle, which spares it.")
        case .both: tr("The Mac needs more than the charger gives, so the battery helps out.")
        }
    }
}

struct PortReading: Identifiable, Equatable {
    struct Power: Equatable { var watts = 0.0, volts = 0.0, amps = 0.0 }
    let id: UInt64
    let name: String, place: String, link: String
    let magsafe: Bool, connected: Bool, wet: Bool, waiting: Bool, charging: Bool
    let toDevice: Power?, fromCharger: Power?
    let chargerWatts: Double?, chargerVolts: Double?
    let read: Double?, write: Double?     // bytes per second into and out of the Mac
    var devices: [DeviceReading] = []

    var used: Bool { connected || wet || waiting }
    /// Where on the Mac it is, or "" if macOS does not say.
    var spot: String {
        switch place {
        case "left": tr("left")
        case "left, near screen": tr("left, near screen")
        case "left, far from screen": tr("left, far from screen")
        case "right": tr("right")
        case "right, near screen": tr("right, near screen")
        case "right, far from screen": tr("right, far from screen")
        default:     // a Mac without a lid: words of macOS, such as "back-left"
            place.split(separator: "-").compactMap { ["left": tr("left"), "right": tr("right"), "front": tr("front"), "rear": tr("rear"), "back": tr("rear")][$0] }.joined(separator: ", ")
        }
    }
}

struct DeviceReading: Identifiable, Equatable {
    let id: UInt64
    let kind: DeviceKind
    let name: String, maker: String
    let depth: Int
    let link: Double?                     // bits per second
    let read: Double?, write: Double?     // bytes per second
    let screen: String?                   // "1920 × 1080, 75 Hz"
    /// Only an iPhone, iPad or iPod says how full its battery is, and only once it trusts this Mac.
    var mobile = false, locked = false
    var battery: Int?, charging = false, minutesToFull: Int?
    var airpods = false                   // the charging case of AirPods that are paired with this Mac

    var kindName: String {
        if airpods { return tr("Charging case") }
        return switch kind {
        case DEVICE_CHARGER: tr("Charger")
        case DEVICE_DISPLAY: tr("Display")
        case DEVICE_HUB: tr("Hub")
        case DEVICE_STORAGE: tr("External drive")
        case DEVICE_CAMERA: tr("Camera")
        case DEVICE_PHONE: tr("Phone or camera")
        case DEVICE_PRINTER: tr("Printer")
        case DEVICE_NETWORK: tr("Network adapter")
        case DEVICE_AUDIO: tr("Audio device")
        case DEVICE_KEYBOARD: tr("Keyboard")
        case DEVICE_MOUSE: tr("Mouse")
        case DEVICE_INPUT: tr("Input device")
        case DEVICE_ADAPTER: tr("Video adapter")
        case DEVICE_THUNDERBOLT: tr("Thunderbolt or USB4 device")
        default: tr("Unknown device")
        }
    }
    var icon: String {
        if airpods { return "airpodspro.chargingcase.wireless.fill" }
        return switch kind {
        case DEVICE_CHARGER: "powerplug.fill"
        case DEVICE_DISPLAY: "display"
        case DEVICE_HUB: "point.3.connected.trianglepath.dotted"
        case DEVICE_STORAGE: "externaldrive.fill"
        case DEVICE_CAMERA: "web.camera.fill"
        case DEVICE_PHONE: name.hasPrefix("iPad") ? "ipad" : "iphone"
        case DEVICE_PRINTER: "printer.fill"
        case DEVICE_NETWORK: "network"
        case DEVICE_AUDIO: "headphones"
        case DEVICE_KEYBOARD: "keyboard.fill"
        case DEVICE_MOUSE: "computermouse.fill"
        case DEVICE_INPUT: "hand.tap.fill"
        case DEVICE_THUNDERBOLT: "bolt.horizontal.fill"
        default: "cable.connector"
        }
    }
}

/// AirPods that are in use on this Mac, or whose case is on a cable to it.
struct AirPodsReading: Identifiable, Equatable {
    struct Part: Identifiable, Equatable {
        enum Kind { case left, right, box, whole }
        let id: Kind, level: Int, charging: Bool
    }
    let id: String, model: String
    let bluetooth: Bool, cable: Bool
    let parts: [Part]                     // only those that say how full they are
    let minutesToFull: Int?
    let age: Int?                         // minutes since they last said so

    var icon: String {
        if model.hasPrefix("AirPods Max") { return "airpodsmax" }
        if model.hasPrefix("AirPods Pro") { return "airpodspro" }
        if model.hasPrefix("AirPods") { return model == "AirPods" || model == "AirPods 2" ? "airpods" : "airpods.gen3" }
        return "headphones"
    }
}

/// What fills the drive inside the Mac, and how worn it is.
struct StorageReading: Equatable {
    let files: Double, system: Double, swap: Double     // bytes
    let clearable: Double                               // bytes that macOS frees by itself when room is needed
    let life: Double?, spare: Double?                   // 0 to 1
    let written: Double?, read: Double?                 // bytes since it was new
}

struct Snapshot {
    var tick = 0
    var cores: [Double] = []
    var slowCores = 0
    var coreNames: [String] = []
    var slowName = "Efficiency", fastName = "Performance"
    var cpu = 0.0
    var load = [0.0, 0.0, 0.0]
    var slowGHz: Double?, fastGHz: Double?
    var slowTopGHz: Double?, fastTopGHz: Double?
    var gpu: Double?, gpuWatts: Double?, systemWatts: Double?
    var gpuCores: Int?, gpuGHz: Double?, gpuMemory: Double?
    /// The clock speeds of the GPU, slowest first, and the share of time it ran at each. Empty if they are not known.
    var gpuClocks: [(ghz: Double, share: Double)] = [], gpuOff = 1.0
    var memTotal = 1.0, memApp = 0.0, memWired = 0.0, memCompressed = 0.0, swap = 0.0
    var memPressure = 1
    var netIn = 0.0, netOut = 0.0, diskRead = 0.0, diskWrite = 0.0
    var diskFree = 0.0, diskTotal = 1.0
    var storage: StorageReading?   // nil until it is measured
    var batteryPercent: Int?, batteryMinutes: Int?
    var charging = false
    var source: PowerSource?       // nil on a Mac without a battery
    var batteryWatts = 0.0, adapterWatts: Double?
    var thermal = -1
    var sensors: [SensorReading] = []
    var processes: [ProcessRow] = []
    var ports: [PortReading]?      // nil until they are measured
    var airpods: [AirPodsReading] = []
    var boot = Date()

    var memUsed: Double { memApp + memWired + memCompressed }
    var memFraction: Double { memUsed / memTotal }
    func sensor(_ index: Int) -> SensorReading? { sensors.first { $0.id == index } }
    var ready: Bool { tick > 0 }

    /// Average load of the slower and of the faster cores.
    var slowLoad: Double { Self.mean(cores.prefix(slowCores)) }
    var fastLoad: Double { Self.mean(cores.dropFirst(slowCores)) }
    private static func mean(_ part: ArraySlice<Double>) -> Double { part.isEmpty ? 0 : part.reduce(0, +) / Double(part.count) }

    /// What macOS calls the slower and the faster cores.
    var slowKind: String { Self.kind(slowName) }
    var fastKind: String {
        // Some languages have one name for "performance" and "super", and some chips have both kinds.
        let name = Self.kind(fastName)
        return name == slowKind ? tr("Fastest %@", name) : name
    }
    var diskFraction: Double { 1 - diskFree / diskTotal }
    /// macOS itself needs room to work, for swap and for updates.
    var diskLevel: SensorReading.Level { diskFree < diskTotal * 0.05 ? .hot : diskFree < diskTotal * 0.1 ? .warm : .normal }
    var batteryLow: Bool { source == .battery && (batteryPercent ?? 100) < 20 }
    var condition: Condition {
        let sensors: [Condition.Part: Int] = [.cpu: T_PCPU, .gpu: T_GPU, .ssd: T_SSD, .battery: T_BATT]
        return .judge(ready: ready, parts: sensors.compactMapValues { sensor($0)?.level }, slowdown: thermal,
                      memory: memPressure >= 4 ? .hot : memPressure >= 2 ? .warm : .normal, storage: diskLevel, batteryLow: batteryLow)
    }
    private static func kind(_ name: String) -> String {
        switch name {
        case "Efficiency": tr("CPU efficiency")
        case "Performance": tr("CPU performance")
        case "Super": tr("CPU super")
        default: "CPU " + name.lowercased()
        }
    }
}

struct History {
    static let capacity = 90
    var cpu: [Double] = [], slowCores: [Double] = [], fastCores: [Double] = [], gpu: [Double] = [], cpuTemp: [Double] = [], batteryTemp: [Double] = [], power: [Double] = []
    var memory: [Double] = [], netIn: [Double] = [], netOut: [Double] = [], diskRead: [Double] = [], diskWrite: [Double] = []
    private var times: [Double] = []      // seconds

    struct PortTraces { var input: [Double] = [], output: [Double] = [], read: [Double] = [], write: [Double] = [] }
    var ports: [UInt64: PortTraces] = [:]

    /// `sampled` says what was measured; the rest gets a gap (NaN) instead of an invented value.
    mutating func append(_ s: Snapshot, sampled: Int) {
        times.append(Date().timeIntervalSinceReferenceDate)
        if times.count > Self.capacity + 1 { times.removeFirst() }
        func push(_ list: inout [Double], _ value: Double?, _ need: Int) {
            list.append(sampled & need == 0 ? .nan : value ?? list.last { $0.isFinite } ?? 0)
            // One more than is visible, so the oldest point leaves the chart instead of vanishing.
            if list.count > Self.capacity + 1 { list.removeFirst() }
        }
        push(&cpu, s.cpu, S_CPU)
        push(&slowCores, s.slowLoad, S_CPU)
        push(&fastCores, s.fastLoad, S_CPU)
        push(&gpu, s.gpu, S_GPU)
        push(&cpuTemp, s.sensor(T_PCPU)?.now ?? s.sensor(T_SOC)?.now, S_TEMP_CPU | S_TEMPS)
        push(&batteryTemp, s.sensor(T_BATT)?.now, S_TEMPS | S_TEMP_BATT)
        push(&power, s.systemWatts, S_POWER)
        push(&memory, s.memFraction, S_MEM)
        push(&netIn, s.netIn, S_NET)
        push(&netOut, s.netOut, S_NET)
        push(&diskRead, s.diskRead, S_DISK)
        push(&diskWrite, s.diskWrite, S_DISK)
        for id in Set(ports.keys).union((s.ports ?? []).map(\.id)) {
            let port = s.ports?.first { $0.id == id }
            push(&ports[id, default: PortTraces()].input, port?.fromCharger?.watts ?? 0, S_PORTS)
            push(&ports[id, default: PortTraces()].output, port?.toDevice?.watts ?? 0, S_PORTS)
            push(&ports[id, default: PortTraces()].read, port?.read ?? 0, S_PORTS)
            push(&ports[id, default: PortTraces()].write, port?.write ?? 0, S_PORTS)
        }
    }
}

extension History {
    /// Seconds from the left edge of a chart to now. It is not always the same: the menu bar alone is measured less often than a window.
    var span: Double {
        guard times.count > 1, let last = times.last else { return 0 }
        let shown = times.suffix(Self.capacity), known = last - shown.first!
        // The part that is still empty will fill at the pace of the last samples.
        let pace = (last - times[max(0, times.count - 6)]) / Double(min(5, times.count - 1))
        return known + Double(Self.capacity - shown.count) * pace
    }
}

/// Swift face of the C wear model. The model functions are pure, so they are safe on any thread.
struct Battery {
    enum Scenario: Int32, CaseIterable { case best, likely, worst }
    var wear: BatteryWear
    var since: Date

    var health: Double { value(.likely) }
    var macOSHealth: Double? { wear.health_macos > 0 ? wear.health_macos : nil }
    var averageTemp: Double? { wear.temp_avg > 0 ? wear.temp_avg : nil }
    var trend: Double? { wear.trend == -1 ? nil : wear.trend }

    func value(_ s: Scenario) -> Double { withUnsafePointer(to: wear) { wear_health($0, s.rawValue) } }
    func fromCycles(_ s: Scenario) -> Double { withUnsafePointer(to: wear) { wear_from_cycles($0, s.rawValue) } }
    func project(_ s: Scenario, years: Double, temp: Double?) -> Double {
        withUnsafePointer(to: wear) { wear_project($0, s.rawValue, years, temp ?? -1) }
    }
    func years(_ s: Scenario, to health: Double, temp: Double?) -> Double {
        withUnsafePointer(to: wear) { wear_years_to($0, s.rawValue, health, temp ?? -1) }
    }
}
