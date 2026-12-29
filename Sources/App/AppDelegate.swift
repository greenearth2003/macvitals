import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Model()
    let guide = Guide(), updater = Updater()
    lazy var floating = FloatingWindow(model: model)
    private var started = false

    // Closing the window keeps the menu bar item, and the battery log, running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guide.hasBattery = { [model] in model.hasBattery }
        if !Model.demo {
            Look.saved.apply()
            model.alerts.start()
            // On the first launch the guide explains the alerts before macOS asks about them, which it does only once.
            guide.closed = { [model] in if HeatAlerts.enabled { model.alerts.askPermission() } }
            if Guide.seen { guide.closed() }
        }
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                // Closing the window ends the tour too. Otherwise macOS would never be asked to allow the alerts.
                if note.name == NSWindow.willCloseNotification, let window = note.object as? NSWindow {
                    MainActor.assumeIsolated { if window.identifier?.rawValue.hasPrefix("main") == true { self?.guide.close() } }
                }
                // After the window has finished opening or closing.
                DispatchQueue.main.async { self?.findViewers() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willStartLiveResizeNotification, object: nil, queue: .main) { [model] _ in
            MainActor.assumeIsolated { model.pages.keepOnlyCurrent() }
        }
        floating.sizeChanged = { [weak self] in self?.findViewers() }
        if UserDefaults.standard.bool(forKey: "floating"), !Model.demo { floating.show() }
    }

    private func findViewers() {
        // macOS keeps a picture of every window to show after a restart. On a Retina display that takes 16 MB, and the window is drawn afresh at launch anyway.
        for window in NSApp.windows { window.disableSnapshotRestoration() }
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
        } else if !Guide.seen, model.supported {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { withAnimation(.easeOut(duration: 0.3)) { self.guide.open() } }
        }
    }
}
