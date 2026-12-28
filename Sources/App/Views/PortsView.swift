import SwiftUI

/// What is plugged in, the power through each port, and how fast data moves.
struct PortsView: View {
    @EnvironmentObject private var feed: Feed
    @Environment(\.calm) private var still

    var body: some View {
        let ports = feed.now.ports ?? []
        VStack(spacing: 14) {
            if ports.isEmpty {
                ContentUnavailableView(feed.now.ports == nil ? tr("Reading the ports…") : tr("macOS does not say what the ports of this Mac are doing."), systemImage: "cable.connector")
                    .frame(maxWidth: .infinity, minHeight: 420)
            } else {
                PowerFlow(ports: ports, source: feed.now.source, system: feed.now.systemWatts).entrance(0)
                rows(ports.filter(\.used), free: ports.filter { !$0.used })
            }
        }
        .animation(still ? nil : .page, value: ports.map(\.devices.count))
        .animation(still ? nil : .page, value: ports.map(\.used))
    }

    /// Ports in use get a card each. The free ones share the empty place next to the last card, or a flat row of their own.
    @ViewBuilder private func rows(_ used: [PortReading], free: [PortReading]) -> some View {
        let across = used.count < 3 ? used.count + (free.isEmpty ? 0 : 1) : used.count == 4 ? 2 : 3
        let gap = !used.isEmpty && used.count % across != 0
        let example = used.first { !$0.magsafe } ?? used.first
        ForEach(Array(stride(from: 0, to: used.count, by: max(across, 1))), id: \.self) { start in
            let row = used[start..<min(start + across, used.count)]
            let lines = row.map { max(1, $0.devices.count) }.max() ?? 1
            HStack(spacing: 14) {
                ForEach(row) { port in
                    PortCard(port: port, lines: lines, traces: feed.history.ports[port.id] ?? .init(), tick: feed.now.tick)
                        .transition(.opacity).entrance((row.firstIndex(of: port) ?? 0) + 1)
                        .anchorPreference(key: GuideTargets.self, value: .bounds) { port.id == example?.id ? [.ports: $0] : [:] }
                }
                if row.count < across {
                    VStack(spacing: 14) { ForEach(free) { FreePort(port: $0) } }.frame(maxWidth: .infinity, maxHeight: .infinity).entrance(row.count + 1)
                }
            }
            .modifier(RowHeight(least: max(340 + 42 * Double(lines), 90 * Double(free.count)), fills: used.count <= across, below: gap || free.isEmpty ? 0 : 110))
        }
        if !gap, !free.isEmpty {
            HStack(spacing: 14) { ForEach(free) { FreePort(port: $0) } }.frame(height: 96).entrance(across + 1)
                .anchorPreference(key: GuideTargets.self, value: .bounds) { example == nil ? [.ports: $0] : [:] }
        }
    }
}

/// Cards in a row are equally tall, so their charts line up. A single row also uses the free height of the window.
private struct RowHeight: ViewModifier {
    let least: Double, fills: Bool, below: Double
    func body(content: Content) -> some View {
        if fills {
            content.containerRelativeFrame(.vertical) { height, _ in min(max(least, height - 138 - below), least + 190) }
        } else {
            content.frame(height: least)
        }
    }
}

/// Charger, Mac and devices in a row, with the watts between them.
private struct PowerFlow: View {
    let ports: [PortReading], source: PowerSource?, system: Double?     // no source: a Mac without a battery

