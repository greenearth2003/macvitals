import SwiftUI

@main
struct MacVitalsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The model is passed on, not observed here: observing it would rebuild every scene on each sample.
        Window("MacVitals", id: "main") {
            MainView().environmentObject(delegate.model).environmentObject(delegate.model.pages).environmentObject(delegate.model.apps).environmentObject(delegate.model.alerts).environmentObject(delegate.guide).environmentObject(delegate.model.feed(.main)).environmentObject(delegate.floating).readsCalm().followsPreferences()
                .frame(minWidth: 960, minHeight: 620)
                .onAppear { delegate.windowReady() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 850)
        .commands {
            UpdateCommands(updater: delegate.updater)
            PageCommands(pages: delegate.model.pages)
            FloatingCommands(floating: delegate.floating)
            GuideCommands(guide: delegate.guide)
        }

        MenuBarExtra {
            MenuBarPanel().environmentObject(delegate.model.feed(.menu)).environmentObject(delegate.floating).readsCalm().followsPreferences()
        } label: {
            MenuBarLabel(title: delegate.model.menuTitle)
        }
        .menuBarExtraStyle(.window)

        Settings { SettingsView().environmentObject(delegate.updater).environmentObject(delegate.model).environmentObject(delegate.model.alerts).environmentObject(delegate.floating).followsPreferences() }
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var title: MenuTitle
    var body: some View {
        Image(systemName: title.hot ? "flame.fill" : "thermometer.medium").accessibilityLabel(title.hot ? tr("Too hot") : "MacVitals")
        if !title.text.isEmpty { Text(title.text) }
    }
}
