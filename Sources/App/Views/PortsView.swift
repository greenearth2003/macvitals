import SwiftUI

/// What is plugged in, the power through each port, and how fast data moves.
struct PortsView: View {
    @EnvironmentObject private var feed: Feed
    @EnvironmentObject private var model: Model
    @Environment(\.stacked) private var stacked
    @State private var picked: Set<UInt64> = []     // empty: every port in use

    var body: some View {
        let ports = feed.now.ports ?? []
        if ports.isEmpty {
            ContentUnavailableView(feed.now.ports == nil ? tr("Reading the ports…") : tr("macOS does not say what the ports of this Mac are doing."), systemImage: "cable.connector")
                .frame(maxWidth: .infinity, minHeight: 420)
        } else {
            let shown = ports.filter { picked.isEmpty ? $0.used : picked.contains($0.id) }, ids = Set(shown.map(\.id))
            VStack(spacing: 14) {
                Card(title: model.macName.isEmpty ? tr("Ports of this Mac") : model.macName, trailing: { totals(ports) }) {
                    PortMap(mac: model.macName, ports: ports, chosen: ids) { id, add in picked = add ? ids.symmetricDifference([id]) : [id] }
                    HStack {
                        Text(tr("Click a port to see it. Hold ⌘ and click to see several at once."))
                        Spacer(minLength: 8)
                        if !picked.isEmpty { Button { picked = [] } label: { Text(tr("Show ports in use")).hoverWords() }.buttonStyle(.plain).foregroundStyle(Color.blue1) }
                    }
                    .font(.text(11)).foregroundStyle(Color.ink2).lineLimit(1).frame(height: TextSize.fit(14))
                }
                .guide(.ports)
                ForEach(feed.now.airpods) { AirPodsStrip(pods: $0) }
                cards(shown).overlay { Veil(shown: ids) }
            }
        }
    }

    /// Where the power comes from and how much goes out again.
    private func totals(_ ports: [PortReading]) -> some View {
        let input = ports.compactMap(\.fromCharger?.watts), output = ports.compactMap(\.toDevice?.watts).reduce(0, +), source = feed.now.source
        let charging = ports.contains(where: \.charging) || (source ?? .battery) != .battery
        return HStack(spacing: 14) {
            // No source: a Mac without a battery.
            if charging { total("bolt.fill", .good, tr("Power in"), input.isEmpty ? nil : input.reduce(0, +)) }
            else if source == nil { total("powerplug.fill", .ink2, tr("Wall outlet"), feed.now.systemWatts) }
            else { total("battery.75percent", .ink2, tr("Battery"), feed.now.systemWatts) }
            total("bolt.fill", .blue1, tr("Power out"), output)
        }
    }
    private func total(_ icon: String, _ color: Color, _ name: String, _ watts: Double?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(color)
            Text(name)
            Live(Format.watts(watts)).fontWeight(.semibold).foregroundStyle(Color.ink)
        }
        .lineLimit(1)
    }

    @ViewBuilder private func cards(_ shown: [PortReading]) -> some View {
        let across = shown.count == 4 ? 2 : min(shown.count, stacked ? 2 : 3)
        if shown.isEmpty {
            ContentUnavailableView(tr("Nothing is plugged in"), systemImage: "cable.connector", description: Text(tr("Plug something in and it shows up here.")))
                .frame(maxWidth: .infinity, minHeight: 260)
        } else {
            VStack(spacing: 14) {
                ForEach(Array(stride(from: 0, to: shown.count, by: across)), id: \.self) { start in
                    let row = shown[start..<min(start + across, shown.count)]
                    let lines = row.map { max(1, $0.devices.count) }.max() ?? 1
                    HStack(spacing: 14) {
                        ForEach(row) { port in
                            if port.used { PortCard(port: port, lines: lines, traces: feed.history.ports[port.id] ?? .init(), tick: feed.now.tick) } else { FreePort(port: port) }
                        }
                        ForEach(row.count..<across, id: \.self) { _ in Color.clear }
                    }
                    .modifier(RowHeight(least: TextSize.grow(290, by: 280) + PortCard.pitch * Double(lines), fills: shown.count <= across && !stacked, taken: TextSize.grow(271, by: 90) + Double(feed.now.airpods.count) * (AirPodsStrip.height + 14)))
                }
            }
        }
    }
}

/// Cards in a row are equally tall, so their charts line up. A single row also uses the free height of the window.
private struct RowHeight: ViewModifier {
    let least: Double, fills: Bool, taken: Double
    func body(content: Content) -> some View {
        if fills {
            content.containerRelativeFrame(.vertical) { height, _ in min(max(least, height - taken), least + 190) }
        } else {
            content.frame(height: least)
        }
    }
}