    var body: some View {
        let input = ports.compactMap(\.fromCharger?.watts), output = ports.compactMap(\.toDevice?.watts).reduce(0, +)
        let charging = ports.contains(where: \.charging) || (source ?? .battery) != .battery
        let (icon, name): (String, String) = charging ? ("powerplug.fill", tr("Charger")) : source == nil ? ("powerplug.fill", tr("Wall outlet")) : ("battery.75percent", tr("Battery"))
        HStack(alignment: .top, spacing: 0) {
            node(icon, name, active: true)
            arrow(!charging ? Format.watts(system) : input.isEmpty ? "–" : Format.watts(input.reduce(0, +)), active: true)
            node("laptopcomputer", tr("This Mac"), active: true)
            arrow(Format.watts(output), active: output > 0.05)
            node("cable.connector", tr("Your devices"), active: output > 0.05)
        }
        .padding(.horizontal, 28).padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background(Color.card, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.hairline))
        .shadow(color: .black.opacity(0.04), radius: 5, y: 2)
        .accessibilityElement(children: .combine)
    }

    private func node(_ icon: String, _ name: String, active: Bool) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 19, weight: .medium)).foregroundStyle(active ? Color.blue1 : .ink2)
                .frame(width: 46, height: 46).background((active ? Color.blue1 : .ink2).opacity(0.12), in: .circle)
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink2).lineLimit(1)
        }
        .frame(width: 110)
    }
    private func arrow(_ value: String, active: Bool) -> some View {
        VStack(spacing: 0) {
            Live(value).font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(active ? Color.ink : .ink2).frame(height: 18).offset(y: -4)
            HStack(spacing: -1) {       // level with the middle of the circles
                Capsule().frame(height: 2)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .heavy))
            }
            .foregroundStyle(active ? Color.blue1 : .track)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PortCard: View {
    let port: PortReading, lines: Int, traces: History.PortTraces, tick: Int

    var body: some View {
        Card(title: port.name, trailing: { Text(port.spot).lineLimit(1) }) {
            status
            VStack(alignment: .leading, spacing: 10) {
                if port.devices.isEmpty {
                    row("cable.connector", tr("Something is plugged in"), tr("It does not say what it is"))
                        .help(tr("Often a cable, or a device that only takes power."))
                }
                ForEach(port.devices) { d in
                    row(d.icon, d.name.isEmpty ? d.kindName : d.name, detail(d), depth: d.depth, read: d.read, write: d.write)
                }
            }
            .frame(height: 42 * Double(lines) - 10, alignment: .top)       // the same in every card of the row
            Divider()
            // Two halves of equal height.
            if let input = port.fromCharger { power(input, traces.input, tr("Power in")) } else if let output = port.toDevice { power(output, traces.output, tr("Power out")) }
            if !port.magsafe, port.devices.isEmpty || port.devices.contains(where: { $0.kind != DEVICE_CHARGER }), let read = port.read, let write = port.write {
                data(read, write)
            } else if port.fromCharger != nil || port.toDevice != nil {
                charger
            } else {
                Text(tr("This port does not report its power or data rate.")).font(.system(size: 12)).foregroundStyle(Color.ink2)
                Spacer(minLength: 0)
            }
        }
    }

    private var status: some View {
        let (text, icon, color): (String, String, Color) =
            port.wet ? (tr("Liquid in this port. Unplug everything and let it dry."), "drop.triangle.fill", .critical)
            : port.waiting ? (tr("macOS is asking whether to allow this accessory"), "hand.raised.fill", .warning)
            : port.charging ? (tr("Powers this Mac"), "bolt.fill", .good)
            : (port.toDevice?.watts ?? 0) > 0.05 ? (tr("Powers your device"), "bolt.fill", .blue1)
            : (tr("Connected"), "checkmark.circle.fill", .good)
        return Label { Text(text).foregroundStyle(Color.ink2) } icon: { Image(systemName: icon).foregroundStyle(color) }
            .font(.system(size: 12)).lineLimit(2).padding(.top, -7)
    }

    // MARK: devices

    private func detail(_ d: DeviceReading) -> String {
        var parts = d.name.isEmpty ? [] : [d.kindName]
        if !d.maker.isEmpty, !d.name.hasPrefix(d.maker), d.kind != DEVICE_CHARGER { parts.append(d.maker) }
        if let screen = d.screen { parts.append(screen) }
        // A video adapter only introduces itself over USB, so its link speed says nothing.
        if let link = d.link, d.kind != DEVICE_ADAPTER, d.kind != DEVICE_DISPLAY { parts.append(Format.link(link)) }
        if d.kind == DEVICE_CHARGER, let watts = port.chargerWatts, let volts = port.chargerVolts { parts.append(tr("up to %.0f W at %.0f V", watts, volts)) }
        return parts.joined(separator: " · ")
    }
    private func row(_ icon: String, _ name: String, _ detail: String, depth: Int = 0, read: Double? = nil, write: Double? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink)
                .frame(width: 32, height: 32).background(Color.track, in: .rect(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink)
                if !detail.isEmpty { Text(detail).font(.system(size: 11)).foregroundStyle(Color.ink2) }
            }
            .lineLimit(1).truncationMode(.tail)
            if let read, let write {
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) { Live("↓ " + Format.rate(read)); Live("↑ " + Format.rate(write)) }
                    .font(.system(size: 11)).foregroundStyle(Color.ink2).fixedSize()
            }
        }
        .frame(height: 32)
        .padding(.leading, Double(min(depth, 3)) * 16)
        .help(detail.isEmpty ? name : name + "\n" + detail)
        .accessibilityElement(children: .combine)
    }

    // MARK: numbers

    private func power(_ p: PortReading.Power, _ trace: [Double], _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(.system(size: 12)).foregroundStyle(Color.ink2)
                Spacer(minLength: 0)
                Live(fmt("%.1f V · %.2f A", p.volts, p.amps)).font(.system(size: 11)).foregroundStyle(Color.ink2)
                Live(Format.watts(p.watts)).font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(Color.ink)
            }
            .lineLimit(1).frame(height: 18)
            LiveChart(label: name, traces: [Trace(id: tr("Power"), color: .blue1, values: trace)], tick: tick, floor: 4) { fmt("%.0f W", $0) }
        }
        .frame(maxHeight: .infinity)
    }

    /// What a port without data has to say: how hard the charger works.
    private var charger: some View {
        let seen = (port.fromCharger == nil ? traces.output : traces.input).filter { $0.isFinite && $0 > 0 }
        return VStack(alignment: .leading, spacing: 9) {
            if let now = port.fromCharger?.watts, let most = port.chargerWatts {
                line(tr("Charger in use"), Format.percent(min(1, now / most)))
                Meter(value: now / most).padding(.bottom, 3)
            }
            if let top = seen.max() {
                line(tr("Average"), Format.watts(seen.reduce(0, +) / Double(seen.count)))
                line(tr("Highest"), Format.watts(top))
            }
        }
        .help(tr("Average and highest of the last few minutes, as in the chart."))
        .frame(maxHeight: .infinity, alignment: .top)
    }
    private func line(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.system(size: 12)).foregroundStyle(Color.ink2)
            Spacer(minLength: 8)
            Live(value).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink)
        }
        .lineLimit(1).frame(height: 18)
    }

    private func data(_ read: Double, _ write: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Legend(items: [(tr("Read"), .blue1, Format.rate(read)), (tr("Write"), .orange2, Format.rate(write))]).frame(height: 18)
                .help(tr("Read: into the Mac. Write: out of the Mac. The picture for a display travels separately and is not counted."))
            LiveChart(label: tr("Data"), traces: [Trace(id: tr("Read"), color: .blue1, values: traces.read), Trace(id: tr("Write"), color: .orange2, values: traces.write)],
                      tick: tick, floor: 65536, format: Format.rate)
            if port.devices.contains(where: { $0.kind == DEVICE_DISPLAY }) {
                Text(tr("Not counting the picture for the display")).font(.system(size: 11)).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.85)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct FreePort: View {
    let port: PortReading
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: port.name.hasPrefix("HDMI") ? "display" : port.magsafe ? "powerplug" : "cable.connector").font(.system(size: 18)).foregroundStyle(Color.ink2).frame(height: 24)
            Text(port.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink)
            Text(port.spot.isEmpty ? tr("Empty") : tr("Empty") + " · " + port.spot).font(.system(size: 12)).foregroundStyle(Color.ink2)
        }
        .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.ink2.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [5, 5])))
        .accessibilityElement(children: .combine)
    }
}
