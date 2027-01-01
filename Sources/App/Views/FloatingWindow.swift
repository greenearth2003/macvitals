import SwiftUI

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }     // never takes the keyboard from the app in use
    override var canBecomeMain: Bool { false }
}

/// A small window that stays above other apps, on every Space.
@MainActor
final class FloatingWindow: NSObject, ObservableObject, NSWindowDelegate {
    @Published private(set) var shown = false
    @Published private(set) var expanded = UserDefaults.standard.object(forKey: "floatingExpanded") as? Bool ?? true

    static var compactSize: NSSize { NSSize(width: TextSize.fit(252), height: TextSize.fit(40)) }
    static var expandedSize: NSSize { NSSize(width: TextSize.fit(252), height: TextSize.grow(196, by: 64)) }
    var sizeChanged: (() -> Void)?
    private let model: Model
    private var panel: FloatingPanel?
    private var settling: DispatchWorkItem?
    private var goal: NSRect?       // where our own animation is taking the panel

    init(model: Model) { self.model = model }

    func toggle() { shown ? hide() : show() }

    func show() {
        let panel = panel ?? make()
        self.panel = panel
        panel.setFrame(Self.fitted(resized(panel.frame), on: panel.screen, snap: false), display: false)   // its display may be gone
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        fade(panel, to: opacity)
        shown = true
        UserDefaults.standard.set(true, forKey: "floating")
    }

    func hide() {
        guard let panel else { return }
        shown = false
        UserDefaults.standard.set(false, forKey: "floating")
        fade(panel, to: 0) { [weak self] in if self?.shown == false { panel.orderOut(nil) } }
    }

    func setExpanded(_ on: Bool) {
        guard let panel, on != expanded else { return }
        settling?.cancel()
        UserDefaults.standard.set(on, forKey: "floatingExpanded")
        withAnimation(.snappy(duration: 0.25)) { expanded = on }
        sizeChanged?()
        move(panel, to: Self.fitted(resized(goal ?? panel.frame), on: panel.screen, snap: false))
    }

    /// Takes on the size for the new text size, at once, as the text does.
    func refit() {
        guard let panel else { return }
        let frame = Self.fitted(resized(goal ?? panel.frame), on: panel.screen, snap: false)
        goal = nil
        panel.setFrame(frame, display: true)
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: frame.minX, y: frame.maxY)), forKey: "floatingTopLeft")
    }

    /// The frame at the current size, with its top edge where it was.
    private func resized(_ frame: NSRect) -> NSRect {
        let size = expanded ? Self.expandedSize : Self.compactSize
        return NSRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height)
    }

    func applyOpacity() { panel?.alphaValue = opacity }

    func openMain() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.makeKeyAndOrderFront(nil)
    }

    private var opacity: Double {
        let saved = UserDefaults.standard.double(forKey: "floatingOpacity")
        return saved > 0 ? saved : 0.95
    }

    private func make() -> FloatingPanel {
        let size = expanded ? Self.expandedSize : Self.compactSize
        let panel = FloatingPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        let host = NSHostingView(rootView: FloatingRoot().environmentObject(model.feed(.floating)).environmentObject(self).environment(\.calm, true))   // no motion on each sample: this window is often up all day
        host.sizingOptions = []
        panel.contentView = host
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var frame = NSRect(x: screen.maxX - size.width - 12, y: screen.maxY - size.height - 12, width: size.width, height: size.height)
        if let saved = UserDefaults.standard.string(forKey: "floatingTopLeft") {
            let p = NSPointFromString(saved), at = NSRect(x: p.x, y: p.y - size.height, width: size.width, height: size.height)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(at) }) { frame = at }
        }
        panel.setFrame(frame, display: false)
        panel.delegate = self
        return panel
    }

    // MARK: moving

    /// Once a drag ends, tidy the panel against a nearby screen edge and remember the place.
    func windowDidMove(_ notification: Notification) {
        guard goal == nil else { return }
        settling?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.panel else { return }
            if NSEvent.pressedMouseButtons != 0 { return self.windowDidMove(notification) }
            self.move(panel, to: Self.fitted(panel.frame, on: panel.screen, snap: true))
        }
        settling = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func move(_ panel: NSPanel, to frame: NSRect) {
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: frame.minX, y: frame.maxY)), forKey: "floatingTopLeft")
        guard frame != goal ?? panel.frame else { return }
        goal = frame
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.goal == frame else { return }   // another move took over
                self.goal = nil
                panel.setFrame(frame, display: true)
            }
        }
    }

    private func fade(_ panel: NSPanel, to alpha: Double, then: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated { then?() } }
    }

    /// Keeps the frame on its screen; with `snap`, pulls it to a 12 point margin when it is close to an edge.
    private static func fitted(_ frame: NSRect, on screen: NSScreen?, snap: Bool) -> NSRect {
        guard let area = (screen ?? NSScreen.main)?.visibleFrame else { return frame }
        var f = frame
        let margin: CGFloat = 12, near: CGFloat = snap ? 40 : 0
        if f.minX < area.minX + near { f.origin.x = area.minX + margin }
        if f.maxX > area.maxX - near { f.origin.x = area.maxX - f.width - margin }
        if f.minY < area.minY + near { f.origin.y = area.minY + margin }
        if f.maxY > area.maxY - near { f.origin.y = area.maxY - f.height - margin }
        return f
    }
}

