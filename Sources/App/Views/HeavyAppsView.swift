import SwiftUI

/// The open apps that take the most, what would help, and the question that comes before anything is done.
struct HeavyApps: View {
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var watch: AppWatch

    var body: some View {
        Card(title: tr("Apps that weigh the most"), trailing: { HStack(spacing: 8) { status.lineLimit(1); Explain() } }) {
            HStack(spacing: 10) {
                if watch.heaviest.isEmpty {
                    Text(tr("Measuring…")).font(.system(size: 13)).foregroundStyle(Color.ink2).frame(maxWidth: .infinity)
                } else {
                    ForEach(watch.heaviest) { app in
                        Tile(app: app, light: watch.lights[app.id]?.speed, icon: model.icon(for: app.id), enabled: watch.job?.underWay != true, ask: { watch.ask(app, $0) }, stopLight: { watch.stopLight(app.id) })
                    }
                }
            }
            .frame(height: 130)
            if !others.isEmpty { alsoLight }
        }
        .fixedSize(horizontal: false, vertical: true)
        .guide(.apps)
        .onHover { watch.held = $0 }
        .alert(question, isPresented: Binding { watch.request != nil } set: { if !$0 { watch.request = nil } }, presenting: watch.request) { request in
            if request.action == .light {
                Button(tr("Run light")) { watch.carryOut(request) }.keyboardShortcut(.defaultAction)
                Button(tr("Cancel"), role: .cancel) {}
            } else {
                Button(request.action == .reopen ? tr("Reopen") : tr("Quit")) { watch.carryOut(request) }
                Button(tr("Cancel"), role: .cancel) {}.keyboardShortcut(.defaultAction)     // so that Return never quits an app by mistake
            }
        } message: { Text(explanation($0)) }
        .onDisappear { (watch.request, watch.held) = (nil, false) }
    }

    private var question: String {
        guard let request = watch.request else { return "" }
        return switch request.action {
        case .light: tr("Run %@ light?", request.load.name)
        case .reopen: tr("Reopen %@?", request.load.name)
        case .quit: tr("Quit %@?", request.load.name)
        }
    }
    private func explanation(_ request: AppWatch.Request) -> String {
        if request.action == .light {
            var lines = [tr("While you use other apps, it runs on the efficiency cores. The Mac stays cooler and the battery lasts longer. The app stays open and nothing is lost."),
                         tr("It still gets the performance cores when it needs them: while you use it, while it plays or is in a call, and up to a minute at a time for heavy work."),
                         tr("What it does in the background, such as syncing, can take longer. You can turn this off at any time.")]
            if request.load.block == .terminal { lines.append(tr("This includes what runs in its terminal.")) }
            return lines.joined(separator: "\n\n")
        }
        var lines = [request.action == .reopen ? tr("It takes %@ now. MacVitals asks it to quit, as ⌘Q does, and then opens it again.", Format.bytes(request.load.memory))
                                    : tr("It takes %@ now. MacVitals asks it to quit, as ⌘Q does.", Format.bytes(request.load.memory)),
                     tr("Save your work in it first: not every app asks.")]
        if request.browser { lines.append(tr("Private windows and half-filled forms are lost. Tabs come back if the browser is set to reopen them.")) }
        if let tools = request.load.tools { lines.append(tools.isEmpty ? tr("Programs that it started stop too.") : tr("Programs that it started stop too: %@.", tools)) }
        return lines.joined(separator: "\n\n")
    }

