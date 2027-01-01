import SwiftUI

struct MainView: View {
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var pages: Pages
    @EnvironmentObject private var floating: FloatingWindow
    @EnvironmentObject private var alerts: HeatAlerts
    @EnvironmentObject private var guide: Guide
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Look.key) private var look = Look.system
    @AppStorage(HeatAlerts.key) private var warn = true

    var body: some View {
        VStack(spacing: 0) {
            header
            if !model.mainOpen {
                Spacer()
            } else if model.supported {
                ZStack {
                    ForEach(Pages.Section.allCases.filter(pages.built.contains)) { section in
                        Page(section: section, shown: section == pages.current).environmentObject(pages.feed(section))
                    }
                }
                .overlay { Veil(shown: pages.current) }
            } else {
                ContentUnavailableView(tr("This Mac is not supported"), systemImage: "cpu", description: Text(tr("MacVitals needs Apple Silicon."))).frame(maxHeight: .infinity)
            }
        }
        .ignoresSafeArea(edges: .top)
        .readsStacked()
        .background(Color.page)
        .overlayPreferenceValue(GuideTargets.self) { targets in
            if let step = guide.step { GuideView(step: step, targets: targets).environmentObject(pages.feed(.overview)).ignoresSafeArea() }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(model.chip).font(.text(15, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Uptime().environmentObject(pages.feed(pages.current))
            }
            .padding(.leading, 64)   // beside the window buttons
            .frame(minWidth: 184, maxWidth: .infinity, alignment: .leading)     // both sides alike, so the tabs stay in the middle
            ViewThatFits(in: .horizontal) {
                SectionPicker(icons: true)
                SectionPicker(icons: false)
                if TextSize.current == .largest { SectionPicker(icons: false, size: 16) }
                if TextSize.current != .normal { SectionPicker(icons: false, size: 13) }
            }
            .layoutPriority(1)
            HStack(spacing: 2) {
                if warn, alerts.blocked {
                    Button { HeatAlerts.openSystemSettings() } label: { Image(systemName: "bell.slash").foregroundStyle(Color.critical).modifier(HeaderIcon()) }
                        .help(tr("macOS blocks heat alerts from MacVitals. Click, then allow notifications."))
                        .accessibilityLabel(tr("Heat alerts are blocked. Open System Settings"))
                }
                Button { floating.toggle() } label: { Image(systemName: floating.shown ? "pip.fill" : "pip").modifier(HeaderIcon()) }
                    .help(floating.shown ? tr("Hide the floating window (⇧⌘F)") : tr("Keep the key numbers in a small window above other apps (⇧⌘F)"))
                    .accessibilityLabel(tr("Floating window")).guide(.floating)
                Button {
                    Language.other.apply()
                    model.updateMenuTitle()
                } label: {
                    Text(verbatim: Language.other.badge).font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 18)
                        .overlay(RoundedRectangle(cornerRadius: Radius.small, style: .continuous).strokeBorder(lineWidth: 1.3)).modifier(HeaderIcon())
                }
                .help(Language.other.invitation).accessibilityLabel(Language.other.invitation)
                Button {
                    look = scheme == .dark ? .light : .dark
                    look.apply()
                } label: { Image(systemName: scheme == .dark ? "sun.max" : "moon").modifier(HeaderIcon()) }
                    .help(scheme == .dark ? tr("Switch to light. Settings can follow macOS again.") : tr("Switch to dark. Settings can follow macOS again."))
                    .accessibilityLabel(scheme == .dark ? tr("Switch to light") : tr("Switch to dark"))
                SettingsLink { Image(systemName: "gearshape").modifier(HeaderIcon()) }.help(tr("Settings")).accessibilityLabel(tr("Settings")).guide(.settings)
            }
            .font(.system(size: 16)).foregroundStyle(Color.ink2).buttonStyle(.plain).padding(.trailing, -8)     // the last icon ends where the cards do
            .frame(minWidth: 184, maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 20).padding(.top, 9).padding(.bottom, 11)
        .ignoresSafeArea(edges: .top)
    }
}

