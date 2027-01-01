import SwiftUI

/// The sides of this Mac with its ports where they really are, seen from outside. Click a port to choose it, Command-click to add one.
struct PortMap: View {
    let mac: String, ports: [PortReading], chosen: Set<UInt64>
    let choose: (UInt64, _ add: Bool) -> Void
    @Environment(\.stacked) private var stacked

    var body: some View {
        let shape = MacShape(name: mac, hasMagSafe: ports.contains(where: \.magsafe), hasHDMI: ports.contains { $0.name.hasPrefix("HDMI") })
        let slots = shape.slots(ports.map { ($0.name, $0.place.hasPrefix("right")) })
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 24))
        layout {
            if shape == .other { sockets(slots.left).background(alignment: .top) { Enclosure(shape: shape) } } else {
                VStack(spacing: 6) {
                    HStack(spacing: 4) { Image(systemName: "arrow.left"); Text(tr("Toward the screen")); Spacer(minLength: 8); Text(tr("Left side")) }.modifier(Caption())
                    sockets(slots.left, apart: shape == .neo).frame(maxWidth: .infinity, alignment: .leading).background(alignment: .top) { Enclosure(shape: shape) }
                }
                if !slots.right.isEmpty { VStack(spacing: 6) {
                    HStack(spacing: 4) { Text(tr("Right side")); Spacer(minLength: 8); Text(tr("Toward the screen")); Image(systemName: "arrow.right") }.modifier(Caption())
                    // From the screen outward is from right to left here.
                    sockets(slots.right.reversed()).frame(maxWidth: .infinity, alignment: .trailing).background(alignment: .top) { Enclosure(shape: shape).scaleEffect(x: -1) }
                } }
            }
        }
    }

    private struct Caption: ViewModifier {
        func body(content: Content) -> some View { content.font(.text(11)).foregroundStyle(Color.ink2).lineLimit(1) }
    }

    /// `apart`: the last one is at the front, before the speaker.
    private func sockets(_ slots: [MacShape.Slot], apart: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(slots, id: \.self) { slot in
                if apart, slot == slots.last { Spacer(minLength: 0) }
                Group {
                    switch slot {
                    case .port(let i): PortButton(port: ports[i], chosen: chosen.contains(ports[i].id)) { choose(ports[i].id, NSApp.currentEvent?.modifierFlags.contains(.command) == true) }
                    case .drawn(let socket): Drawn(socket: socket)
                    }
                }
                .frame(maxWidth: TextSize.fit(132))
            }
        }
        .padding(.leading, 20).padding(.trailing, apart ? 170 : 20)
    }

    /// A port that MacVitals measures: its socket, and below it the name and what it is doing.
    private struct PortButton: View {
        let port: PortReading, chosen: Bool, action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                VStack(spacing: 0) {
                    // The metal inside lights up while something is plugged in.
                    SocketShape(socket: .init(port.name), inside: !port.used ? .metal : port.charging ? .good : .blue1)
                        .padding(5)
                        .overlay { if chosen || hovering { RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).strokeBorder(Color.blue1.opacity(chosen ? 1 : 0.45), lineWidth: 2) } }
                        .frame(height: 28).padding(.top, 25)
                    Rectangle().fill(chosen ? Color.blue1 : .ink2.opacity(0.55)).frame(width: 1, height: 20)
                    VStack(spacing: 1) {
                        Text(port.name).font(.text(13, .semibold)).foregroundStyle(Color.ink)
                        HStack(spacing: 3) {
                            if let icon = state.icon { Image(systemName: icon).foregroundStyle(state.color) }
                            Text(state.text).monospacedDigit().foregroundStyle(Color.ink2)
                        }
                        .font(.text(11))
                    }
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.blue1.opacity(chosen ? 0.14 : hovering ? 0.06 : 0), in: .rect(cornerRadius: Radius.inner, style: .continuous))
                }
                .frame(maxWidth: .infinity).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(about)
            .accessibilityLabel(about + ", " + state.text)
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }

        private var about: String { [port.name, port.link, port.spot].filter { !$0.isEmpty }.joined(separator: ", ") }
        private var state: (text: String, icon: String?, color: Color) {
            if port.wet { return (tr("Liquid!"), "drop.triangle.fill", .critical) }
            if port.waiting { return (tr("Needs permission"), "hand.raised.fill", .warning) }
            if let watts = port.fromCharger?.watts { return (tr("%@ in", Format.watts(watts)), "bolt.fill", .good) }
            if let watts = port.toDevice?.watts, watts > 0.05 { return (tr("%@ out", Format.watts(watts)), "bolt.fill", .blue1) }
            return port.used ? (tr("Connected"), "checkmark.circle.fill", .good) : (tr("Empty"), nil, .ink2)
        }
    }

    /// A socket that is only there to make the drawing complete.
    private struct Drawn: View {
        let socket: MacShape.Socket
        var body: some View {
            VStack(spacing: 0) {
                SocketShape(socket: socket, inside: .metal).padding(5).frame(height: 28).padding(.top, 25)
                Rectangle().fill(Color.ink2.opacity(0.3)).frame(width: 1, height: 20)
                VStack(spacing: 1) {
                    Text(socket == .headphones ? tr("Headphones") : socket == .card ? tr("SD card") : "HDMI").font(.text(13))
                    Text(tr("not measured")).font(.text(11)).opacity(0.75)
                }
                .foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.8).padding(.vertical, 5)
            }
            .frame(maxWidth: .infinity).contentShape(.rect)
            .help(tr("MacVitals does not measure this one."))
            .accessibilityElement(children: .combine)
        }
    }

    private struct SocketShape: View {
        let socket: MacShape.Socket, inside: Color
        var body: some View {
            switch socket {
            case .magsafe:
                Capsule().fill(Color.socket.opacity(0.35)).frame(width: 58, height: 15).overlay {
                    HStack(spacing: 5) { ForEach(0..<5, id: \.self) { _ in Circle().fill(inside).frame(width: 3.5, height: 3.5) } }
                        .padding(.horizontal, 6).padding(.vertical, 2.5).background(Color.socket, in: .capsule)
                }
            case .usbC: Capsule().fill(Color.socket).frame(width: 32, height: 12).overlay { Capsule().fill(inside).frame(width: 20, height: 3.5) }
            case .hdmi:
                UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 2).fill(Color.socket).frame(width: 38, height: 14)
                    .overlay { Capsule().fill(inside).frame(width: 24, height: 3.5) }
            case .usbA:
                RoundedRectangle(cornerRadius: 2).fill(Color.socket).frame(width: 34, height: 15)
                    .overlay(alignment: .top) { Rectangle().fill(inside).frame(width: 26, height: 5).padding(.top, 2.5) }
            case .headphones: Circle().fill(Color.socket).frame(width: 14, height: 14).overlay { Circle().strokeBorder(inside, lineWidth: 1.5) }
            case .card, .unknown: Capsule().fill(Color.socket).frame(width: 54, height: 8).overlay { Capsule().fill(inside).frame(width: 40, height: 2) }
            }
        }
    }

    /// A closed MacBook seen from its left side: lid, base and foot. It fades out away from the screen, but a MacBook Neo is
    /// drawn as a whole. Other Macs get a plain panel.
    private struct Enclosure: View, Equatable {
        let shape: MacShape

        var body: some View {
            let metal = LinearGradient(colors: [.metalLight, .metal, .metalDark], startPoint: .top, endPoint: .bottom)
            let whole = shape == .neo
            if shape == .other {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(metal).frame(height: 62)
            } else {
                VStack(spacing: 0) {
                    UnevenRoundedRectangle(topLeadingRadius: whole ? 13 : 8, bottomLeadingRadius: 2, bottomTrailingRadius: whole ? 2 : 0, topTrailingRadius: whole ? 13 : 0)
                        .fill(metal).frame(height: shape == .pro ? 14 : 16)
                    Rectangle().fill(Color.socket).frame(height: 2).padding(.leading, 3).padding(.trailing, whole ? 3 : 0)
                    Base(corner: shape == .pro ? 13 : whole ? 15 : 19, rise: shape == .airM1 ? 26 : 0, whole: whole).fill(metal).frame(height: shape == .pro ? 48 : 44)
                        .overlay(alignment: .topTrailing) { if whole { Capsule().fill(Color.socket.opacity(0.45)).frame(width: 120, height: 5).padding(.trailing, 44).padding(.top, 18.5) } }
                    HStack { foot; Spacer(minLength: 0); if whole { foot } }.padding(.horizontal, whole ? 64 : 36)
                }
                .mask(LinearGradient(stops: [.init(color: .black, location: whole ? 1 : 0.72), .init(color: whole ? .black : .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
            }
        }

        @ViewBuilder private var foot: some View {
            switch shape {
            case .neo: UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9).fill(Color.metalDark).frame(width: 92, height: 9)
            case .pro: UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6).fill(Color.socket).frame(width: 82, height: 6)
            default: UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4).fill(Color.socket).frame(width: 78, height: 4)
            }
        }
    }

    /// The lower half: round below the hinge. The MacBook Air M1 gets thinner toward the front.
    private struct Base: Shape {
        let corner: CGFloat, rise: CGFloat, whole: Bool
        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: r.minX, y: r.minY))
                p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                if whole {
                    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - corner))
                    p.addQuadCurve(to: CGPoint(x: r.maxX - corner, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
                } else {
                    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - rise))
                    p.addLine(to: CGPoint(x: r.minX + r.width * 0.3, y: r.maxY))
                }
                p.addLine(to: CGPoint(x: r.minX + corner, y: r.maxY))
                p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - corner), control: CGPoint(x: r.minX, y: r.maxY))
                p.closeSubpath()
            }
        }
    }
}