    /// Apps that run light but are not among the heaviest, so that each can be turned off.
    private var others: [(id: Int32, name: String)] {
        watch.lights.filter { light in !watch.heaviest.contains { $0.id == light.key } }.map { ($0.key, $0.value.name) }.sorted { $0.name < $1.name }
    }
    private var alsoLight: some View {
        HStack(spacing: 6) {
            Image(systemName: "leaf.fill").foregroundStyle(Color.good)
            Text(tr("Also running light:")).foregroundStyle(Color.ink2)
            ForEach(others.prefix(5), id: \.id) { app in
                Button { watch.stopLight(app.id) } label: {
                    HStack(spacing: 4) { Text(app.name); Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.ink2) }.hoverWords()
                }
                .buttonStyle(.plain).help(tr("Turn off for %@", app.name)).accessibilityLabel(tr("Turn off for %@", app.name))
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12)).lineLimit(1)
    }

    @ViewBuilder private var status: some View {
        switch watch.job {
        case nil: Text(tr("Each with everything it runs")).help(tr("Memory is counted as in Activity Monitor, for the app and all of its processes together"))
        case .quitting(let name): progress(tr("Waiting for %@ to quit…", name))
        case .opening(let name): progress(tr("Opening %@ again…", name))
        case .measuring(let name): progress(tr("Measuring %@…", name))
        case .quit(let name, let freed): done(tr("%@ gave back %@", name, Format.bytes(freed)))
        case .reopened(let name, let freed): done(freed >= 50e6 ? tr("%@ takes %@ less now", name, Format.bytes(freed)) : tr("%@ takes as much as before", name))
        case .stillOpen(let name): Text(tr("%@ did not quit, so nothing was changed", name))
        case .becameBusy(let name): Text(tr("%@ became busy, so it was left open", name))
        case .notOpened(let name): Text(tr("%@ has quit, but could not be opened again", name)).foregroundStyle(Color.critical)
        }
    }
    private func progress(_ text: String) -> some View { HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(text) } }
    private func done(_ text: String) -> some View { HStack(spacing: 5) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.good); Text(text) } }
}

/// What the buttons do and when they can be used.
private struct Explain: View {
    @State private var open = false

    var body: some View {
        Button { open = true } label: { Image(systemName: "questionmark.circle").font(.system(size: 13)).hoverWords() }
            .buttonStyle(.plain).foregroundStyle(Color.ink2)
            .help(tr("What the buttons do")).accessibilityLabel(tr("What the buttons do"))
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    title("leaf.fill", tr("Run light"))
                    text(tr("While you use other apps, the app runs on the efficiency cores. The Mac stays cooler and the battery lasts longer. The app stays open and nothing is lost."))
                    text(tr("It gets the performance cores back when it needs them:"))
                    point(tr("While you use it: at once"))
                    point(tr("While it plays, records or is in a call: all the time"))
                    point(tr("For heavy work: after a few seconds, for up to 1 minute. If it is still not done, it gets another turn 4 minutes later."))
                    text(tr("What it does in the background, such as syncing, can take longer. This ends when you turn it off, or quit the app or MacVitals."))
                    Divider().padding(.vertical, 4)
                    title("arrow.clockwise", tr("Reopen and Quit"))
                    text(tr("They can be used once the app:"))
                    point(tr("Plays no sound and does not use the microphone"))
                    point(tr("Does not keep the screen or the Mac awake, as for a video, a presentation or a download"))
                    point(tr("Has no terminal open"))
                    point(tr("Is no VPN and does not protect this Mac"))
                    text(tr("This is checked every 10 seconds. MacVitals always asks before it does anything."))
                }
                .font(.system(size: 12)).foregroundStyle(Color.ink)
                .frame(width: 380, alignment: .leading).padding(16)
            }
    }
    private func title(_ symbol: String, _ text: String) -> some View { Label(text, systemImage: symbol).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader) }
    private func text(_ text: String) -> some View { Text(text).fixedSize(horizontal: false, vertical: true) }
    private func point(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) { Text(verbatim: "•").accessibilityHidden(true); self.text(text) }.padding(.leading, 6)
    }
}

