import AppKit

/// Watches how much the open apps take and quits or reopens one, but only after the user has clicked and confirmed.
/// An app is asked to quit, as ⌘Q does. None is ever forced.
@MainActor
final class AppWatch: ObservableObject {
    /// What the question is about. It holds the very app that was clicked, whatever happens to the list meanwhile.
    struct Request { let app: NSRunningApplication, load: AppLoad, reopen: Bool, browser: Bool }
    enum Job: Equatable {
        case quitting(String), opening(String), measuring(String)
        case quit(String, freed: Double), reopened(String, freed: Double), stillOpen(String), becameBusy(String), notOpened(String)
        var underWay: Bool {
            switch self {
            case .quitting, .opening, .measuring: true
            default: false
            }
        }
    }

    @Published private(set) var heaviest: [AppLoad] = []
    @Published private(set) var job: Job?
    @Published var request: Request?
    /// While the pointer is over the list, only its numbers change: a click must not hit another app.
    var held = false
    private let sampler: Sampler
    private var tracks: [Int32: AppTrack] = [:]
    private var strain = Strain(totalMemory: Double(ProcessInfo.processInfo.physicalMemory)), measured = -Double.infinity
    private var now: Double { ProcessInfo.processInfo.systemUptime }      // stands still while the Mac sleeps

    init(sampler: Sampler) {
        self.sampler = sampler
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
                MainActor.assumeIsolated { if let self { self.tracks[pid]?.inFront(at: self.now) } }
            }
        }
    }

    /// Called with every sample, so watching needs no timer of its own.
    func refresh(every seconds: Double, memoryShort: Bool, hot: Bool) {
        (strain.memoryShort, strain.hot) = (memoryShort, hot)
        guard now - measured >= seconds - 0.5 else { return }
        measured = now
        Task { await measure() }
    }

    /// For screenshots, which must not show what is open on this Mac.
    func pretend() {
        let gb = 1024.0 * 1024 * 1024, hour = 3600.0
        heaviest = [AppLoad(id: 1, name: "Safari", memory: 3.4 * gb, processes: 31, cpu: 6, open: 50 * hour, idle: 30, growth: .init(bytes: 1.6 * gb, seconds: 9 * hour), advice: .reopenGrown),
                    AppLoad(id: 2, name: "Photos", memory: 1.2 * gb, processes: 4, cpu: 1, open: 26 * hour, idle: 5 * hour, advice: .quitUnused),
                    AppLoad(id: 3, name: "Music", memory: 0.6 * gb, processes: 3, cpu: 4, open: 3 * hour, idle: 2 * hour, block: .busy)]
    }

    @discardableResult private func measure(anew: Bool = false) async -> [AppLoad] {
        // Those with an icon in the Dock. The others work for macOS or for another app, or sit in the menu bar for a reason.
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier > 0 && $0 != .current && $0.bundleURL?.path.hasPrefix("/System/Library/") != true
        }
        let uses = await sampler.readApps(apps.map(\.processIdentifier))
        let now = now, today = Date().timeIntervalSince1970, front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var loads: [AppLoad] = [], open: Set<Int32> = []
        for (app, use) in zip(apps, uses) where use.processes > 0 {
            let age = max(0, today - Double(use.opened))
            var track = tracks[use.pid].flatMap { $0.opened == use.opened ? $0 : nil } ?? AppTrack(opened: use.opened, now: now)
            if use.pid == front { track.inFront(at: now) }
            track.add(memory: use.memory, seconds: use.seconds, open: age, now: now)
            tracks[use.pid] = track
            open.insert(use.pid)
            var load = AppLoad(id: use.pid, name: Self.name(of: app), memory: use.memory, processes: Int(use.processes),
                               cpu: track.cpu(at: now), open: age, idle: track.idle(at: now), seen: track.seen, growth: track.growth(of: use.memory, at: now),
                               tools: use.tools > 0 ? withUnsafeBytes(of: use.tool_names) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } : nil,
                               block: use.terminal ? .terminal : use.busy ? .busy : Self.serves(app) ? .guardian : nil)
            load.advice = load.judged(under: strain)
            loads.append(load)
        }
        tracks = tracks.filter { open.contains($0.key) }
        if held, !anew, !heaviest.isEmpty {
            heaviest = heaviest.map { old in
                guard var new = loads.first(where: { $0.id == old.id }) else { return old }
                (new.advice, new.block) = (old.advice, old.block)       // they decide which buttons there are
                return new
            }
        } else {
            heaviest = AppLoad.heaviest(loads, totalMemory: strain.totalMemory, cores: ProcessInfo.processInfo.activeProcessorCount, count: 3)
        }
        return loads
    }

    private static func name(of app: NSRunningApplication) -> String { app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "?" }

    /// Whether the app brings a part that macOS relies on, such as a VPN or a filter against malware.
    private static func serves(_ app: NSRunningApplication) -> Bool {
        app.bundleURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/Library/SystemExtensions").path) } ?? false
    }

    // MARK: quitting and reopening

    /// Prepares the question. Nothing happens before the answer.
    func ask(_ load: AppLoad, reopen: Bool) {
        guard job?.underWay != true, let app = NSRunningApplication(processIdentifier: load.id), !app.isTerminated,
              Self.name(of: app) == load.name else { return }     // another app may have taken over the number since the last reading
        let browsers = NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
        request = Request(app: app, load: load, reopen: reopen, browser: app.bundleURL.map(browsers.contains) ?? false)
    }

    /// The user has said yes.
    func carryOut(_ request: Request) {
        guard job?.underWay != true, !request.app.isTerminated else { return }
        let app = request.app, name = request.load.name
        job = .quitting(name)
        Task {
            // It may have started a call or opened a terminal since the question came up.
            let before = await measure().first { $0.id == request.load.id } ?? request.load
            guard before.block == nil else { return finish(.becameBusy(name)) }
            guard app.terminate() else { return finish(.stillOpen(name)) }
            guard await hasQuit(app) else { return finish(.stillOpen(name)) }
            guard request.reopen, let url = app.bundleURL else {
                await measure(anew: true)
                return finish(.quit(name, freed: before.memory))
            }
            job = .opening(name)
            try? await Task.sleep(for: .seconds(1))       // its helpers need a moment to end
            let how = NSWorkspace.OpenConfiguration()
            (how.activates, how.addsToRecentItems) = (false, false)
            guard let new = try? await NSWorkspace.shared.openApplication(at: url, configuration: how) else { return finish(.notOpened(name)) }
            job = .measuring(name)
            try? await Task.sleep(for: .seconds(20))      // until it has loaded what it shows
            guard let after = await measure(anew: true).first(where: { $0.id == new.processIdentifier }) else { return finish(.notOpened(name)) }
            finish(.reopened(name, freed: before.memory - after.memory))
        }
    }

    private func hasQuit(_ app: NSRunningApplication) async -> Bool {
        for tenth in 1...1200 {
            if app.isTerminated { return true }
            if tenth == 30 {      // it probably asks whether to save something, so bring that into view
                NSApp.yieldActivation(to: app)
                app.activate()
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return app.isTerminated
    }

    private func finish(_ result: Job) {
        job = result
        Task {
            try? await Task.sleep(for: .seconds(180))
            if job == result { job = nil }
        }
    }
}
