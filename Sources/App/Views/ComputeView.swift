import SwiftUI

/// What the processors are doing: how busy they are on the left, everything else about them on the right.
struct ComputeView: View {
    @EnvironmentObject private var feed: Feed
    @Environment(\.stacked) private var stacked
    private var s: Snapshot { feed.now }

    var body: some View {
        Pair {
            VStack(spacing: 14) { cpu; gpu }.frame(height: 774)
            details.frame(width: stacked ? nil : TextSize.fit(330), height: stacked ? TextSize.fit(470) : 774)
        }
    }

    // MARK: load

    private var cpu: some View {
        Card(tr("CPU load")) {
            HStack(alignment: .firstTextBaseline) {
                Ticker(s.ready ? Format.percent(s.cpu) : "–", size: 40)
                Spacer()
                Legend(items: [(s.slowKind, .green4, Format.percent(s.slowLoad)), (s.fastKind, .blue1, Format.percent(s.fastLoad))])
            }
            LiveChart(label: tr("CPU load"), traces: [Trace(id: s.slowKind, color: .green4, values: feed.history.slowCores), Trace(id: s.fastKind, color: .blue1, values: feed.history.fastCores)],
                      tick: s.tick, top: 1, format: Format.percent)
            caption(tr("Load per core"))
            CoreBars(cores: s.cores, names: s.coreNames, slow: s.slowCores).frame(height: 88)
        }
    }

    private var gpu: some View {
        Card(tr("GPU load")) {
            Ticker(s.gpu.map(Format.percent) ?? "–", size: 40)
            LiveChart(label: tr("GPU load"), traces: [Trace(id: "GPU", color: .aqua3, values: feed.history.gpu)], tick: s.tick, top: 1, format: Format.percent)
            if !s.gpuClocks.isEmpty {
                PaceBar(pace: GPUPace(s.gpuClocks), off: s.gpuOff, cores: s.gpuCores)
            }
        }
    }
    private func caption(_ text: String) -> some View { Text(text).font(.text(11)).foregroundStyle(Color.ink2).padding(.bottom, -4) }

    // MARK: details

    private var details: some View {
        Card(title: tr("Details"), trailing: { if s.thermal > 0 { ThermalBadge(level: s.thermal) } }) {
            VStack(spacing: 0) {
                heading(s.slowKind, .green4, cores: s.slowCores)
                row(tr("Clock speed"), speed(s.slowGHz, s.slowTopGHz))
                temperature(T_ECPU)
                heading(s.fastKind, .blue1, cores: s.cores.count - s.slowCores)
                row(tr("Clock speed"), speed(s.fastGHz, s.fastTopGHz))
                temperature(T_PCPU)
                heading("GPU", .aqua3, cores: s.gpuCores, note: tr("macOS reports the GPU as a whole, not core by core."))
                row(tr("Clock speed"), s.gpuGHz == nil && !s.gpuClocks.isEmpty ? tr("Idle") : speed(s.gpuGHz, s.gpuClocks.last?.ghz))
                row(tr("Power"), Format.watts(s.gpuWatts))
                row(tr("Memory in use"), s.gpuMemory.map { Format.bytes($0) } ?? "–")
                temperature(T_GPU)
                heading(tr("Whole Mac"), nil, cores: nil)
                row(tr("Load average"), fmt("%.1f  %.1f  %.1f", s.load[0], s.load[1], s.load[2]))
                    .help(tr("Tasks running or waiting for a core, over the last 1, 5 and 15 minutes. This Mac has %d cores.", s.cores.count))
            }
            .font(.text(13))
        }
    }
    private func heading(_ name: String, _ color: Color?, cores: Int?, note: String? = nil) -> some View {
        HStack(spacing: 6) {
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Text(name).fontWeight(.semibold).foregroundStyle(Color.ink)
            Spacer()
            if let cores {
                HStack(spacing: 4) {
                    Text(tr("%d cores", cores))
                    if note != nil { Image(systemName: "info.circle").font(.text(11)) }
                }
                .foregroundStyle(Color.ink2).help(note ?? "").accessibilityHint(note ?? "")
            }
        }
        .padding(.top, 10)
        .frame(maxHeight: .infinity)
    }
    /// Like a row in System Settings: a hairline above, and as tall as there is room.
    private func row(_ name: String, _ value: String) -> some View {
        Fact(name, value).frame(maxHeight: .infinity).overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
    }
    @ViewBuilder private func temperature(_ sensor: Int) -> some View {
        row(tr("Temperature"), Format.temp1(s.sensor(sensor)?.now))
        row(tr("Highest since launch"), Format.temp1(s.sensor(sensor)?.max))
    }
    private func speed(_ now: Double?, _ top: Double?) -> String {
        guard let now else { return "–" }
        return top.map { tr("%.2f of %.2f GHz", now, $0) } ?? fmt("%.2f GHz", now)
    }
}

