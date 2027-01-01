import SwiftUI

/// One sentence on how the Mac is doing, a reading for each thing measured, and the details of the chosen one.
struct OverviewView: View {
    enum Metric: String, CaseIterable {
        case heat, cpu, gpu, memory, battery, power, network, disk
        static let key = "overviewMetric"
    }
    @EnvironmentObject private var feed: Feed
    @EnvironmentObject private var pages: Pages
    @Environment(\.stacked) private var stacked
    @AppStorage(Metric.key) private var chosen = Metric.heat
    private var s: Snapshot { feed.now }
    private var h: History { feed.history }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            summary.frame(height: TextSize.fit(46)).padding(.bottom, 4)
            VStack(spacing: 4) {
                HStack(spacing: 4) { ForEach(Metric.allCases.prefix(4), id: \.self, content: reading) }.frame(height: readingHeight)
                HStack(spacing: 4) { ForEach(Metric.allCases.suffix(4), id: \.self, content: reading) }.frame(height: readingHeight)
            }
            .padding(Radius.card - Radius.inner).modifier(CardSurface())
            details.frame(height: stacked && [.heat, .memory, .battery].contains(chosen) ? 680 : 440).guide(.heat)
        }
    }

    // MARK: the sentence

    private var summary: some View {
        let condition = s.condition
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(condition.sentence).font(.text(22, .semibold)).foregroundStyle(Color.ink)
                    Image(systemName: condition.icon).font(.text(15)).foregroundStyle(condition.color)
                }
                Text(facts).font(.text(13)).monospacedDigit().foregroundStyle(Color.ink2)
            }
            .lineLimit(1).minimumScaleFactor(0.8).accessibilityElement(children: .combine)
            if condition.comesFromApps {
                Spacer(minLength: 12)
                Button { pages.open(.processes) } label: {
                    HStack(spacing: 3) { Text(tr("See which apps weigh the most")); Image(systemName: "chevron.right").font(.text(9, .semibold)) }.font(.text(13)).hoverWords()
                }
                .buttonStyle(.plain).foregroundStyle(Color.blue1).padding(.trailing, 16)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: condition)
    }
    /// Only what the readings below do not say already.
    private var facts: String {
        let text = [s.thermal == 0 ? tr("Not throttling") : nil, s.sensor(T_HOT)?.max.map { tr("highest %@ since launch", Format.temp0($0)) }].compactMap { $0 }.joined(separator: " · ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    // MARK: readings

    /// Larger text puts the note on a line of its own.
    private var readingHeight: Double { TextSize.current == .normal ? 120 : TextSize.fit(30) + 94 }
    private struct Face {
        var icon: String, title: String, value: String, note: String
        var trace: [Double]?, top: Double?      // the small chart; without one, a bar shows `share`
        var share = 0.0, level = SensorReading.Level.normal
    }
    private func face(_ metric: Metric) -> Face {
        switch metric {
        case .heat:
            return Face(icon: "thermometer.medium", title: tr("Temperature"), value: s.sensor(T_HOT)?.now.map(Format.temp0) ?? "–", note: tr("Hottest point"),
                        trace: h.cpuTemp, top: heatTop, level: s.sensor(T_HOT)?.level ?? .normal)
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
                        note: s.source == .charging ? tr("Battery taking %@", Format.watts(abs(s.batteryWatts))) : h.power.filter(\.isFinite).max().map { tr("Highest %@", Format.watts($0)) } ?? " ", trace: h.power)
        case .network:
            return Face(icon: "network", title: tr("Network"), value: Format.rate(s.netIn), note: tr("Up") + " " + Format.rate(s.netOut), trace: h.netIn)
        case .disk:
            return Face(icon: "internaldrive", title: tr("Storage"), value: Format.rate(s.diskRead + s.diskWrite), note: tr("%@ free", Format.bytes(s.diskFree, unit: 1000)),
                        trace: zip(h.diskRead, h.diskWrite).map(+), level: s.diskLevel)
        }
    }

    /// The axis reaches 120 °C only when something gets that hot, so that everyday changes can be seen.
    private var heatTop: Double { (h.cpuTemp.filter(\.isFinite).max() ?? 0) > 78 ? 120 : 80 }

    private func reading(_ metric: Metric) -> some View {
        let face = face(metric), on = metric == chosen, shape = RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
        return Button { chosen = metric } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: face.icon).font(.text(12, .medium)).foregroundStyle(on ? Color.blue1 : .ink2).frame(width: TextSize.fit(16))
                    Text(face.title).font(.text(13, .medium)).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    LevelIcon(level: face.level)
                }
                let line = TextSize.current == .normal ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 7)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                line {
                    Ticker(face.value, size: 28).fixedSize()
                    Text(face.note).font(.text(11)).monospacedDigit().foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.top, 8)
                Spacer(minLength: 4)
                Group {
                    if let trace = face.trace {
                        LineLayers(traces: [Trace(id: face.title, color: .blue1, values: trace)], scale: face.top ?? max(trace.filter(\.isFinite).max() ?? 0, 1) * 1.1, tick: s.tick)
                    } else {
                        Meter(value: face.share, color: face.level.color).frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .frame(height: 24).accessibilityHidden(true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.blue1.opacity(on ? 0.12 : 0), in: shape)
            .hover(shape, on: !on, strength: 0.05)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: details of the chosen reading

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
                HStack(spacing: 3) { Text(tr("Open %@", page.title)); Image(systemName: "chevron.right").font(.text(9, .semibold)) }.hoverWords()
            }
            .buttonStyle(.plain).foregroundStyle(Color.blue1)
        }
    }
    /// What it is now on the left, how it got there on the right, or below.
    private func halves(@ViewBuilder _ left: () -> some View, @ViewBuilder _ right: () -> some View) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 20)) : AnyLayout(HStackLayout(alignment: .top, spacing: 24))
        return layout {
            VStack(alignment: .leading, spacing: 14, content: left).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            VStack(alignment: .leading, spacing: 12, content: right).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
    private func row(_ name: String, _ value: String, _ color: Color? = nil) -> some View {
        HStack(spacing: 8) {
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Fact(name, value)
        }
        .font(.text(13)).frame(maxHeight: 72)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }

    private var heat: some View {
        Card(title: tr("Temperature"), trailing: { if s.thermal > 0 { ThermalBadge(level: s.thermal) } }) {
            halves { HeatTable(snapshot: s) } _: {
                plot(tr("Temperature"), [("CPU", .blue1, Format.temp1(h.cpuTemp.last), h.cpuTemp), (tr("Battery"), .aqua3, Format.temp1(h.batteryTemp.last), h.batteryTemp)], top: heatTop) { Format.temp0($0) }
            }
        }
    }

    private var memory: some View {
        let parts: [(String, Color, Double)] = [(tr("Apps"), .blue1, s.memApp), (tr("Wired"), .blue1.opacity(0.65), s.memWired), (tr("Compressed"), .blue1.opacity(0.35), s.memCompressed)]
        return Card(title: tr("Memory"), trailing: { link(.processes) }) {
            halves {
                BlockLayers(blocks: segments(parts.map { ($0.2 / s.memTotal, $0.1) })).clipShape(.rect(cornerRadius: Radius.small)).frame(height: 24).accessibilityHidden(true)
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
                .font(.text(10)).foregroundStyle(level == .hot ? Color.critical : .warning)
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
            .font(.text(12, .medium))
            .animation(.easeInOut(duration: 0.3), value: level)
    }
}

/// The parts that get hot, one to a line. The bar fills, and takes on color, as a part nears its own limit.
struct HeatTable: View {
    let snapshot: Snapshot

    var body: some View {
        let parts = [(snapshot.slowKind, T_ECPU), (snapshot.fastKind, T_PCPU), ("GPU", T_GPU), ("SSD", T_SSD), (tr("Battery"), T_BATT), (tr("SoC average"), T_SOC)].map { ($0.0, snapshot.sensor($0.1)) }
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Spacer()
                Text(tr("Now")).frame(width: Self.now, alignment: .trailing)
                Text(tr("Highest")).frame(width: Self.highest, alignment: .trailing)
            }
            .font(.text(11)).foregroundStyle(Color.ink2).lineLimit(1).padding(.bottom, 5)
            ForEach(parts, id: \.0) { line($0.0, $0.1) }
        }
        .accessibilityElement()
        .accessibilityLabel(tr("Temperature by component"))
        .accessibilityValue(parts.map { "\($0.0) \(Format.temp($0.1?.now))" }.joined(separator: ", "))
    }
    private static var now: Double { TextSize.fit(74) }
    private static var highest: Double { TextSize.fit(62) }

    private func line(_ name: String, _ r: SensorReading?) -> some View {
        HStack(spacing: 12) {
            Text(name).foregroundStyle(Color.ink).frame(width: TextSize.fit(118), alignment: .leading)
            Meter(value: r?.heat ?? 0, color: (r?.level ?? .normal).color)
            HStack(spacing: 4) {
                LevelIcon(level: r?.level ?? .normal)
                Live(Format.temp1(r?.now)).fontWeight(.semibold).foregroundStyle(Color.ink)
            }
            .frame(width: Self.now, alignment: .trailing)
            Live(Format.temp1(r?.max)).foregroundStyle(Color.ink2).frame(width: Self.highest, alignment: .trailing)
        }
        .font(.text(13)).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxHeight: .infinity)
        .contentShape(.rect)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
        .opacity(r?.now == nil ? 0.55 : 1)
        .help(note(r))
    }
    private func note(_ r: SensorReading?) -> String {
        guard let r, r.now != nil else { return tr("Asleep, or not readable on this Mac") }
        return (r.stale ? tr("Asleep. Last reading shown. ") : "") + tr("The bar is full at %@, the limit for this part.", Format.temp0(r.crit))
    }
}