struct FloatingCommands: Commands {
    @ObservedObject var floating: FloatingWindow
    @ObservedObject private var language = LanguageChange.shared
    var body: some Commands {
        CommandGroup(before: .windowArrangement) {
            Button(floating.shown ? tr("Hide Floating Window") : tr("Show Floating Window")) { floating.toggle() }.keyboardShortcut("f", modifiers: [.command, .shift])
        }
    }
}

private struct FloatingRoot: View {
    @EnvironmentObject private var floating: FloatingWindow
    var body: some View { FloatingContent(expanded: floating.expanded).followsPreferences().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top) }
}

struct FloatingContent: View {
    @EnvironmentObject private var feed: Feed
    @EnvironmentObject private var floating: FloatingWindow
    @Environment(\.openWindow) private var openWindow
    let expanded: Bool
    @State private var hovering = false
    private var s: Snapshot { feed.now }
    private var temp: Double? { s.sensor(T_PCPU)?.now ?? s.sensor(T_SOC)?.now }
    private var hottest: SensorReading.Level { s.thermal >= 2 ? .hot : s.thermal == 1 ? .warm : s.sensor(T_PCPU)?.level ?? .normal }

    var body: some View {
        let size = expanded ? FloatingWindow.expandedSize : FloatingWindow.compactSize
        let shape = RoundedRectangle(cornerRadius: expanded ? 16 : size.height / 2, style: .continuous)
        ZStack(alignment: .top) {
            if expanded { full.transition(.opacity) } else { pill.transition(.opacity) }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(Color.card, in: shape)
        .overlay(shape.strokeBorder(Color.hairline))
        .overlay(alignment: .topTrailing) { controls }
        .clipShape(shape)
        .onHover { over in withAnimation(.easeOut(duration: 0.15)) { hovering = over } }
        .onTapGesture(count: 2) { floating.setExpanded(!expanded) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("MacVitals floating window"))
    }

    private var pill: some View {
        HStack(spacing: 14) {
            item("thermometer.medium", Format.temp(temp), hottest)
            item("cpu", Format.percent(s.cpu))
            item("memorychip", Format.percent(s.memFraction), s.memPressure >= 4 ? .hot : .normal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func item(_ icon: String, _ text: String, _ level: SensorReading.Level = .normal) -> some View {
        HStack(spacing: 5) {
            Image(systemName: level == .normal ? icon : "flame.fill").font(.text(12)).foregroundStyle(level == .hot ? Color.critical : level == .warm ? .warning : .ink2)
            Live(text).font(.text(14, .semibold)).foregroundStyle(Color.ink)
        }
        .frame(minWidth: TextSize.fit(58))
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 6) {
                Degrees(value: temp, size: 24)
                LevelIcon(level: hottest)
                Text("CPU").font(.text(11)).foregroundStyle(Color.ink2)
            }
            LiveChart(label: tr("CPU temperature"), traces: [Trace(id: "CPU", color: .blue1, values: feed.history.cpuTemp)], tick: s.tick, top: 120, times: false) { Format.temp0($0) }
                .frame(height: 44)
            VStack(spacing: 6) {
                MeterRow(name: "CPU", value: s.cpu, text: Format.percent(s.cpu))
                MeterRow(name: tr("Memory"), value: s.memFraction, text: Format.percent(s.memFraction))
                MeterRow(name: "GPU", value: s.gpu ?? 0, text: s.gpu.map(Format.percent) ?? "–")
            }
            HStack {
                Label(Format.rate(s.netIn), systemImage: "arrow.down")
                Spacer()
                Label(Format.rate(s.netOut), systemImage: "arrow.up")
                Spacer()
                Label(Format.watts(s.systemWatts), systemImage: s.source?.icon ?? "bolt").help(s.source?.explanation ?? tr("System power"))
            }
            .labelStyle(TightLabel()).font(.text(11)).monospacedDigit().foregroundStyle(Color.ink2).lineLimit(1)
        }
        .padding(14)
    }

    private var controls: some View {
        HStack(spacing: 2) {
            control(expanded ? "chevron.up" : "chevron.down", expanded ? tr("Shrink") : tr("Expand")) { floating.setExpanded(!expanded) }
            control("macwindow", tr("Open MacVitals")) { openWindow(id: "main"); floating.openMain() }
            control("xmark", tr("Close")) { floating.hide() }
        }
        .padding(3)
        .background(Color.card, in: .capsule)
        .overlay(Capsule().strokeBorder(Color.hairline))
        .padding(6)
        .opacity(hovering ? 1 : 0)
        .accessibilityHidden(false)   // VoiceOver has no pointer to reveal them with
    }
    private func control(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.ink2).frame(width: 22, height: 20).hover(.capsule) }
            .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}

/// Name, bar, value. Shared by the menu bar panel and the floating window.
struct MeterRow: View {
    let name: String, value: Double, text: String
    var body: some View {
        HStack(spacing: 10) {
            Text(name).font(.text(12)).foregroundStyle(Color.ink2).frame(width: TextSize.fit(52), alignment: .leading)
            Meter(value: value)
            Live(text).font(.text(12, .semibold)).foregroundStyle(Color.ink).frame(width: TextSize.fit(38), alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