/// A name and its value, at the two ends of a line.
struct Fact: View {
    let name: String, value: String
    init(_ name: String, _ value: String) { (self.name, self.value) = (name, value) }
    var body: some View {
        HStack {
            Text(name).foregroundStyle(Color.ink2)
            Spacer()
            Live(value).fontWeight(.semibold).foregroundStyle(Color.ink)
        }
    }
}

/// Upright bars with a name below each, in two groups: the second starts at `split`.
private struct BarRow: View {
    let values: [Double], names: [String], split: Int
    let color: (Int) -> Color
    private let gap = 6.0, groupGap = 16.0

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width, extra = split > 0 && split < values.count ? groupGap - gap : 0
            let bar = max(1, (width - gap * Double(max(values.count - 1, 0)) - extra) / Double(max(values.count, 1)))
            let x = { (i: Int) in Double(i) * (bar + gap) + (i >= split ? extra : 0) }
            VStack(spacing: 4) {
                BlockLayers(blocks: values.indices.map { Block(frame: CGRect(x: x($0) / width, y: 0, width: bar / width, height: 1), color: .track, radius: 4) }
                            + values.indices.map { Block(frame: CGRect(x: x($0) / width, y: 1 - values[$0], width: bar / width, height: values[$0]), color: color($0), radius: 4, minimum: values[$0] > 0.002 ? 2 : 0) }, vertical: true)
                ZStack(alignment: .topLeading) {
                    ForEach(values.indices, id: \.self) { i in
                        Text(verbatim: i < names.count ? names[i] : "").font(.text(10)).monospacedDigit().foregroundStyle(Color.ink2)
                            .lineLimit(1).minimumScaleFactor(0.7).frame(width: bar).offset(x: x(i))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading).frame(height: TextSize.fit(13))
            }
        }
        .accessibilityElement()
        .accessibilityValue(zip(names, values).map { "\($0) \(Format.percent($1))" }.joined(separator: ", "))
    }
}

/// Per-core load, slower cluster first.
private struct CoreBars: View {
    let cores: [Double], names: [String], slow: Int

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
        BarRow(values: cores, names: names, split: slow, color: color)
            .help(tr("Green: efficient cores. Blue: fast cores. Yellow above 50%, orange above 80%, red above 95%."))
            .accessibilityLabel(tr("Load per core"))
    }
}

/// How the GPU spent the time since the last sample. One bar for the whole GPU, so that nobody takes its parts for cores.
private struct PaceBar: View {
    let pace: GPUPace, off: Double, cores: Int?

    private var groups: [(name: String, color: Color, clocks: [GPUPace.Clock])] {
        [(tr("Slow"), .aqua3.opacity(0.45), pace.slow), (tr("Medium"), .aqua3.opacity(0.7), pace.medium), (tr("Fast"), .aqua3, pace.fast)].filter { !$0.2.isEmpty }
    }
    /// Every clock speed, for those who want to know.
    private var details: String {
        (groups.map { group in
            "\(group.name):  " + group.clocks.map { fmt("%.1f GHz ", $0.ghz) + Format.percent($0.share) }.joined(separator: ",  ")
        } + [tr("Idle") + ":  " + Format.percent(off)]).joined(separator: "\n")
    }

    var body: some View {
        let parts = groups.map { (name: $0.name, color: $0.color, share: GPUPace.share($0.clocks)) }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("How fast the GPU runs"))
                Spacer(minLength: 8)
                Text(cores.map { tr("All %d cores together", $0) } ?? tr("All cores together"))
            }
            .font(.text(11)).foregroundStyle(Color.ink2).lineLimit(1)
            BlockLayers(blocks: Block.segments(parts.map { ($0.share, $0.color) }, gap: 0.004)).clipShape(.rect(cornerRadius: Radius.small)).frame(height: 22)
            Legend(items: parts.map { ($0.name, $0.color, Format.percent($0.share)) } + [(tr("Idle"), .track, Format.percent(off))])
        }
        .contentShape(.rect)
        .help(details)
        .accessibilityElement()
        .accessibilityLabel(tr("How fast the GPU runs"))
        .accessibilityValue((parts.map { "\($0.name) \(Format.percent($0.share))" } + ["\(tr("Idle")) \(Format.percent(off))"]).joined(separator: ", "))
    }
}
