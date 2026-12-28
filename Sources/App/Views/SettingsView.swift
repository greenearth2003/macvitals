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
    @AppStorage("menuBar") private var menuBar = "both"
    @AppStorage("interval") private var interval = 2.0

    var body: some View {
        Form {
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
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
                    Text(tr("macOS is not showing notifications from MacVitals.")).font(.callout).foregroundStyle(Color.critical)
                    Spacer()
                    Button(tr("Open System Settings")) { HeatAlerts.openSystemSettings() }
                }
            }
            LoginToggle()
            Text(tr("Leave it running and it records battery readings every 30 minutes, which improves the wear estimate. They stay on this Mac."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped).frame(width: 420)
        .onAppear { if warn { alerts.askPermission() } }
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
        if let problem { Text(problem).font(.callout).foregroundStyle(Color.critical) }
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
                    Button { value = limit.standard } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help(tr("Back to %@", Format.temp0(limit.standard))).accessibilityLabel(tr("Reset %@", title))
                }
                Slider(value: Binding(get: { value }, set: { value = unit.toCelsius(unit.from(celsius: $0).rounded()) }), in: limit.range) { Text(title) }
                    .labelsHidden().frame(width: 150).accessibilityValue(Format.temp0(value))
                Text(Format.temp0(value)).monospacedDigit().frame(width: 52, alignment: .trailing)
            }
        }
    }
}
