import SwiftUI

struct MainView: View {
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var feed: Feed
    @EnvironmentObject private var floating: FloatingWindow
    @EnvironmentObject private var alerts: HeatAlerts
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Look.key) private var look = Look.system
    @AppStorage(HeatAlerts.key) private var warn = true

    var body: some View {
        VStack(spacing: 0) {
            header
            if !model.mainOpen {
                Spacer()
            } else if model.supported {
                ScrollView {
                    Group {
                        switch model.section {
                        case .overview: OverviewView()
                        case .battery: BatteryView()
                        case .processes: ProcessesView()
                        }
                    }
                    .padding(.horizontal, 20).padding(.bottom, 20).padding(.top, 4)
                    .transition(.opacity)
                }
                .id(model.section)
            } else {
                ContentUnavailableView("This Mac is not supported", systemImage: "cpu", description: Text("MacVitals needs Apple Silicon.")).frame(maxHeight: .infinity)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.page)
    }

    private var header: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(model.chip).font(.system(size: 15, weight: .semibold))
                if feed.now.ready {
                    Text("Up \(Format.duration(Int(Date().timeIntervalSince(feed.now.boot) / 60)))").font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.ink2)
                }
            }
            .padding(.leading, 64)   // beside the window buttons
            .frame(width: 230, alignment: .leading)
            Spacer()
            SectionPicker(selection: $model.section)
            Spacer()
            HStack(spacing: 14) {
                if warn, alerts.blocked {
                    Button { HeatAlerts.openSystemSettings() } label: { Image(systemName: "bell.slash").font(.system(size: 14)).foregroundStyle(Color.critical) }
                        .help("macOS blocks heat alerts from MacVitals. Click, then allow notifications.")
                        .accessibilityLabel("Heat alerts are blocked. Open System Settings")
                }
                Button { floating.toggle() } label: { Image(systemName: floating.shown ? "pip.fill" : "pip").font(.system(size: 14)) }
                    .help(floating.shown ? "Hide the floating window (⇧⌘F)" : "Keep the key numbers in a small window above other apps (⇧⌘F)")
                    .accessibilityLabel("Floating window")
                Button {
                    look = scheme == .dark ? .light : .dark
                    look.apply()
                } label: { Image(systemName: scheme == .dark ? "sun.max" : "moon").font(.system(size: 14)) }
                    .help(scheme == .dark ? "Switch to light. Settings can follow macOS again." : "Switch to dark. Settings can follow macOS again.")
                    .accessibilityLabel(scheme == .dark ? "Switch to light" : "Switch to dark")
                SettingsLink { Image(systemName: "gearshape").font(.system(size: 14)) }.help("Settings").accessibilityLabel("Settings")
            }
            .buttonStyle(.borderless)
            .frame(width: 230, alignment: .trailing)
        }
        .padding(.horizontal, 20).padding(.top, 9).padding(.bottom, 11)
        .ignoresSafeArea(edges: .top)
    }
}

/// Tabs with a pill that slides to the selected section. Command-1 to 3 switch too.
struct SectionPicker: View {
    @Environment(\.calm) private var still
    @Binding var selection: Model.Section
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(Model.Section.allCases.enumerated()), id: \.element) { i, section in
                let chosen = section == selection
                Button {
                    withAnimation(still ? nil : .page) { selection = section }
                } label: {
                    Label(section.rawValue, systemImage: section.icon)
                        .font(.system(size: 13, weight: chosen ? .semibold : .medium))
                        .foregroundStyle(chosen ? Color.ink : .ink2)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background {
                            if chosen {
                                Capsule().fill(Color.card).shadow(color: .black.opacity(0.12), radius: 3, y: 1).matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.track, in: .capsule)
    }
}
