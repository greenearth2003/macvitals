import SwiftUI

extension AppDelegate {
    /// Developer option: draw every section to PNG files, in light and dark, and quit.
    func snapshot(to folder: URL) async {
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain }), let view = window.contentView else { return NSApp.terminate(nil) }
        // On the sharpest display there is.
        if let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) { window.setFrameOrigin(screen.visibleFrame.origin) }
        window.setContentSize(NSSize(width: 1120, height: 850))
        try? await Task.sleep(for: .seconds(40))
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: look)
            for section in Pages.Section.allCases {
                model.pages.open(section)
                await settle(model)
                save(view, to: folder.appendingPathComponent("\(section.rawValue.lowercased())-\(name).png"))
            }
            let extras: [(String, AnyView)] = [("menubar", AnyView(MenuBarPanel().background(Color.page).environmentObject(model.feed(.menu)))),
                                               ("floating-compact", AnyView(FloatingContent(expanded: false).environmentObject(model.feed(.floating)))),
                                               ("floating", AnyView(FloatingContent(expanded: true).environmentObject(model.feed(.floating))))]
            for (file, content) in extras {
                let host = NSHostingView(rootView: content.environmentObject(floating))
                host.frame.size = host.fittingSize
                let holder = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                holder.isReleasedWhenClosed = false
                holder.contentView = host
                await settle(model)
                save(host, to: folder.appendingPathComponent("\(file)-\(name).png"))
            }
        }
        NSApp.terminate(nil)
    }

    /// Wait until the animations that follow the next sample have finished.
    private func settle(_ model: Model) async {
        let feed = model.feed(.floating), tick = feed.now.tick
        while feed.now.tick < tick + 1 { try? await Task.sleep(for: .milliseconds(50)) }
        try? await Task.sleep(for: .milliseconds(1300))
    }

    private func save(_ view: NSView, to url: URL) {
        guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        // The display's own color profile carries its serial number.
        guard let plain = image.converting(to: .sRGB, renderingIntent: .default) else { return }
        plain.size = image.size
        try? plain.representation(using: .png, properties: [:])?.write(to: url)
    }
}