private struct PortCard: View {
    let port: PortReading, lines: Int, traces: History.PortTraces, tick: Int
    /// From one device to the next.
    static var pitch: Double { TextSize.fit(32) + 10 }

    var body: some View {
        Card(title: port.name, trailing: {
            ViewThatFits(in: .horizontal) { Text([port.link, port.spot].filter { !$0.isEmpty }.joined(separator: " · ")); Text(port.spot) }.lineLimit(1)
        }) {
            status
            VStack(alignment: .leading, spacing: 10) {
                if port.devices.isEmpty {
                    row("cable.connector", tr("Something is plugged in"), tr("It does not say what it is"))
                        .help(tr("Often a cable, or a device that only takes power."))
                }
                ForEach(port.devices) { d in
                    row(d.icon, d.name.isEmpty ? d.kindName : d.name, detail(d), depth: d.depth, read: d.read, write: d.write, battery: d.battery, charging: d.charging)
                }
            }
            .frame(height: Self.pitch * Double(lines) - 10, alignment: .top)       // the same in every card of the row
            Divider()
            // Two halves of equal height.
            if let input = port.fromCharger { power(input, traces.input, tr("Power in")) } else if let output = port.toDevice { power(output, traces.output, tr("Power out")) }
            if !port.magsafe, port.devices.isEmpty || port.devices.contains(where: { $0.kind != DEVICE_CHARGER }), let read = port.read, let write = port.write {
                data(read, write)
            } else if port.fromCharger != nil || port.toDevice != nil {
                charger
            } else {
                Text(tr("This port does not report its power or data rate.")).font(.text(12)).foregroundStyle(Color.ink2)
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
            .font(.text(12)).lineLimit(2).padding(.top, -7)
    }

    // MARK: devices

    private func detail(_ d: DeviceReading) -> String {
        if d.locked { return tr("Unlock it and tap Trust to see its battery") }
        var parts = d.name.isEmpty || d.mobile ? [] : [d.kindName]
        if !d.maker.isEmpty, !d.name.hasPrefix(d.maker), d.kind != DEVICE_CHARGER { parts.append(d.maker) }
        if d.battery == 100 { parts = [tr("Fully charged")] }
        else if let left = d.minutesToFull { parts = [tr("Full in about %@", Format.rough(left))] }
        else if d.mobile, d.battery != nil, !d.charging { parts = [tr("Not charging now")] }
        if let screen = d.screen { parts.append(screen) }
        // A video adapter only introduces itself over USB, so its link speed says nothing.
        if let link = d.link, d.kind != DEVICE_ADAPTER, d.kind != DEVICE_DISPLAY { parts.append(Format.link(link)) }
        if d.kind == DEVICE_CHARGER, let watts = port.chargerWatts, let volts = port.chargerVolts { parts.append(tr("up to %.0f W at %.0f V", watts, volts)) }
        return parts.joined(separator: " · ")
    }
    private func row(_ icon: String, _ name: String, _ detail: String, depth: Int = 0, read: Double? = nil, write: Double? = nil, battery: Int? = nil, charging: Bool = false) -> some View {
        let full = battery.map { BatteryLevel.words($0, charging: charging) }
        return HStack(spacing: 10) {
            Image(systemName: icon).font(.text(13, .medium)).foregroundStyle(Color.ink)
                .frame(width: TextSize.fit(32), height: TextSize.fit(32)).background(Color.track, in: .rect(cornerRadius: Radius.inner, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 7) {
                    Text(name).foregroundStyle(Color.ink)
                    if let battery { BatteryLevel(level: battery, charging: charging) }
                }
                .font(.text(13, .semibold))
                if !detail.isEmpty { Text(detail).font(.text(11)).foregroundStyle(Color.ink2) }
            }
            .lineLimit(1).truncationMode(.tail)
            if let read, let write {
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) { Live("↓ " + Format.rate(read)); Live("↑ " + Format.rate(write)) }
                    .font(.text(11)).foregroundStyle(Color.ink2).fixedSize()
            }
        }
        .frame(height: TextSize.fit(32))
        .padding(.leading, Double(min(depth, 3)) * 16)
        .help([name, full, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"))
        .accessibilityElement(children: .combine)
    }

    // MARK: numbers

    private func power(_ p: PortReading.Power, _ trace: [Double], _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name).font(.text(12)).foregroundStyle(Color.ink2)
                Spacer(minLength: 0)
                Live(fmt("%.1f V · %.2f A", p.volts, p.amps)).font(.text(11)).foregroundStyle(Color.ink2)
                Live(Format.watts(p.watts)).font(.text(15, .semibold)).foregroundStyle(Color.ink)
            }
            .lineLimit(1).frame(height: TextSize.fit(18))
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
            Text(name).font(.text(12)).foregroundStyle(Color.ink2)
            Spacer(minLength: 8)
            Live(value).font(.text(13, .semibold)).foregroundStyle(Color.ink)
        }
        .lineLimit(1).frame(height: TextSize.fit(18))
    }

