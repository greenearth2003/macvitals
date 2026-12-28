import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var feed: Feed
    private var s: Snapshot { feed.now }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                heat.entrance(0).guide(.heat)
                VStack(spacing: 14) {
                    HStack(spacing: 14) { cpuTile.entrance(1); memoryTile.entrance(2) }
                    HStack(spacing: 14) { gpuTile.entrance(3); batteryTile.entrance(4) }
                    power.entrance(5)
                }
                .frame(maxWidth: .infinity)
            }
            .frame(height: 320)
            HStack(spacing: 14) { cpu.entrance(6); temperature.entrance(7) }.frame(height: 238)
            HStack(spacing: 14) { memory.entrance(8); network.entrance(9); disk.entrance(10) }.frame(height: 188)
        }
    }

    // MARK: tiles

    private var cpuTile: some View {
        let clocks = [(s.slowName, s.slowGHz), (s.fastName, s.fastGHz)].compactMap { n, g in g.map { fmt("%@ %.1f", String(n.prefix(1)), $0) } }
        return RingTile(title: "CPU", icon: "cpu", value: s.ready ? s.cpu : nil, detail: clocks.isEmpty ? " " : clocks.joined(separator: " · ") + " GHz")
    }
    private var memoryTile: some View {
        RingTile(title: tr("Memory"), icon: "memorychip", value: s.ready ? s.memFraction : nil,
                 detail: s.memPressure >= 4 ? tr("Pressure critical") : s.memPressure == 2 ? tr("Pressure high") : tr("Pressure normal"),
                 alert: s.memPressure >= 4 ? .hot : s.memPressure == 2 ? .warm : .normal)
    }
    private var gpuTile: some View {
        RingTile(title: "GPU", icon: "square.stack.3d.up", value: s.gpu, detail: s.gpuWatts.map { Format.watts($0) } ?? " ")
    }
    private var batteryTile: some View {
        let low = (s.batteryPercent ?? 100) < 20 && s.source == .battery
        let state = s.source?.short ?? tr("No battery")
        return RingTile(title: tr("Battery"), icon: s.source?.icon ?? "powerplug.fill", value: s.batteryPercent.map { Double($0) / 100 },
                        detail: [state, s.batteryMinutes.map(Format.duration)].compactMap { $0 }.joined(separator: " · "), alert: low ? .hot : .normal)
    }
    private var power: some View {
        Card(title: tr("System power"), trailing: {
            if let source = s.source {
                Label(flow(source), systemImage: source.icon).monospacedDigit().help(source.explanation).padding(.trailing, 8)
            }
            Live(Format.watts(s.systemWatts)).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Color.ink)
        }) {
            LiveChart(label: tr("System power"), traces: [Trace(id: tr("Power"), color: .blue1, values: feed.history.power)], tick: s.tick, floor: 8) { fmt("%.0f W", $0) }
        }
    }

    /// Who delivers the power, with watts where they add something.
    private func flow(_ source: PowerSource) -> String {
        let battery = fmt("%.1f W", abs(s.batteryWatts))
        return switch source {
        case .battery: tr("From battery")
        case .charging: tr("From charger, battery taking %@", battery)
        case .charger: tr("Straight from charger, battery idle")
        case .both: tr("From charger, plus %@ from battery", battery)
        }
    }

    // MARK: heat

    private var heat: some View {
        Card(title: tr("Heat"), trailing: { ThermalBadge(level: s.thermal) }) {
            HeatMap(snapshot: s)
            HStack(spacing: 0) {
                let hot = s.sensor(T_HOT)
                stat(tr("Hottest point"), hot?.now, level: hot?.level ?? .normal)
                stat(tr("Highest since launch"), hot?.max)
                stat(tr("SoC average"), s.sensor(T_SOC)?.now)
            }
        }
        .frame(maxWidth: .infinity)
    }
    private func stat(_ name: String, _ temp: Double?, level: SensorReading.Level = .normal) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 11)).foregroundStyle(Color.ink2)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Degrees(value: temp, size: 16)
                LevelIcon(level: level)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: charts

    private var cpu: some View {
        Card(title: tr("CPU load"), trailing: { Text(tr("Load average %.1f  %.1f  %.1f", s.load[0], s.load[1], s.load[2])).monospacedDigit() }) {
            LiveChart(label: tr("CPU load"), traces: [Trace(id: "CPU", color: .blue1, values: feed.history.cpu)], tick: s.tick, top: 1, format: Format.percent)
            CoreBars(cores: s.cores, names: s.coreNames, slow: s.slowCores).frame(height: 62)
        }
    }
    private var temperature: some View {
        Card(tr("Temperature")) {
            Legend(items: [("CPU", .orange2, Format.temp1(feed.history.cpuTemp.last)), (tr("Battery"), .aqua3, Format.temp1(feed.history.batteryTemp.last))])
            LiveChart(label: tr("Temperature"), traces: [Trace(id: "CPU", color: .orange2, values: feed.history.cpuTemp), Trace(id: tr("Battery"), color: .aqua3, values: feed.history.batteryTemp)],
                      tick: s.tick, top: 120) { Format.temp0($0) }
        }
    }
    private var memory: some View {
        let parts: [(String, Color, Double)] = [(tr("Apps"), .blue1, s.memApp), (tr("Wired"), .orange2, s.memWired), (tr("Compressed"), .aqua3, s.memCompressed)]
        return Card(title: tr("Memory"), trailing: { Text(tr("%@ of %@", Format.bytes(s.memUsed), Format.bytes(s.memTotal))).monospacedDigit() }) {
            BlockLayers(blocks: segments(parts.map { ($0.2 / s.memTotal, $0.1) })).clipShape(.rect(cornerRadius: 5))
            .frame(height: 16)
            VStack(spacing: 5) {
                ForEach(parts, id: \.0) { row($0.0, Format.bytes($0.2), $0.1) }
                row(tr("Swap on disk"), Format.bytes(s.swap), nil)
            }
        }
    }
    /// Segments end to end, two points apart, then the free remainder.
    private func segments(_ parts: [(share: Double, color: Color)]) -> [Block] {
        var x = 0.0
        return parts.map { part in
            defer { x += part.share }
            return Block(frame: CGRect(x: x, y: 0, width: max(0, part.share - 0.006), height: 1), color: part.color)
        } + [Block(frame: CGRect(x: x, y: 0, width: max(0, 1 - x), height: 1), color: .track)]
    }
    private func row(_ name: String, _ value: String, _ color: Color?) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color ?? .clear).frame(width: 8, height: 8)
            Text(name).foregroundStyle(Color.ink2)
            Spacer()
            Live(value).fontWeight(.semibold).foregroundStyle(Color.ink)
        }
        .font(.system(size: 12))
    }
    private var network: some View {
        Card(tr("Network")) {
            Legend(items: [(tr("Down"), .blue1, Format.rate(s.netIn)), (tr("Up"), .orange2, Format.rate(s.netOut))])
            LiveChart(label: tr("Network"), traces: [Trace(id: tr("Down"), color: .blue1, values: feed.history.netIn), Trace(id: tr("Up"), color: .orange2, values: feed.history.netOut)],
                      tick: s.tick, floor: 65536, format: Format.rate)
        }
    }
    private var disk: some View {
        Card(title: tr("Disk"), trailing: { Text(tr("%@ free of %@", Format.bytes(s.diskFree, unit: 1000), Format.bytes(s.diskTotal, unit: 1000))).monospacedDigit() }) {
            Legend(items: [(tr("Read"), .blue1, Format.rate(s.diskRead)), (tr("Write"), .orange2, Format.rate(s.diskWrite))])
            LiveChart(label: tr("Disk"), traces: [Trace(id: tr("Read"), color: .blue1, values: feed.history.diskRead), Trace(id: tr("Write"), color: .orange2, values: feed.history.diskWrite)],
                      tick: s.tick, floor: 65536, format: Format.rate)
        }
    }
}

