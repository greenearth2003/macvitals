import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var floating: FloatingWindow
    @EnvironmentObject private var alerts: HeatAlerts
    @AppStorage(HeatAlerts.key) private var warn = true
    @AppStorage("floatingOpacity") private var opacity = 0.95
    @AppStorage(Look.key) private var look = Look.system
    @AppStorage(Language.key) private var language = Language.system
    @AppStorage(TemperatureUnit.key) private var unit = TemperatureUnit.celsius
    @AppStorage(TextSize.key) private var textSize = TextSize.normal
    @AppStorage("menuBar") private var menuBar = "both"
    @AppStorage("interval") private var interval = 2.0

    var body: some View {
        Form {
            Section { UpdateRow() }
            Picker(tr("Language"), selection: Binding(get: { language }, set: { $0.apply(); model.updateMenuTitle() })) {
                Text(tr("Same as macOS")).tag(Language.system)
                Text(verbatim: "English").tag(Language.en)
                Text(verbatim: "Tiếng Việt").tag(Language.vi)
            }
            Picker(tr("Temperature unit"), selection: Binding(get: { unit }, set: { $0.apply(); model.updateMenuTitle() })) {
                Text(tr("Celsius (°C)")).tag(TemperatureUnit.celsius)
                Text(tr("Fahrenheit (°F)")).tag(TemperatureUnit.fahrenheit)
            }
            Picker(tr("Appearance"), selection: $look) {
                Text(tr("Same as macOS")).tag(Look.system)
                Text(tr("Light")).tag(Look.light)
                Text(tr("Dark")).tag(Look.dark)
            }
            .onChange(of: look) { look.apply() }
            Picker(selection: Binding(get: { textSize }, set: { $0.apply(); floating.refit() })) {
                ForEach(TextSize.allCases, id: \.self) { Text(verbatim: "\($0.rawValue)%").tag($0) }
            } label: {
                Text(tr("Text size"))
                Text(tr("Enlarges the small text. Large numbers stay as they are."))
            }
            Picker(tr("Menu bar shows"), selection: $menuBar) {
                Text(tr("Temperature and CPU")).tag("both")
                Text(tr("Temperature")).tag("temp")
                Text("CPU").tag("cpu")
                Text(tr("Icon only")).tag("icon")
            }
            .onChange(of: menuBar) { model.updateDemand(); model.updateMenuTitle() }
            Picker(tr("Update every"), selection: $interval) {
                Text(tr("1 second")).tag(1.0)
                Text(tr("2 seconds")).tag(2.0)
                Text(tr("5 seconds")).tag(5.0)
            }
            .onChange(of: interval) { model.updateDemand() }
            Text(tr("With only the menu bar showing, MacVitals updates every 5 seconds and measures just what is shown there."))
                .font(.text(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle(tr("Floating window"), isOn: Binding(get: { floating.shown }, set: { $0 ? floating.show() : floating.hide() }))
            Slider(value: $opacity, in: 0.4...1) { Text(tr("Floating window opacity")) }.onChange(of: opacity) { floating.applyOpacity() }
            Toggle(isOn: $warn) {
                Text(tr("Notify me about heat"))
                Text(tr("When the CPU or the battery stays above its limit for 10 seconds"))
            }
            .onChange(of: warn) {
                model.updateDemand()
                if warn { alerts.askPermission() }
            }
            if warn {
                LimitSlider(title: tr("CPU limit"), limit: HeatAlerts.cpuLimit)
                LimitSlider(title: tr("Battery limit"), limit: HeatAlerts.batteryLimit)
            }
            if warn, alerts.blocked {
                HStack {
                    Text(tr("macOS is not showing notifications from MacVitals.")).font(.text(12)).foregroundStyle(Color.critical)
                    Spacer()
                    Button(tr("Open System Settings")) { HeatAlerts.openSystemSettings() }
                }
            }
            LoginToggle()
            Text(tr("Leave it running and it records battery readings every 30 minutes, which improves the wear estimate. They stay on this Mac."))
                .font(.text(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped).frame(width: TextSize.fit(420), height: TextSize.grow(600, by: 200))
        .onAppear { if warn { alerts.askPermission() } }
    }
}

/// The version in use, and a button that looks for a newer one.
private struct UpdateRow: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        LabeledContent {
            if updater.busy {
                ProgressView().controlSize(.small)
            } else if case .found = updater.state {
                Button(tr("Update…")) { updater.asking = true }
            } else {
                Button(tr("Check for Updates…"), action: updater.check)
            }
        } label: {
            Text(verbatim: "MacVitals \(updater.current)")
            status.fixedSize(horizontal: false, vertical: true)
        }
        .alert(question, isPresented: $updater.asking) {
            Button(tr("Update Now"), action: updater.install).keyboardShortcut(.defaultAction)
            Button(tr("Not Now"), role: .cancel) {}
        } message: {
            Text(tr("You have version %@. The new one is downloaded from GitHub and checked, then MacVitals opens again. Your settings and battery history stay.", "\(updater.current)")
                 + (updater.tool == nil ? "" : " " + tr("The terminal tool is updated too.")))
        }
        .onDisappear { updater.asking = false }
    }

    private var question: String {
        if case .found(let version) = updater.state { return tr("Update MacVitals to version %@?", "\(version)") }
        return ""
    }
    @ViewBuilder private var status: some View {
        switch updater.state {
        case .idle: Text(tr("Goes online only when you click"))
        case .checking: Text(tr("Checking…"))
        case .latest: Label { Text(tr("This is the latest version")) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.good) }
        case .found(let version):
            Text(tr("Version %@ is available", "\(version)"))
            Link(destination: Releases.page.appendingPathComponent("tag/v\(version)")) { Text(tr("What is new?")).hoverWords() }.foregroundStyle(Color.blue1)
        case .installing(let version): Text(tr("Installing version %@…", "\(version)"))
        case .failed(let problem):
            Text(message(problem)).foregroundStyle(Color.critical)
            if ![.unreachable, .notOpened].contains(problem) {
                Link(destination: URL(string: "https://github.com/greenearth2003/macvitals#install")!) { Text(tr("How to install it yourself")).hoverWords() }.foregroundStyle(Color.blue1)
            }
        }
    }
    private func message(_ problem: UpdateProblem) -> String {
        switch problem {
        case .unreachable: tr("Could not reach GitHub. Check your connection and try again.")
        case .locked: tr("MacVitals may not change the folder that it is in.")
        case .damaged: tr("The download did not pass its check, so nothing was changed.")
        case .needsNewerMacOS(let version): tr("The new version needs macOS %@ or later. Nothing was changed.", version)
        case .notReplaced: tr("The new version could not be put in place. The one you have is still there.")
        case .notOpened: tr("macOS did not open the new version, so the one you have was put back.")
        }
    }
}