    private func data(_ read: Double, _ write: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Legend(items: [(tr("Read"), .blue1, Format.rate(read)), (tr("Write"), .aqua3, Format.rate(write))]).frame(height: TextSize.fit(18))
                .help(tr("Read: into the Mac. Write: out of the Mac. The picture for a display travels separately and is not counted."))
            LiveChart(label: tr("Data"), traces: [Trace(id: tr("Read"), color: .blue1, values: traces.read), Trace(id: tr("Write"), color: .aqua3, values: traces.write)],
                      tick: tick, floor: 65536, format: Format.rate)
            if port.devices.contains(where: { $0.kind == DEVICE_DISPLAY }) {
                Text(tr("Not counting the picture for the display")).font(.text(11)).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.85)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// How full the battery of a device is, with a bolt while it charges.
private struct BatteryLevel: View {
    let level: Int, charging: Bool
    static func words(_ level: Int, charging: Bool) -> String { charging ? tr("Battery %d%%, charging", level) : tr("Battery %d%%", level) }

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: charging ? "bolt.fill" : "battery.\((level + 12) / 25 * 25)percent").font(.text(11)).foregroundStyle(charging ? Color.good : level <= 20 ? .critical : .ink2)
            Live("\(level)%").foregroundStyle(Color.ink)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel(Self.words(level, charging: charging))
    }
}

/// The model of AirPods, and how full each bud and the case are.
private struct AirPodsStrip: View {
    static var height: Double { TextSize.fit(60) }
    let pods: AirPodsReading

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: pods.icon).font(.text(15, .medium)).foregroundStyle(Color.ink)
                .frame(width: TextSize.fit(32), height: TextSize.fit(32)).background(Color.track, in: .rect(cornerRadius: Radius.inner, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(pods.model).font(.text(13, .semibold)).foregroundStyle(Color.ink)
                Text(status).font(.text(11)).foregroundStyle(Color.ink2).lineLimit(TextSize.current == .normal ? 1 : 2)
            }
            Spacer(minLength: 8)
            HStack(spacing: 24) {
                ForEach(pods.parts) { part in
                    VStack(alignment: .trailing, spacing: 1) {
                        BatteryLevel(level: part.level, charging: part.charging).font(.text(13, .semibold))
                        Text(name(part.id)).font(.text(11)).foregroundStyle(Color.ink2)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .opacity(pods.bluetooth ? 1 : 0.6)
        }
        .lineLimit(1).padding(.horizontal, 16)
        .frame(height: Self.height)
        .modifier(CardSurface())
        .help(tr("AirPods report their battery over Bluetooth, not over the cable. The case joins in while its lid is open with a bud inside."))
    }

    private var status: String {
        var words: [String] = []
        if pods.bluetooth { words.append(pods.cable ? tr("Connected by Bluetooth and cable") : tr("Connected by Bluetooth")) }
        else if let age = pods.age { words.append(tr("Battery as of %@ ago. Open the lid to update it", Format.duration(age))) }
        else { words.append(tr("Open the lid near this Mac to see the battery")) }
        if pods.bluetooth, pods.cable, !pods.parts.contains(where: { $0.id == .box }) { words.append(tr("Put a bud in the case and leave the lid open to see the case")) }
        else if let left = pods.minutesToFull { words.append(tr("Full in about %@", Format.rough(left))) }
        else if pods.parts.contains(where: \.charging) { words.append(tr("Charging, working out how long it takes")) }
        return words.joined(separator: " · ")
    }
    private func name(_ part: AirPodsReading.Part.Kind) -> String {
        switch part {
        case .left: tr("Left bud")
        case .right: tr("Right bud")
        case .box: tr("Case")
        case .whole: tr("Battery")
        }
    }
}

private struct FreePort: View {
    let port: PortReading
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: port.name.hasPrefix("HDMI") ? "display" : port.magsafe ? "powerplug" : "cable.connector").font(.system(size: 18)).foregroundStyle(Color.ink2).frame(height: 24)
            Text(port.name).font(.text(13, .semibold)).foregroundStyle(Color.ink)
            Text([tr("Empty"), port.link, port.spot].filter { !$0.isEmpty }.joined(separator: " · ")).font(.text(12)).foregroundStyle(Color.ink2)
        }
        .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.ink2.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [5, 5])))
        .accessibilityElement(children: .combine)
    }
}
