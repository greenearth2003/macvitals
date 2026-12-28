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
        .background(Color.page)
        .overlayPreferenceValue(GuideTargets.self) { targets in
            if let step = guide.step { GuideView(step: step, targets: targets).environmentObject(pages.feed(.overview)).ignoresSafeArea() }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(model.chip).font(.system(size: 15, weight: .semibold))
                Uptime().environmentObject(pages.feed(pages.current))
            }
            .padding(.leading, 64)   // beside the window buttons
            .frame(width: 200, alignment: .leading)
            Spacer()
            SectionPicker()
            Spacer()
            HStack(spacing: 14) {
                if warn, alerts.blocked {
                    Button { HeatAlerts.openSystemSettings() } label: { Image(systemName: "bell.slash").font(.system(size: 14)).foregroundStyle(Color.critical) }
                        .help(tr("macOS blocks heat alerts from MacVitals. Click, then allow notifications."))
                        .accessibilityLabel(tr("Heat alerts are blocked. Open System Settings"))
                }
                Button { floating.toggle() } label: { Image(systemName: floating.shown ? "pip.fill" : "pip").font(.system(size: 14)) }
                    .help(floating.shown ? tr("Hide the floating window (⇧⌘F)") : tr("Keep the key numbers in a small window above other apps (⇧⌘F)"))
                    .accessibilityLabel(tr("Floating window")).guide(.floating)
                Button {
                    Language.other.apply()
                    model.updateMenuTitle()
                } label: {
                    Text(verbatim: Language.other.badge).font(.system(size: 10, weight: .bold, design: .rounded))
                        .frame(width: 23, height: 16)
                        .overlay(RoundedRectangle(cornerRadius: 4.5, style: .continuous).strokeBorder(lineWidth: 1.3))
                }
                .help(Language.other.invitation).accessibilityLabel(Language.other.invitation)
                Button {
                    look = scheme == .dark ? .light : .dark
                    look.apply()
                } label: { Image(systemName: scheme == .dark ? "sun.max" : "moon").font(.system(size: 14)) }
                    .help(scheme == .dark ? tr("Switch to light. Settings can follow macOS again.") : tr("Switch to dark. Settings can follow macOS again."))
                    .accessibilityLabel(scheme == .dark ? tr("Switch to light") : tr("Switch to dark"))
                SettingsLink { Image(systemName: "gearshape").font(.system(size: 14)) }.help(tr("Settings")).accessibilityLabel(tr("Settings")).guide(.settings)
            }
            .buttonStyle(.borderless)
            .frame(width: 200, alignment: .trailing)
        }
        .padding(.horizontal, 20).padding(.top, 9).padding(.bottom, 11)
        .ignoresSafeArea(edges: .top)
    }
}

private struct Uptime: View {
    @EnvironmentObject private var feed: Feed
    var body: some View {
        if feed.now.ready {
            Text(tr("Up %@", Format.duration(Int(Date().timeIntervalSince(feed.now.boot) / 60)))).font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.ink2)
        }
    }
}

private struct Page: View {
    @EnvironmentObject private var guide: Guide
    let section: Pages.Section, shown: Bool

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView { Content(section: section).id(section).padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 4) }
                .onChange(of: shown ? guide.step : nil) { _, step in
                    // What the guide points at has to be in sight.
                    switch (step, section) {
                    case (.battery, .battery): DispatchQueue.main.async { scroll.scrollTo(GuideTarget.forecast, anchor: .center) }
                    case (.heat, .overview), (.ports, .ports): DispatchQueue.main.async { scroll.scrollTo(section, anchor: .top) }
                    default: break
                    }
                }
        }
        .opacity(shown ? 1 : 0)
        .disabled(!shown).allowsHitTesting(shown).accessibilityHidden(!shown)     // disabled: nor reached with the keyboard
    }

    /// Apart from the page, so that showing and hiding does not rebuild it.
    private struct Content: View {
        let section: Pages.Section
        var body: some View {
            switch section {
            case .overview: OverviewView()
            case .battery: BatteryView()
            case .ports: PortsView()
            case .processes: ProcessesView()
            }
        }
    }
}

/// Tabs with a pill that slides to the selected section. Command-1 to 4 switch too.
private struct SectionPicker: View {
    @EnvironmentObject private var pages: Pages

    private struct Chosen: PreferenceKey {
        static let defaultValue: Anchor<CGRect>? = nil
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(Pages.Section.allCases.enumerated()), id: \.element) { i, section in
                let chosen = section == pages.current
                Button {
                    pages.open(section)
                } label: {
                    Label(section.title, systemImage: section.icon)
                        .font(.system(size: 13, weight: chosen ? .semibold : .medium))
                        .foregroundStyle(chosen ? Color.ink : .ink2)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 13).padding(.vertical, 7)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .onHover { inside in if inside { pages.prepare(section) } else if pages.next == section { pages.prepare(nil) } }
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .anchorPreference(key: Chosen.self, value: .bounds) { chosen ? $0 : nil }
                .guide(.tab(section))
            }
        }
        .padding(3)
        .backgroundPreferenceValue(Chosen.self) { chosen in
            GeometryReader { geo in if let chosen { Pill(frame: geo[chosen]) } }
        }
        .background(Color.track, in: .capsule)
    }
}
