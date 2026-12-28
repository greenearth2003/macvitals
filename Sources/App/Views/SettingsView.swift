import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var floating: FloatingWindow
    @EnvironmentObject private var alerts: HeatAlerts
    @AppStorage(HeatAlerts.key) private var warn = true
    @AppStorage("floatingOpacity") private var opacity = 0.95
    @AppStorage(Look.key) private var look = Look.system
    @AppStorage("menuBar") private var menuBar = "both"
    @AppStorage("interval") private var interval = 2.0
    @State private var atLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        Form {
            Picker("Appearance", selection: $look) {
                Text("Same as macOS").tag(Look.system)
                Text("Light").tag(Look.light)
                Text("Dark").tag(Look.dark)
            }
            .onChange(of: look) { look.apply() }
            Picker("Menu bar shows", selection: $menuBar) {
                Text("Temperature and CPU").tag("both")
                Text("Temperature").tag("temp")
                Text("CPU").tag("cpu")
                Text("Icon only").tag("icon")
            }
            .onChange(of: menuBar) { model.updateDemand(); model.updateMenuTitle() }
            Picker("Update every", selection: $interval) {
                Text("1 second").tag(1.0)
                Text("2 seconds").tag(2.0)
                Text("5 seconds").tag(5.0)
            }
            .onChange(of: interval) { model.updateDemand() }
            Text("With only the menu bar showing, MacVitals updates every 5 seconds and measures just what is shown there.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Floating window", isOn: Binding(get: { floating.shown }, set: { $0 ? floating.show() : floating.hide() }))
            Slider(value: $opacity, in: 0.4...1) { Text("Floating window opacity") }.onChange(of: opacity) { floating.applyOpacity() }
            Toggle(isOn: $warn) {
                Text("Notify me about heat")
                Text("When the CPU or the battery stays above its limit for 10 seconds")
            }
            .onChange(of: warn) {
                model.updateDemand()
                if warn { alerts.askPermission() }
            }
            if warn {
                LimitSlider(title: "CPU limit", limit: HeatAlerts.cpuLimit)
                LimitSlider(title: "Battery limit", limit: HeatAlerts.batteryLimit)
            }
            if warn, alerts.blocked {
                HStack {
                    Text("macOS is not showing notifications from MacVitals.").font(.callout).foregroundStyle(Color.critical)
                    Spacer()
                    Button("Open System Settings") { HeatAlerts.openSystemSettings() }
                }
            }
            Toggle("Open at login", isOn: $atLogin).onChange(of: atLogin) { _, on in
                guard on != (SMAppService.mainApp.status == .enabled) else { return }
                do {
                    if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    problem = nil
                } catch {
                    problem = "macOS refused: \(error.localizedDescription)"
                    atLogin = SMAppService.mainApp.status == .enabled
                }
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(Color.critical) }
            Text("Leave it running and it records battery readings every 30 minutes, which improves the wear estimate. They stay on this Mac.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped).frame(width: 420)
        .onAppear { if warn { alerts.askPermission() } }
    }
}

/// Picks the temperature, in whole degrees, above which a warning is sent.
private struct LimitSlider: View {
    let title: String
    let limit: HeatAlerts.Limit
    @AppStorage private var value: Double

    init(title: String, limit: HeatAlerts.Limit) {
        (self.title, self.limit) = (title, limit)
        _value = AppStorage(wrappedValue: limit.standard, limit.key)
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                if value != limit.standard {
                    Button { value = limit.standard } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help(String(format: "Back to %.0f °C", limit.standard)).accessibilityLabel("Reset \(title)")
                }
                Slider(value: Binding(get: { value }, set: { value = $0.rounded() }), in: limit.range) { Text(title) }
                    .labelsHidden().frame(width: 150).accessibilityValue(String(format: "%.0f degrees Celsius", value))
                Text(String(format: "%.0f °C", value)).monospacedDigit().frame(width: 52, alignment: .trailing)
            }
        }
    }
}
