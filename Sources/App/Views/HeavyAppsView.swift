import SwiftUI

/// The open apps that take the most, what would help, and the question that comes before anything is done.
struct HeavyApps: View {
    @EnvironmentObject private var model: Model
    @EnvironmentObject private var watch: AppWatch

    var body: some View {
        Card(title: tr("Apps that weigh the most"), trailing: { status.lineLimit(1) }) {
            HStack(spacing: 10) {
                if watch.heaviest.isEmpty {
                    Text(tr("Measuring…")).font(.system(size: 13)).foregroundStyle(Color.ink2).frame(maxWidth: .infinity)
                } else {
                    ForEach(watch.heaviest) { app in
                        Tile(app: app, icon: model.icon(for: app.id), enabled: watch.job?.underWay != true) { watch.ask(app, reopen: $0) }
                    }
                }
            }
            .frame(height: 112)
        }
        .fixedSize(horizontal: false, vertical: true)
        .onHover { watch.held = $0 }
        .alert(question, isPresented: Binding { watch.request != nil } set: { if !$0 { watch.request = nil } }, presenting: watch.request) { request in
            Button(request.reopen ? tr("Reopen") : tr("Quit")) { watch.carryOut(request) }
            Button(tr("Cancel"), role: .cancel) {}.keyboardShortcut(.defaultAction)     // so that Return never quits an app by mistake
        } message: { Text(explanation($0)) }
        .onDisappear { (watch.request, watch.held) = (nil, false) }
    }

    private var question: String {
        guard let request = watch.request else { return "" }
        return request.reopen ? tr("Reopen %@?", request.load.name) : tr("Quit %@?", request.load.name)
    }
    private func explanation(_ request: AppWatch.Request) -> String {
        var lines = [request.reopen ? tr("It takes %@ now. MacVitals asks it to quit, as ⌘Q does, and then opens it again.", Format.bytes(request.load.memory))
                                    : tr("It takes %@ now. MacVitals asks it to quit, as ⌘Q does.", Format.bytes(request.load.memory)),
                     tr("Save your work in it first: not every app asks.")]
        if request.browser { lines.append(tr("Private windows and half-filled forms are lost. Tabs come back if the browser is set to reopen them.")) }
        if let tools = request.load.tools { lines.append(tools.isEmpty ? tr("Programs that it started stop too.") : tr("Programs that it started stop too: %@.", tools)) }
        return lines.joined(separator: "\n\n")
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

private struct Tile: View {
    let app: AppLoad, icon: NSImage?, enabled: Bool
    let ask: (_ reopen: Bool) -> Void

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
            Text(facts).font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.ink2).padding(.top, 5)
            HStack(spacing: 4) {
                if app.advice != nil { Image(systemName: "lightbulb.fill").font(.system(size: 11)).foregroundStyle(Color.warning) }
                Text(state).font(.system(size: 12)).monospacedDigit().foregroundStyle(app.advice == nil ? Color.ink2 : .ink)
            }
            .padding(.top, 3)
            Spacer(minLength: 0)
            if let block = app.block {
                HStack(spacing: 5) { Image(systemName: "hand.raised"); Text(reason(block)) }.font(.system(size: 12)).foregroundStyle(Color.ink2).frame(height: 20)
                    .help(tr("MacVitals leaves such an app alone. You can still quit it yourself."))
            } else {
                HStack(spacing: 6) {
                    button(tr("Reopen…"), advised: app.advice == .reopenGrown) { ask(true) }
                    button(tr("Quit…"), advised: app.advice == .quitUnused || app.advice == .quitWorking) { ask(false) }
                }
                .controlSize(.small).disabled(!enabled)
            }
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
        case .quitWorking: return tr("Busy in the background, unused for %@", Format.span(app.idle))
        case .quitUnused: return tr("Unused for %@", Format.span(app.idle))
        case nil: return app.idle < 900 ? (app.seen ? tr("In use") : tr("Not watched for long yet")) : tr("Unused for %@", Format.span(app.idle))
        }
    }
    private func reason(_ block: AppLoad.Block) -> String {
        switch block {
        case .terminal: tr("A terminal is open in it")
        case .busy: tr("Playing, in a call or working")
        case .guardian: tr("Serves macOS, like a VPN")
        }
    }
}