struct LevelIcon: View {
    let level: SensorReading.Level
    var body: some View {
        if level != .normal {
            Image(systemName: level == .hot ? "flame.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 10)).foregroundStyle(level == .hot ? Color.critical : .warning)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel(level == .hot ? tr("very hot") : tr("hot"))
        }
    }
}

struct ThermalBadge: View {
    let level: Int
    var body: some View {
        let (word, icon, color): (String, String, Color) = switch level {
        case 0: (tr("Not throttling"), "checkmark.circle.fill", .good)
        case 1: (tr("Slightly throttled"), "exclamationmark.triangle.fill", .warning)
        case 2...: (tr("Throttling"), "flame.fill", .critical)
        default: (tr("Unknown"), "questionmark.circle", .ink2)
        }
        Label { Text(word).foregroundStyle(Color.ink2) } icon: { Image(systemName: icon).foregroundStyle(color) }
            .font(.system(size: 12, weight: .medium))
            .animation(.easeInOut(duration: 0.3), value: level)
    }
}

/// Per-core load, slower cluster first.
struct CoreBars: View {
    let cores: [Double], names: [String], slow: Int
    private let gap = 6.0, clusterGap = 16.0

    /// Green for the efficient cores and blue for the fast ones, until a core gets busy.
    private func color(_ i: Int) -> Color {
        switch cores[i] {
        case let load where load > 0.95: .critical
        case let load where load > 0.80: .orange2
        case let load where load > 0.50: .warning
        default: i < slow ? .green4 : .blue1
        }
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width, extra = slow > 0 && slow < cores.count ? clusterGap - gap : 0
            let bar = max(1, (width - gap * Double(max(cores.count - 1, 0)) - extra) / Double(max(cores.count, 1)))
            let x = { (i: Int) in Double(i) * (bar + gap) + (i >= slow ? extra : 0) }
            VStack(spacing: 4) {
                BlockLayers(blocks: cores.indices.map { Block(frame: CGRect(x: x($0) / width, y: 0, width: bar / width, height: 1), color: .track, radius: 4) }
                            + cores.indices.map { Block(frame: CGRect(x: x($0) / width, y: 1 - cores[$0], width: bar / width, height: cores[$0]), color: color($0), radius: 4, minimum: 2) }, vertical: true)
                ZStack(alignment: .topLeading) {
                    ForEach(cores.indices, id: \.self) { i in
                        Text(verbatim: i < names.count ? names[i] : "").font(.system(size: 10)).foregroundStyle(Color.ink2).frame(width: bar).offset(x: x(i))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading).frame(height: 13)
            }
        }
        .accessibilityElement()
        .help(tr("Green: efficient cores. Blue: fast cores. Yellow above 50%, orange above 80%, red above 95%."))
        .accessibilityLabel(tr("Load per core"))
        .accessibilityValue(zip(names, cores).map { "\($0) \(Format.percent($1))" }.joined(separator: ", "))
    }
}

/// The parts that get hot, laid out as in the Mac: chips above, battery below. Each tile takes on color,
/// and its bar fills, as the part nears its own limit.
struct HeatMap: View {
    let snapshot: Snapshot

