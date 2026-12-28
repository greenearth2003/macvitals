import Foundation

struct SensorReading: Identifiable, Equatable {
    let id: Int
    let name: String
    let now: Double?
    let max: Double?
    let warn: Double
    let crit: Double
    let stale: Bool

    enum Level { case normal, warm, hot }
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
    let cpu: Double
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
    var explanation: String {
        switch self {
        case .battery: tr("The battery alone powers the Mac.")
        case .charging: tr("The charger powers the Mac and fills the battery.")
        case .charger: tr("The charger powers the Mac directly. The battery is idle, which spares it.")
        case .both: tr("The Mac needs more than the charger gives, so the battery helps out.")
        }
    }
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
    var gpu: Double?, gpuWatts: Double?, systemWatts: Double?
    var memTotal = 1.0, memApp = 0.0, memWired = 0.0, memCompressed = 0.0, swap = 0.0
    var memPressure = 1
    var netIn = 0.0, netOut = 0.0, diskRead = 0.0, diskWrite = 0.0
    var diskFree = 0.0, diskTotal = 1.0
    var batteryPercent: Int?, batteryMinutes: Int?
    var charging = false
    var source: PowerSource?       // nil on a Mac without a battery
    var batteryWatts = 0.0, adapterWatts: Double?
    var thermal = -1
    var sensors: [SensorReading] = []
    var processes: [ProcessRow] = []
    var boot = Date()

    var memUsed: Double { memApp + memWired + memCompressed }
    var memFraction: Double { memUsed / memTotal }
    func sensor(_ index: Int) -> SensorReading? { sensors.first { $0.id == index } }
    var ready: Bool { tick > 0 }
}

struct History {
    static let capacity = 90
    var cpu: [Double] = [], gpu: [Double] = [], cpuTemp: [Double] = [], batteryTemp: [Double] = [], power: [Double] = []
    var netIn: [Double] = [], netOut: [Double] = [], diskRead: [Double] = [], diskWrite: [Double] = []

    /// `sampled` says what was measured; the rest gets a gap (NaN) instead of an invented value.
    mutating func append(_ s: Snapshot, sampled: Int) {
        func push(_ list: inout [Double], _ value: Double?, _ need: Int) {
            list.append(sampled & need == 0 ? .nan : value ?? list.last { $0.isFinite } ?? 0)
            // One more than is visible, so the oldest point leaves the chart instead of vanishing.
            if list.count > Self.capacity + 1 { list.removeFirst() }
        }
        push(&cpu, s.cpu, S_CPU)
        push(&gpu, s.gpu, S_GPU)
        push(&cpuTemp, s.sensor(T_PCPU)?.now ?? s.sensor(T_SOC)?.now, S_TEMP_CPU | S_TEMPS)
        push(&batteryTemp, s.sensor(T_BATT)?.now, S_TEMPS | S_TEMP_BATT)
        push(&power, s.systemWatts, S_POWER)
        push(&netIn, s.netIn, S_NET)
        push(&netOut, s.netOut, S_NET)
        push(&diskRead, s.diskRead, S_DISK)
        push(&diskWrite, s.diskWrite, S_DISK)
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
