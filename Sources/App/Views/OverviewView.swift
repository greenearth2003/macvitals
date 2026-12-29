import SwiftUI

/// One sentence on how the Mac is doing, a card for each thing measured, and the details of the chosen card.
struct OverviewView: View {
    enum Metric: String, CaseIterable {
        case heat, cpu, gpu, memory, battery, power, network, disk
        static let key = "overviewMetric"
    }
    @EnvironmentObject private var feed: Feed
    @EnvironmentObject private var pages: Pages
    @AppStorage(Metric.key) private var chosen = Metric.heat
    private var s: Snapshot { feed.now }
    private var h: History { feed.history }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            summary.frame(height: 52)
            VStack(spacing: 12) {
                HStack(spacing: 12) { ForEach(Metric.allCases.prefix(4), id: \.self, content: card) }.frame(height: 124)
                HStack(spacing: 12) { ForEach(Metric.allCases.suffix(4), id: \.self, content: card) }.frame(height: 124)
            }
            details.frame(height: 400).guide(.heat)
        }
    }

    // MARK: the sentence

    private var summary: some View {
        let condition = s.condition
        return HStack(spacing: 12) {
            Image(systemName: condition.icon).font(.system(size: 30)).foregroundStyle(condition.color).frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(condition.sentence).font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.ink)
                Text(facts).font(.system(size: 13)).monospacedDigit().foregroundStyle(Color.ink2)
            }
            .lineLimit(1).minimumScaleFactor(0.8).accessibilityElement(children: .combine)
            if condition.comesFromApps {
                Spacer(minLength: 12)
                Button { pages.open(.processes) } label: {
                    HStack(spacing: 3) { Text(tr("See which apps weigh the most")); Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)) }.font(.system(size: 13)).hoverWords()
                }
                .buttonStyle(.plain).foregroundStyle(Color.blue1).padding(.trailing, 16)
            }
        }
        .padding(.leading, 4)
        .animation(.easeInOut(duration: 0.3), value: condition)
    }
    private var facts: String {
        [s.sensor(T_HOT)?.now.map { tr("Hottest point %@", Format.temp0($0)) },
         s.sensor(T_BATT)?.now.map { tr("battery %@", Format.temp0($0)) },
         s.source.map { $0.short.prefix(1).lowercased() + $0.short.dropFirst() }].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: cards

    private struct Face {
        var icon: String, title: String, value: String, note: String
        var trace: [Double]?, top: Double?      // the small chart; without one, a bar shows `share`
        var share = 0.0, level = SensorReading.Level.normal
    }
    private func face(_ metric: Metric) -> Face {
        switch metric {
        case .heat:
            return Face(icon: "thermometer.medium", title: tr("Temperature"), value: s.sensor(T_HOT)?.now.map(Format.temp0) ?? "–", note: tr("Hottest point"),
                        trace: h.cpuTemp, top: 120, level: s.sensor(T_HOT)?.level ?? .normal)
        case .cpu:
            return Face(icon: "cpu", title: "CPU", value: s.ready ? Format.percent(s.cpu) : "–", note: tr("%d cores", s.cores.count), trace: h.cpu, top: 1)
        case .gpu:
            return Face(icon: "square.stack.3d.up", title: "GPU", value: s.gpu.map(Format.percent) ?? "–", note: Format.watts(s.gpuWatts), trace: h.gpu, top: 1)
        case .memory:
            return Face(icon: "memorychip", title: tr("Memory"), value: s.ready ? Format.percent(s.memFraction) : "–",
                        note: s.memPressure >= 4 ? tr("Pressure critical") : s.memPressure == 2 ? tr("Pressure high") : tr("%@ of %@", Format.bytes(s.memUsed), Format.bytes(s.memTotal)),
                        share: s.memFraction, level: s.memPressure >= 4 ? .hot : s.memPressure == 2 ? .warm : .normal)
        case .battery:
            return Face(icon: s.source?.icon ?? "powerplug.fill", title: tr("Battery"), value: s.batteryPercent.map { "\($0)%" } ?? "–",
                        note: [s.source?.short ?? tr("No battery"), s.batteryMinutes.map(Format.duration)].compactMap { $0 }.joined(separator: " · "),
                        share: Double(s.batteryPercent ?? 0) / 100, level: s.batteryLow ? .hot : .normal)
        case .power:
            return Face(icon: "bolt", title: tr("System power"), value: Format.watts(s.systemWatts),
                        note: s.source == .charging ? tr("Battery taking %@", Format.watts(abs(s.batteryWatts))) : s.source?.short ?? " ", trace: h.power)
        case .network:
            return Face(icon: "network", title: tr("Network"), value: Format.rate(s.netIn), note: tr("Up") + " " + Format.rate(s.netOut), trace: h.netIn)
        case .disk:
            return Face(icon: "internaldrive", title: tr("Storage"), value: Format.rate(s.diskRead + s.diskWrite), note: tr("%@ free", Format.bytes(s.diskFree, unit: 1000)),
                        trace: zip(h.diskRead, h.diskWrite).map(+), level: s.diskLevel)
        }
    }

    private func card(_ metric: Metric) -> some View {
        let face = face(metric), on = metric == chosen
        return Button { chosen = metric } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: face.icon).font(.system(size: 12, weight: .medium)).frame(width: 16)
                    Text(face.title).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    LevelIcon(level: face.level)
                }
                .foregroundStyle(on ? Color.blue1 : .ink2)
                Ticker(face.value, size: 24).padding(.top, 6)
                Text(face.note).font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.85).padding(.top, 1)
                Spacer(minLength: 4)
                Group {
                    if let trace = face.trace {
                        LineLayers(traces: [Trace(id: face.title, color: .blue1, values: trace)], scale: face.top ?? max(trace.filter(\.isFinite).max() ?? 0, 1) * 1.1, tick: s.tick)
                    } else {
                        Meter(value: face.share, color: face.level.color).frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .frame(height: 28).accessibilityHidden(true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.card, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? Color.blue1 : .hairline, lineWidth: on ? 2 : 1))
            .hover(.rect(cornerRadius: 14, style: .continuous), on: !on, strength: 0.05)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: details of the chosen card

    @ViewBuilder private var details: some View {
        switch chosen {
        case .heat: heat
        case .cpu:
            chart("CPU", [(s.slowKind, .green4, Format.percent(s.slowLoad), h.slowCores), (s.fastKind, .blue1, Format.percent(s.fastLoad), h.fastCores)], top: 1, more: .compute, format: Format.percent)
        case .gpu: chart("GPU", [("GPU", .blue1, s.gpu.map(Format.percent) ?? "–", h.gpu)], top: 1, more: .compute, format: Format.percent)
        case .memory: memory
        case .battery: battery
        case .power: chart(tr("System power"), [(tr("Power"), .blue1, Format.watts(s.systemWatts), h.power)]) { fmt("%.0f W", $0) }
        case .network:
            chart(tr("Network"), [(tr("Down"), .blue1, Format.rate(s.netIn), h.netIn), (tr("Up"), .aqua3, Format.rate(s.netOut), h.netOut)], floor: 65536, format: Format.rate)
        case .disk:
            chart(tr("Storage"), [(tr("Read"), .blue1, Format.rate(s.diskRead), h.diskRead), (tr("Write"), .aqua3, Format.rate(s.diskWrite), h.diskWrite)], floor: 65536, more: .storage, format: Format.rate)
        }
    }

    private typealias Part = (name: String, color: Color, now: String, values: [Double])
    private func chart(_ title: String, _ parts: [Part], top: Double? = nil, floor: Double = 8, more: Pages.Section? = nil, format: @escaping (Double) -> String) -> some View {
        Card(title: title, trailing: { link(more) }) { plot(title, parts, top: top, floor: floor, format: format) }
    }
    @ViewBuilder private func plot(_ label: String, _ parts: [Part], top: Double? = nil, floor: Double = 8, format: @escaping (Double) -> String) -> some View {
        Legend(items: parts.map { ($0.name, $0.color, $0.now) })
        LiveChart(label: label, traces: parts.map { Trace(id: $0.name, color: $0.color, values: $0.values) }, tick: s.tick, top: top, floor: floor, format: format)
    }
    @ViewBuilder private func link(_ page: Pages.Section?) -> some View {
        if let page {
            Button { pages.open(page) } label: {
                HStack(spacing: 3) { Text(tr("Open %@", page.title)); Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)) }.hoverWords()
            }
            .buttonStyle(.plain).foregroundStyle(Color.blue1)
        }
    }
    /// What it is now on the left, how it got there on the right.
    private func halves(@ViewBuilder _ left: () -> some View, @ViewBuilder _ right: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 14, content: left).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            VStack(alignment: .leading, spacing: 12, content: right).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
    private func row(_ name: String, _ value: String, _ color: Color? = nil) -> some View {
        HStack(spacing: 8) {
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Fact(name, value)
        }
        .font(.system(size: 13)).frame(maxHeight: 56)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private var heat: some View {
        Card(title: tr("Temperature"), trailing: { ThermalBadge(level: s.thermal) }) {
            halves {
                HeatMap(snapshot: s)
                HStack(spacing: 0) {
                    let hot = s.sensor(T_HOT)
                    stat(tr("Hottest point"), hot?.now, level: hot?.level ?? .normal)
                    stat(tr("Highest since launch"), hot?.max)
                    stat(tr("SoC average"), s.sensor(T_SOC)?.now)
                }
            } _: {
                plot(tr("Temperature"), [("CPU", .blue1, Format.temp1(h.cpuTemp.last), h.cpuTemp), (tr("Battery"), .aqua3, Format.temp1(h.batteryTemp.last), h.batteryTemp)], top: 120) { Format.temp0($0) }
            }
        }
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

    private var memory: some View {
        let parts: [(String, Color, Double)] = [(tr("Apps"), .blue1, s.memApp), (tr("Wired"), .blue1.opacity(0.65), s.memWired), (tr("Compressed"), .blue1.opacity(0.35), s.memCompressed)]
        return Card(title: tr("Memory"), trailing: { link(.processes) }) {
            halves {
                BlockLayers(blocks: segments(parts.map { ($0.2 / s.memTotal, $0.1) })).clipShape(.rect(cornerRadius: 6)).frame(height: 24).accessibilityHidden(true)
                VStack(spacing: 0) {
                    ForEach(parts, id: \.0) { row($0.0, Format.bytes($0.2), $0.1) }
                    row(tr("Free"), Format.bytes(max(0, s.memTotal - s.memUsed)), .track)
                    row(tr("Swap on disk"), Format.bytes(s.swap), .clear)
                }
            } _: {
                plot(tr("Memory"), [(tr("In use"), .blue1, Format.percent(s.memFraction), h.memory)], top: 1, format: Format.percent)
            }
        }
    }
    /// Segments end to end, a little apart, then the free remainder.
    private func segments(_ parts: [(share: Double, color: Color)]) -> [Block] {
        var x = 0.0
        return parts.map { part in
            defer { x += part.share }
            return Block(frame: CGRect(x: x, y: 0, width: max(0, part.share - 0.005), height: 1), color: part.color)
        } + [Block(frame: CGRect(x: x, y: 0, width: max(0, 1 - x), height: 1), color: .track)]
    }

    private var battery: some View {
        Card(title: tr("Battery"), trailing: { link(.battery) }) {
            halves {
                VStack(spacing: 0) {
                    row(tr("Charge"), s.batteryPercent.map { "\($0)%" } ?? "–")
                    row(tr("Running on"), s.source?.name ?? "–").help(s.source?.explanation ?? "")
                    if let minutes = s.batteryMinutes { row(s.source == .charging ? tr("Until full") : tr("Time left"), Format.duration(minutes)) }
                    if s.source != .charger { row(s.source == .charging ? tr("Going into the battery") : tr("Coming from the battery"), Format.watts(abs(s.batteryWatts))) }
                    row(tr("Temperature now"), Format.temp1(s.sensor(T_BATT)?.now))
                    row(tr("Highest since launch"), Format.temp1(s.sensor(T_BATT)?.max))
                }
            } _: {
                plot(tr("Battery temperature"), [(tr("Temperature"), .blue1, Format.temp1(h.batteryTemp.last), h.batteryTemp)], top: 60) { Format.temp0($0) }
            }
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

/// The parts that get hot, laid out as in the Mac: chips above, battery below. Each tile takes on color,
/// and its bar fills, as the part nears its own limit.
struct HeatMap: View {
    let snapshot: Snapshot

    var body: some View {
        let chips = [(snapshot.slowKind, T_ECPU), (snapshot.fastKind, T_PCPU), ("GPU", T_GPU), ("SSD", T_SSD)]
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

    private func chip(_ name: String, _ r: SensorReading?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color.ink2).lineLimit(2, reservesSpace: true)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Degrees(value: r?.now, size: 30, decimals: 0)
                LevelIcon(level: r?.level ?? .normal)
            }
            Spacer(minLength: 0)
            Meter(value: r?.heat ?? 0, color: (r?.level ?? .normal).color)
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background { tint(r) }
        .opacity(r?.now == nil ? 0.55 : 1)
        .help(note(r))
    }

    private func battery(_ r: SensorReading?) -> some View {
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
            Meter(value: r?.heat ?? 0, color: (r?.level ?? .normal).color)
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { tint(r) }
        .opacity(r?.now == nil ? 0.55 : 1)
        .help(note(r))
    }

    /// Neutral until a part gets warm.
    private func tint(_ r: SensorReading?) -> some View {
        ZStack {
            BlockLayers(blocks: [Block(frame: CGRect(x: 0, y: 0, width: 1, height: 1), color: .track.opacity(0.55), radius: 12),
                                 Block(frame: CGRect(x: 0, y: 0, width: 1, height: 1), color: (r?.level ?? .normal).color.opacity(r?.level == .hot || r?.level == .warm ? 0.16 : 0), radius: 12)])
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.hairline)
        }
    }
    private func note(_ r: SensorReading?) -> String {
        guard let r, r.now != nil else { return tr("Asleep, or not readable on this Mac") }
        return (r.stale ? tr("Asleep. Last reading shown. ") : "") + tr("The bar is full at %@, the limit for this part.", Format.temp0(r.crit))
    }
}