private struct Tile: View {
    let app: AppLoad, light: LightRun.Speed?, icon: NSImage?, enabled: Bool
    let ask: (AppWatch.Action) -> Void, stopLight: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Group {
                    if let icon { Image(nsImage: icon).resizable() } else { Image(systemName: "app.fill").resizable().foregroundStyle(Color.ink2).padding(2) }
                }
                .frame(width: 22, height: 22)
                Text(app.name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 6)
                Live(Format.bytes(app.memory)).font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
            }
            Group {
                if let light { HStack(spacing: 4) { Image(systemName: "leaf.fill").foregroundStyle(Color.good); Text(speed(light)) }.help(facts) } else { Text(facts) }
            }
            .font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.ink2).padding(.top, 5)
            HStack(spacing: 4) {
                if app.advice != nil { Image(systemName: "lightbulb.fill").font(.system(size: 11)).foregroundStyle(Color.warning) }
                if app.block != nil { Image(systemName: "hand.raised").font(.system(size: 11)) }
                Text(app.block.map(reason) ?? state)
            }
            .font(.system(size: 12)).monospacedDigit().foregroundStyle(app.advice == nil && app.block == nil ? Color.ink2 : .ink)
            .padding(.top, 3)
            if let block = app.block { Text(remedy(block)).font(.system(size: 11)).foregroundStyle(Color.ink2).padding(.top, 2) }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if light != nil {
                    button(tr("Full speed"), advised: false, action: stopLight).help(tr("Turn off for %@", app.name))
                } else {
                    button(tr("Run light…"), advised: app.advice == .runLight) { ask(.light) }.disabled(app.block == .guardian)
                }
                Group {
                    button(tr("Reopen…"), advised: app.advice == .reopenGrown) { ask(.reopen) }
                    button(tr("Quit…"), advised: app.advice == .quitUnused) { ask(.quit) }
                }
                .disabled(app.block != nil).help(app.block.map(remedy) ?? "")
            }
            .controlSize(.small).disabled(!enabled)
        }
        .lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(Color.ink)
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.track.opacity(0.5), in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain).accessibilityLabel(app.name)
    }

    @ViewBuilder private func button(_ title: String, advised: Bool, action: @escaping () -> Void) -> some View {
        if advised { Button(title, action: action).buttonStyle(.borderedProminent).tint(.blue1) } else { Button(title, action: action).buttonStyle(.bordered) }
    }

    private var facts: String {
        [app.processes == 1 ? tr("1 process") : tr("%d processes", app.processes), app.cpu.map { fmt("CPU %.0f%%", $0) }, tr("open for %@", Format.span(app.open))].compactMap { $0 }.joined(separator: " · ")
    }
    private var state: String {
        switch app.advice {
        case .reopenGrown: return tr("Grew by %@ in %@", Format.bytes(app.growth?.bytes ?? 0), Format.span(app.growth?.seconds ?? 0))
        case .runLight: return tr("Busy in the background, unused for %@", Format.span(app.idle))
        case .quitUnused: return tr("Unused for %@", Format.span(app.idle))
        case nil: return app.idle >= 60 ? tr("Unused for %@", Format.span(app.idle)) : app.seen ? tr("In use") : tr("Not used since MacVitals opened")
        }
    }
    private func speed(_ speed: LightRun.Speed) -> String {
        switch speed {
        case .light: tr("Runs light, on the efficiency cores")
        case .inUse: tr("Runs light, but full speed while you use it")
        case .awake: tr("Runs light, but full speed while it is active")
        case .working: tr("Runs light, but full speed for heavy work")
        }
    }
    private func reason(_ block: AppLoad.Block) -> String {
        switch block {
        case .microphone: tr("Using the microphone")
        case .sound: tr("Playing sound")
        case .screen: tr("Keeping the screen on")
        case .awake(let why): why.isEmpty ? tr("Keeping the Mac awake") : tr("Keeping the Mac awake: “%@”", why)
        case .terminal: tr("A terminal is open in it")
        case .guardian: tr("Protects or connects this Mac")
        }
    }
    /// What the user can do about it.
    private func remedy(_ block: AppLoad.Block) -> String {
        switch block {
        case .microphone: tr("To reopen or quit: end the call or recording")
        case .sound: tr("To reopen or quit: pause the sound")
        case .screen: tr("To reopen or quit: close the video or slides")
        case .awake: tr("To reopen or quit: let that finish, or stop it")
        case .terminal: tr("To reopen or quit: close its terminal")
        case .guardian: tr("Quit it from its own menu if you have to")
        }
        }
}
