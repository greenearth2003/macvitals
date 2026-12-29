import SwiftUI

struct MenuBarPanel: View {
    @EnvironmentObject private var feed: Feed
    @EnvironmentObject private var floating: FloatingWindow
    @Environment(\.openWindow) private var openWindow
    private var s: Snapshot { feed.now }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text(tr("CPU temperature")).font(.system(size: 11)).foregroundStyle(Color.ink2)
                    Degrees(value: s.sensor(T_PCPU)?.now ?? s.sensor(T_SOC)?.now, size: 28)
                }
                Spacer()
                ThermalBadge(level: s.thermal)
            }
            LiveChart(label: tr("CPU temperature"), traces: [Trace(id: "CPU", color: .orange2, values: feed.history.cpuTemp)], tick: s.tick, top: 120) { Format.temp0($0) }
                .frame(height: 54)
            VStack(spacing: 8) {
                MeterRow(name: "CPU", value: s.cpu, text: Format.percent(s.cpu))
                MeterRow(name: tr("Memory"), value: s.memFraction, text: Format.percent(s.memFraction))
                MeterRow(name: "GPU", value: s.gpu ?? 0, text: s.gpu.map(Format.percent) ?? "–")
            }
            if let source = s.source {
                Label(source.short, systemImage: source.icon).font(.system(size: 12)).foregroundStyle(Color.ink2).help(source.explanation)
            }
            Divider()
            VStack(spacing: 6) {
                ForEach(s.processes.sorted { $0.cpu > $1.cpu }.prefix(3)) { p in
                    HStack {
                        Text(p.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Live(fmt("%.0f%%", p.cpu)).foregroundStyle(Color.ink2)
                    }
                    .font(.system(size: 12))
                }
            }
            Divider()
            HStack {
                Button(tr("Open MacVitals")) {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Button(floating.shown ? tr("Hide floating") : tr("Float")) { floating.toggle() }.help(tr("A small window that stays above other apps"))
                Spacer()
                Button(tr("Quit")) { NSApp.terminate(nil) }
            }
        }
        .padding(16).frame(width: 300)
        .background(Color.card)      // the panel of macOS lets what is behind it through, which can be as grey as the text
    }
}
