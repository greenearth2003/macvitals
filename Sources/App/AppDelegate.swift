import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    lazy var floating = FloatingWindow(model: model)
    private var started = false

    // Closing the window keeps the menu bar item, and the battery log, running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !Model.demo {
            Look.saved.apply()
            model.alerts.start()
        }
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // After the window has finished opening or closing.
                DispatchQueue.main.async { self?.findViewers() }
            }
        }
        floating.sizeChanged = { [weak self] in self?.findViewers() }
        if UserDefaults.standard.bool(forKey: "floating"), !Model.demo { floating.show() }
    }

    private func findViewers() {
        var viewers: Set<Model.Viewer> = []
        for window in NSApp.windows where window.isVisible && window.occlusionState.contains(.visible) {
            if window is FloatingPanel { viewers.insert(floating.expanded ? .floating : .pill) }
            else if window.className.contains("MenuBarExtra") { viewers.insert(.menu) }
            else if window.identifier?.rawValue.hasPrefix("main") == true { viewers.insert(.main) }
        }
        let main = NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }
        let open = Model.demo || main.map { $0.isVisible || $0.isMiniaturized } ?? true
        if open != model.mainOpen { model.mainOpen = open }
        // Screenshots must not depend on what happens to cover the window.
        model.setViewers(Model.demo ? [.main, .menu, .floating] : viewers)
    }

    func windowReady() {
        findViewers()
        guard !started else { return }
        started = true
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            let folder = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            Task { await snapshot(to: folder) }
        }
    }
}
