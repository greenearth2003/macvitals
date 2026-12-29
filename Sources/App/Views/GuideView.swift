import SwiftUI

/// Dims the window except for the part being explained, which stays clickable, and puts a card next to it.
struct GuideView: View {
    @EnvironmentObject private var guide: Guide
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var pages: Pages
    @EnvironmentObject private var feed: Feed
    @EnvironmentObject private var floating: FloatingWindow
    @EnvironmentObject private var alerts: HeatAlerts
    @Environment(\.calm) private var still
    @AppStorage(HeatAlerts.key) private var warn = true
    let step: Guide.Step
    let targets: [GuideTarget: Anchor<CGRect>]

    /// Whether the user has done what this step asks for.
    private var done: Bool {
        switch step {
        case .battery: pages.current == .battery
        case .ports: pages.current == .ports
        case .apps: pages.current == .processes
        case .floating: floating.shown
        default: true
        }
    }
    private var target: GuideTarget? {
        switch step {
        case .welcome, .finish: nil
        case .heat: .heat
        case .battery: done ? .forecast : .tab(.battery)
        case .ports: done ? .ports : .tab(.ports)
        case .apps: done ? .apps : .tab(.processes)
        case .floating: .floating
        case .alerts: .settings
        }
    }

    var body: some View {
        GeometryReader { geo in
            let window = CGRect(origin: .zero, size: geo.size)
            let spot = target.flatMap { targets[$0] }.map { geo[$0].insetBy(dx: -6, dy: -6).intersection(window) }.flatMap { $0.isNull || $0.isEmpty ? nil : $0 }
            let hole = Spotlight(rect: spot ?? CGRect(x: window.midX, y: window.midY, width: 0, height: 0))
            ZStack(alignment: .topLeading) {
                hole.fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
                    .contentShape(hole, eoFill: true)
                    .onTapGesture {}       // keeps clicks from the rest of the window
                    .accessibilityHidden(true)
                if let spot {
                    RoundedRectangle(cornerRadius: Spotlight.radius(spot), style: .circular).strokeBorder(Color.blue1, lineWidth: 2)
                        .frame(width: spot.width, height: spot.height).offset(x: spot.minX, y: spot.minY).allowsHitTesting(false)
                }
                Beside(spot: spot) { card }
            }
            .animation(still ? nil : .spring(duration: 0.45, bounce: 0.12), value: spot)
        }
        .onAppear(perform: prepare)
        .onChange(of: step, prepare)
        .transition(.opacity)
    }

    private func prepare() {
        guard step == .heat else { return }
        UserDefaults.standard.set(OverviewView.Metric.heat.rawValue, forKey: OverviewView.Metric.key)
        pages.open(.overview)
    }
    private func doIt() {
        switch step {
        case .battery: pages.open(.battery)
        case .ports: pages.open(.ports)
        case .apps: pages.open(.processes)
        case .floating: floating.show()
        default: break
        }
    }