private struct HeaderIcon: ViewModifier {
    func body(content: Content) -> some View { content.frame(width: 34, height: 28).hover(.rect(cornerRadius: Radius.inner, style: .continuous)) }
}

private struct Uptime: View {
    @EnvironmentObject private var feed: Feed
    var body: some View {
        if feed.now.ready {
            Text(tr("Up %@", Format.duration(Int(Date().timeIntervalSince(feed.now.boot) / 60)))).font(.text(11)).monospacedDigit().foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.8 / TextSize.scale)
        }
    }
}

private struct Page: View {
    @EnvironmentObject private var guide: Guide
    let section: Pages.Section, shown: Bool

    var body: some View {
        ScrollViewReader { scroll in
            Group {
                if section == .processes { content } else { ScrollView { content } }    // the list of processes scrolls by itself
            }
            .onChange(of: shown ? guide.step : nil) { _, step in
                // What the guide points at has to be in sight.
                switch (step, section) {
                case (.battery, .battery): DispatchQueue.main.async { scroll.scrollTo(GuideTarget.forecast, anchor: .center) }
                case (.heat, .overview): DispatchQueue.main.async { scroll.scrollTo(GuideTarget.heat, anchor: .bottom) }
                case (.ports, .ports): DispatchQueue.main.async { scroll.scrollTo(section, anchor: .top) }
                default: break
                }
            }
        }
        .opacity(shown ? 1 : 0)
        .disabled(!shown).allowsHitTesting(shown).accessibilityHidden(!shown)     // disabled: nor reached with the keyboard
    }

    private var content: some View { Content(section: section).id(section).padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 4) }

    /// Apart from the page, so that showing and hiding does not rebuild it.
    private struct Content: View {
        let section: Pages.Section
        var body: some View {
            switch section {
            case .overview: OverviewView()
            case .compute: ComputeView()
            case .storage: StorageView()
            case .battery: BatteryView()
            case .ports: PortsView()
            case .processes: ProcessesView()
            }
        }
    }
}

/// Tabs with a mark that slides to the selected section. In a narrow window they do without their icons, and then without the larger text.
private struct SectionPicker: View {
    @EnvironmentObject private var pages: Pages
    let icons: Bool
    var size = TextSize.fit(13)

    private struct Chosen: PreferenceKey {
        static let defaultValue: Anchor<CGRect>? = nil
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Pages.Section.allCases) { section in
                let chosen = section == pages.current
                Button {
                    pages.open(section)
                } label: {
                    HStack(spacing: 7) {
                        if icons { Image(systemName: section.icon) }
                        Text(section.title)
                    }
                        .font(.system(size: size, weight: .medium))
                        .foregroundStyle(chosen ? Color.ink : .ink2)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .hover(.rect(cornerRadius: Radius.inner, style: .continuous), on: !chosen)
                }
                .buttonStyle(.plain)
                .onHover { inside in if inside { pages.prepare(section) } else if pages.next == section { pages.prepare(nil) } }
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .anchorPreference(key: Chosen.self, value: .bounds) { chosen ? $0 : nil }
                .guide(.tab(section))
            }
        }
        .backgroundPreferenceValue(Chosen.self) { chosen in
            GeometryReader { geo in if let chosen { Pill(frame: geo[chosen]) } }
        }
    }
}

/// The pages in the View menu, with Command-1 to 6.
struct PageCommands: Commands {
    let pages: Pages
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var language = LanguageChange.shared
    var body: some Commands {
        CommandGroup(before: .toolbar) {
            ForEach(Array(Pages.Section.allCases.enumerated()), id: \.element) { i, section in
                Button(section.title) {
                    openWindow(id: "main")
                    pages.open(section)
                }
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
            }
        }
    }
}
