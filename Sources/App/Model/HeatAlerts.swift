import AppKit
import UserNotifications

/// Sends a notification when the CPU or the battery stays too hot.
@MainActor
final class HeatAlerts: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let key = "heatAlerts"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// A limit the user can change in Settings.
    struct Limit {
        let key: String, standard: Double, range: ClosedRange<Double>
        var value: Double {
            let saved = UserDefaults.standard.object(forKey: key) == nil ? standard : UserDefaults.standard.double(forKey: key)
            return min(max(saved, range.lowerBound), range.upperBound)
        }
    }
    nonisolated static let cpuLimit = Limit(key: "heatLimitCPU", standard: 90, range: 60...105)
    nonisolated static let batteryLimit = Limit(key: "heatLimitBattery", standard: 45, range: 30...60)

    /// Whether macOS shows our notifications; nil until it has asked the user.
    @Published private(set) var allowed: Bool?
    var blocked: Bool { allowed == false }
    private var cpu = HeatAlarm(cooling: 8), battery = HeatAlarm(cooling: 3)

    func start() {
        UNUserNotificationCenter.current().delegate = self
        readPermission()
        // The user may have come back from System Settings.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.readPermission() }
        }
    }

    private func readPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let allowed: Bool? = settings.authorizationStatus == .notDetermined ? nil : settings.authorizationStatus != .denied
            DispatchQueue.main.async { if self?.allowed != allowed { self?.allowed = allowed } }
        }
    }

    /// Asks once; after that it only reports what the user chose in System Settings.
    func askPermission() {
        guard !Model.demo else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            if let error { fputs("MacVitals: no permission for notifications: \(error.localizedDescription)\n", stderr) }
            DispatchQueue.main.async { self?.allowed = granted }
        }
    }

    static func openSystemSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    /// Whether the CPU or the battery is above its limit. Shown in the menu bar, so it works without permission to notify.
    var hot: Bool { Self.enabled && (cpu.hot || battery.hot) }

    /// `busiest` looks up the process using the most CPU; it is only called when a warning goes out.
    func check(_ s: Snapshot, busiest: (@escaping (String?) -> Void) -> Void) {
        guard Self.enabled else { return }
        let now = Date(), cpuTemp = s.sensor(T_PCPU)?.now ?? s.sensor(T_SOC)?.now, batteryTemp = s.sensor(T_BATT)?.now
        if cpu.check(cpuTemp, limit: Self.cpuLimit.value, at: now), let cpuTemp {
            busiest { [weak self] name in
                self?.send("cpu", tr("The CPU is at %@", Format.temp0(cpuTemp)), name.map { tr("%@ is using the most CPU right now.", $0) } ?? tr("Close what you do not need, or give the Mac some air."))
            }
        }
        if battery.check(batteryTemp, limit: Self.batteryLimit.value, at: now), let batteryTemp {
            send("battery", tr("The battery is at %@", Format.temp0(batteryTemp)),
                 s.source == .charging ? tr("Heat wears it out faster. Unplug the charger until it cools down.") : tr("Heat wears it out faster. Move the Mac somewhere cooler and close heavy apps."))
        }
    }

    private func send(_ id: String, _ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        (content.title, content.body, content.sound) = (title, body, .default)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { error in
            if let error { fputs("MacVitals: notification not sent: \(error.localizedDescription)\n", stderr) }
        }
    }

    // Show them even while MacVitals is the active app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner, .sound]) }
}