    var body: some View {
        let chips = [(coreKind(snapshot.slowName), T_ECPU), (coreKind(snapshot.fastName), T_PCPU), ("GPU", T_GPU), ("SSD", T_SSD)]
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(chips, id: \.0) { name, id in chip(name, snapshot.sensor(id)) }
            }
            battery(snapshot.sensor(T_BATT)).frame(height: 88)
        }
        .accessibilityElement()
        .accessibilityLabel(tr("Temperature by component"))
        .accessibilityValue((chips.map { ($0.0, snapshot.sensor($0.1)) } + [(tr("Battery"), snapshot.sensor(T_BATT))]).map { "\($0) \(Format.temp($1?.now))" }.joined(separator: ", "))
    }

    /// `name` is what macOS calls this kind of core.
    private func coreKind(_ name: String) -> String {
        switch name {
        case "Efficiency": tr("CPU efficiency")
        case "Performance": tr("CPU performance")
        case "Super": tr("CPU super")
        default: "CPU " + name.lowercased()
        }
    }

    private func chip(_ name: String, _ r: SensorReading?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Degrees(value: r?.now, size: 30, decimals: 0)
                LevelIcon(level: r?.level ?? .normal)
            }
            Spacer(minLength: 0)
            Meter(value: r?.heat ?? 0, color: r?.level == .hot ? .critical : .orange2)
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background { tint(r) }
        .opacity(r?.now == nil ? 0.55 : 1)
        .help(note(r))
    }

    private func battery(_ r: SensorReading?) -> some View {
        HStack(spacing: 3) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Battery")).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.ink2)
                        Degrees(value: r?.now, size: 30)
                    }
                    Spacer()
                    if let r, r.now != nil {
                        VStack(alignment: .trailing, spacing: 3) {
                            HStack(spacing: 4) {
                                if r.level == .normal { Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Color.good) } else { LevelIcon(level: r.level) }
                                Text(r.level == .hot ? tr("Too hot") : r.level == .warm ? tr("Warm, ages faster") : tr("Normal")).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink)
                            }
                            Live(tr("Highest %@", Format.temp1(r.max))).font(.system(size: 11)).foregroundStyle(Color.ink2)
                        }
                    }
                }
                Spacer(minLength: 0)
                Meter(value: r?.heat ?? 0, color: r?.level == .hot ? .critical : r?.level == .warm ? .orange2 : .aqua3)
            }
            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { tint(r) }
            UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3).fill(Color.ink2.opacity(0.35)).frame(width: 5, height: 26)   // the terminal
        }
        .opacity(r?.now == nil ? 0.55 : 1)
        .help(note(r))
    }

    /// Neutral until a part is past 60% of the way to its limit.
    private func tint(_ r: SensorReading?) -> some View {
        ZStack {
            BlockLayers(blocks: [Block(frame: CGRect(x: 0, y: 0, width: 1, height: 1), color: .track.opacity(0.55), radius: 12),
                                 Block(frame: CGRect(x: 0, y: 0, width: 1, height: 1), color: (r?.level == .hot ? Color.critical : .orange2).opacity(max(0, (r?.heat ?? 0) - 0.6) * 0.7), radius: 12)])
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.hairline)
        }
    }
    private func note(_ r: SensorReading?) -> String {
        guard let r, r.now != nil else { return tr("Asleep, or not readable on this Mac") }
        return (r.stale ? tr("Asleep. Last reading shown. ") : "") + tr("The bar is full at %@, the limit for this part.", Format.temp0(r.crit))
    }
}