    // MARK: card

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if step == .welcome { Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44) }
                if done, [.battery, .ports, .apps, .floating].contains(step) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.good).transition(.scale.combined(with: .opacity)) }
                Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
            }
            Text(text).font(.system(size: 13)).foregroundStyle(Color.ink2).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            extra
            HStack(spacing: 8) {
                ViewThatFits(in: .horizontal) { dots; Color.clear.frame(width: 0, height: 6) }
                Spacer(minLength: 0)
                if step != .finish { Button { guide.close() } label: { Text(tr("Skip")).hoverWords() }.keyboardShortcut(.cancelAction).buttonStyle(.plain).foregroundStyle(Color.ink2).padding(.trailing, 8) }
                if step != .welcome { Button(tr("Back")) { guide.back() } }
                Button(step == .welcome ? tr("Show me around") : step == .finish ? tr("Start using it") : done ? tr("Next") : tr("Do it for me")) { done ? guide.next() : doIt() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(.blue1)
            }
            .controlSize(.regular).padding(.top, 2)
            .accessibilityElement(children: .contain)
        }
        .padding(18)
        .background(Color.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.hairline))
        .shadow(color: .black.opacity(0.28), radius: 24, y: 8)
        .animation(still ? nil : .easeOut(duration: 0.2), value: done)
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
    }

    private var dots: some View {
        HStack(spacing: 5) {
            ForEach(guide.steps, id: \.self) { s in
                Capsule().fill(s == step ? Color.blue1 : .ink2.opacity(0.3)).frame(width: s == step ? 16 : 6, height: 6)
            }
        }
        .padding(.trailing, 4)
        .accessibilityElement().accessibilityLabel(tr("Step %d of %d", (guide.steps.firstIndex(of: step) ?? 0) + 1, guide.steps.count))
    }

    private var title: String {
        switch step {
        case .welcome: tr("Welcome to MacVitals")
        case .heat: tr("How hot is your Mac?")
        case .battery: done ? tr("How fast will the battery wear out?") : tr("Click Battery")
        case .ports: done ? tr("What goes through each port") : tr("Now click Ports")
        case .apps: done ? tr("When your Mac is slow or hot") : tr("Now click Processes")
        case .floating: done ? tr("There it is") : tr("Try the floating window")
        case .alerts: tr("Get a warning when it is too hot")
        case .finish: tr("You are all set")
        }
    }
    private var text: String {
        switch step {
        case .welcome: tr("A one-minute tour of the important parts. Choose your language and temperature unit first.")
        case .heat: tr("Each bar shows how close a part is to its own limit. The fuller the bar, the closer. Right now the hottest point is %@. Later, click any of the numbers above to see its details.", Format.temp0(feed.now.sensor(T_HOT)?.now ?? feed.now.sensor(T_SOC)?.now ?? 0))
        case .battery where done && targets[.forecast] == nil: tr("A forecast appears here once your battery has aged enough to measure. A new battery needs a few months.")
        case .battery: done ? tr("Drag the slider below the chart: a cooler battery lasts longer. The estimate improves if you correct the date under “In use since”.") : tr("This page shows how much capacity is left and what used it up.")
        case .ports: done ? tr("Click a port to see what is plugged in, the power through it, and how fast it reads and writes. Hold ⌘ and click to see several.") : tr("This page is about everything you plug into your Mac.")
        case .apps: done ? tr("These open apps take the most, and a blue button marks what would help. “Run light” moves an app to the efficiency cores while you use other apps, and gives it full speed when it needs it. “Reopen” and “Quit” give memory back. MacVitals always asks first. The question mark at the top right explains more.") : tr("This page shows what keeps your Mac busy, and what you can do about it.")
        case .floating: done ? tr("It stays above your other apps. Drag it anywhere, double-click it to shrink it, and click this button again to hide it.") : tr("This button opens a small window with the key numbers. Click it.")
        case .alerts: tr("MacVitals can notify you when the CPU passes %@ or the battery %@. You can change both limits in Settings, behind this button.", Format.temp0(HeatAlerts.cpuLimit.value), Format.temp0(HeatAlerts.batteryLimit.value))
        case .finish: tr("Close this window whenever you like: MacVitals stays in the menu bar and uses even less of your Mac. New versions are under “Check for Updates…” in Settings. To see this tour again, open the Help menu.")
        }
    }

    @ViewBuilder private var extra: some View {
        switch step {
        case .welcome:
            HStack(spacing: 12) {
                Picker(tr("Language"), selection: Binding(get: { Language.isVietnamese ? Language.vi : .en }, set: { $0.apply(); model.updateMenuTitle() })) {
                    Text(verbatim: "English").tag(Language.en)
                    Text(verbatim: "Tiếng Việt").tag(Language.vi)
                }
                Picker(tr("Temperature unit"), selection: Binding(get: { TemperatureUnit.current }, set: { $0.apply(); model.updateMenuTitle() })) {
                    ForEach(TemperatureUnit.allCases, id: \.self) { Text(verbatim: $0.symbol).tag($0) }
                }
                .frame(width: 100)
            }
            .pickerStyle(.segmented).labelsHidden()
        case .alerts:
            if warn, alerts.allowed == true {
                Label { Text(tr("Alerts are on")) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.good) }.font(.system(size: 13, weight: .medium))
            } else if alerts.blocked {
                Button(tr("Open System Settings")) { HeatAlerts.openSystemSettings() }
                Text(tr("macOS is not showing notifications from MacVitals.")).font(.system(size: 11)).foregroundStyle(Color.critical)
            } else {
                Button(tr("Allow notifications")) {
                    warn = true
                    model.updateDemand()
                    alerts.askPermission()
                }
            }
        case .finish: LoginToggle().toggleStyle(.checkbox)
        default: EmptyView()
        }
    }
}

/// The window with a rounded hole in it.
private struct Spotlight: Shape {
    var rect: CGRect
    /// Six points around a card, or around something small such as a tab.
    static func radius(_ r: CGRect) -> CGFloat { min((r.height > 60 ? Radius.card : Radius.inner) + 6, min(r.width, r.height) / 2) }
    var animatableData: CGRect.AnimatableData {
        get { rect.animatableData }
        set { rect.animatableData = newValue }
    }
    func path(in bounds: CGRect) -> Path {
        var p = Path(bounds)
        if rect.width > 0 { p.addRoundedRect(in: rect, cornerSize: CGSize(width: Self.radius(rect), height: Self.radius(rect)), style: .circular) }
        return p
    }
}

/// Places the card where it does not cover the spot: below, above, or at a side. In the middle if there is no spot.
private struct Beside: Layout {
    let spot: CGRect?
    private let gap = 14.0, edge = 16.0, width = 380.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var size = subviews[0].sizeThatFits(.init(width: width, height: nil))
        var at = CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        if let spot = spot?.offsetBy(dx: bounds.minX, dy: bounds.minY) {
            at.x = spot.midX - size.width / 2
            if spot.maxY + gap + size.height <= bounds.maxY - edge { at.y = spot.maxY + gap }
            else if spot.minY - gap - size.height >= bounds.minY + edge { at.y = spot.minY - gap - size.height }
            else {
                let left = spot.minX - gap - edge - bounds.minX, right = bounds.maxX - edge - gap - spot.maxX
                size = subviews[0].sizeThatFits(.init(width: min(width, max(280, left, right)), height: nil))
                at.y = spot.midY - size.height / 2
                at.x = right >= min(left, width) ? spot.maxX + gap : spot.minX - gap - size.width
            }
        }
        at.x = min(max(at.x, bounds.minX + edge), max(bounds.minX + edge, bounds.maxX - edge - size.width))
        at.y = min(max(at.y, bounds.minY + edge), max(bounds.minY + edge, bounds.maxY - edge - size.height))
        subviews[0].place(at: at, proposal: .init(size))
    }
}

/// "Show the Guide" in the Help menu.
struct GuideCommands: Commands {
    let guide: Guide
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var language = LanguageChange.shared
    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button(tr("Show the Guide")) {
                openWindow(id: "main")
                guide.open()
            }
        }
    }
}