/// "Check for Updates…" in the MacVitals menu. The answer appears in Settings.
struct UpdateCommands: Commands {
    let updater: Updater
    @Environment(\.openSettings) private var openSettings
    @ObservedObject private var language = LanguageChange.shared
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(tr("Check for Updates…")) {
                openSettings()
                updater.check()
            }
        }
    }
}

struct LoginToggle: View {
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        Toggle(tr("Open at login"), isOn: $atLogin).onChange(of: atLogin) { _, on in
            guard on != (SMAppService.mainApp.status == .enabled) else { return }
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                problem = nil
            } catch {
                problem = tr("macOS refused: %@", error.localizedDescription)
                atLogin = SMAppService.mainApp.status == .enabled
            }
        }
        if let problem { Text(problem).font(.text(12)).foregroundStyle(Color.critical) }
    }
}

/// Picks the temperature, in whole degrees of the unit shown, above which a warning is sent.
private struct LimitSlider: View {
    let title: String
    let limit: HeatAlerts.Limit
    @AppStorage private var value: Double      // °C
    private let unit = TemperatureUnit.current

    init(title: String, limit: HeatAlerts.Limit) {
        (self.title, self.limit) = (title, limit)
        _value = AppStorage(wrappedValue: limit.standard, limit.key)
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                if abs(value - limit.standard) > 0.01 {
                    Button { value = limit.standard } label: { Image(systemName: "arrow.counterclockwise").hoverWords() }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help(tr("Back to %@", Format.temp0(limit.standard))).accessibilityLabel(tr("Reset %@", title))
                }
                Slider(value: Binding(get: { value }, set: { value = unit.toCelsius(unit.from(celsius: $0).rounded()) }), in: limit.range) { Text(title) }
                    .labelsHidden().frame(width: 150).accessibilityValue(Format.temp0(value))
                Text(Format.temp0(value)).monospacedDigit().frame(width: TextSize.fit(52), alignment: .trailing)
            }
        }
    }
}
