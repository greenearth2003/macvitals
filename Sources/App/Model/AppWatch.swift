import AppKit

/// Watches how much the open apps take. Runs one light, quits it or reopens it, but only after the user has clicked and confirmed.
/// An app is asked to quit, as ⌘Q does. None is ever forced.
@MainActor
final class AppWatch: ObservableObject {
    /// What the question is about. It holds the very app that was clicked, whatever happens to the list meanwhile.
    struct Request { let app: NSRunningApplication, load: AppLoad, action: Action, browser: Bool }
    enum Action { case light, reopen, quit }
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
    /// The apps that run light, by process.
    @Published private(set) var lights: [Int32: Light] = [:]
    struct Light: Equatable { let name: String, speed: LightRun.Speed }
    @Published private(set) var job: Job?
    @Published var request: Request?
    /// While the pointer is over the list, the apps stay where they are: a click must not hit another app.
    var held = false
    private let sampler: Sampler
    private var tracks: [Int32: AppTrack] = [:]
    private var strain = Strain(totalMemory: Double(ProcessInfo.processInfo.physicalMemory)), measured = -Double.infinity, stepped = -Double.infinity, shown = -Double.infinity
    private var loop: Task<Void, Never>?, front: Int32?
    private var runs: [Int32: LightRun] = [:] {
        didSet {
            let new = runs.mapValues { Light(name: $0.name, speed: $0.speed) }
            if new != lights { lights = new }
            if Set(runs.keys) != Set(oldValue.keys) { remember() }
        }
    }
    private var now: Double { ProcessInfo.processInfo.systemUptime }      // stands still while the Mac sleeps

    init(sampler: Sampler) {
        self.sampler = sampler
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
                MainActor.assumeIsolated { self?.moved(pid, toFront: name == NSWorkspace.didActivateApplicationNotification) }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.freeAll() }
        }
        recover()
    }

    /// Called with every sample, so watching needs no timer of its own.
    func refresh(every seconds: Double, memoryShort: Bool, hot: Bool) {
        (strain.memoryShort, strain.hot) = (memoryShort, hot)
        guard now - measured >= seconds - 0.5 else { return }
        measured = now
        Task { await measure() }
    }

    private func moved(_ pid: Int32, toFront: Bool) {
        tracks[pid]?.inFront(at: now)
        if toFront { front = pid } else if front == pid { front = nil }
        guard runs[pid] != nil else { return }
        runs[pid]?.step(inFront: true, keepsAwake: false, demand: nil, now: now)
        guard toFront else { return }
        sampler.setSpeeds(slow: [], free: [pid])
        Task { await measure() }        // for what it has started since the last reading
    }

    /// For screenshots, which must not show what is open on this Mac.
    func pretend() {
        let gb = 1024.0 * 1024 * 1024, hour = 3600.0
        heaviest = [AppLoad(id: 1, name: "Safari", memory: 3.4 * gb, processes: 31, cpu: 6, open: 50 * hour, idle: 30, growth: .init(bytes: 1.6 * gb, seconds: 9 * hour), advice: .reopenGrown),
                    AppLoad(id: 2, name: "Photos", memory: 1.2 * gb, processes: 4, cpu: 1, open: 26 * hour, idle: 5 * hour, advice: .quitUnused),
                    AppLoad(id: 3, name: "Music", memory: 0.6 * gb, processes: 3, cpu: 4, open: 3 * hour, idle: 2 * hour, block: .sound)]
        lights = [2: Light(name: "Photos", speed: .light)]
    }

    @discardableResult private func measure(anew: Bool = false) async -> [AppLoad] {
        // Those with an icon in the Dock. The others work for macOS or for another app, or sit in the menu bar for a reason.
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier > 0 && $0 != .current && $0.bundleURL?.path.hasPrefix("/System/Library/") != true
        }
        let uses = await sampler.readApps(apps.map(\.processIdentifier))
        let now = now, today = Date().timeIntervalSince1970, front = front ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        let steady = now - stepped >= 1.5        // the demand over a shorter time says little
        if steady { stepped = now }
        var running = runs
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
                               block: Self.block(of: use, app))
            load.advice = load.judged(under: strain, light: running[use.pid] != nil)
            loads.append(load)
            if running[use.pid]?.opened == use.opened { running[use.pid]?.step(inFront: use.pid == front, keepsAwake: use.awake != 0, demand: steady ? use.demand : nil, now: now) }
        }
        tracks = tracks.filter { open.contains($0.key) }
        running = running.filter { light in uses.contains { $0.pid == light.key && $0.processes > 0 && $0.opened == light.value.opened } }
        runs = running
        sampler.setSpeeds(slow: running.filter { $0.value.speed == .light }.map(\.key), free: running.filter { $0.value.speed != .light }.map(\.key))
        guard anew || now - shown >= 9 else { return loads }      // apps that run light are measured more often than the list needs
        shown = now
        if held, !anew, !heaviest.isEmpty {
            heaviest = heaviest.map { old in loads.first { $0.id == old.id } ?? old }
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

    private static func block(of use: AppUse, _ app: NSRunningApplication) -> AppLoad.Block? {
        let awake = Int(use.awake)
        if awake & AWAKE_MICROPHONE != 0 { return .microphone }
        if awake & AWAKE_SOUND != 0 { return .sound }
        if awake & AWAKE_SCREEN != 0 { return .screen }
        if use.terminal { return .terminal }        // what keeps the Mac awake is mostly a command in it
        if awake != 0 { return .awake(withUnsafeBytes(of: use.awake_for) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }) }
        return serves(app) ? .guardian : nil
    }

    // MARK: running light

    func stopLight(_ pid: Int32) {
        guard runs.removeValue(forKey: pid) != nil else { return }
        // Once now, and once more for what it has started since the last reading.
        sampler.setSpeeds(slow: [], free: [pid])
        Task { await measure(anew: true); sampler.setSpeeds(slow: [], free: [pid]) }
    }

    private func runLight(_ request: Request) {
        guard let opened = tracks[request.load.id]?.opened else { return }
        runs[request.load.id] = LightRun(name: request.load.name, opened: opened)
        Task { await measure(anew: true) }
        guard loop == nil else { return }
        loop = Task {
            while !runs.isEmpty {
                try? await Task.sleep(for: .seconds(3), tolerance: .seconds(0.5))
                await measure()
            }
            loop = nil
        }
    }

    private func freeAll() {
        guard !runs.isEmpty else { return }
        sampler.freeNow(Array(runs.keys))
        runs = [:]
    }

    /// Kept on disk, because an app would stay slow if MacVitals were killed.
    private func remember() {
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: runs.map { (String($0.key), $0.value.opened) }), forKey: "runningLight")
    }
    private func recover() {
        guard let left = UserDefaults.standard.dictionary(forKey: "runningLight") as? [String: Int], !left.isEmpty else { return }
        Task {
            let uses = await sampler.readApps(left.keys.compactMap(Int32.init))
            sampler.setSpeeds(slow: [], free: uses.filter { left[String($0.pid)] == $0.opened }.map(\.pid))
            remember()
        }
    }

    // MARK: the question, quitting and reopening

    /// Prepares the question. Nothing happens before the answer.
    func ask(_ load: AppLoad, _ action: Action) {
        guard job?.underWay != true, let app = NSRunningApplication(processIdentifier: load.id), !app.isTerminated,
              Self.name(of: app) == load.name else { return }     // another app may have taken over the number since the last reading
        let browsers = NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
        request = Request(app: app, load: load, action: action, browser: app.bundleURL.map(browsers.contains) ?? false)
    }

    /// The user has said yes.
    func carryOut(_ request: Request) {
        guard job?.underWay != true, !request.app.isTerminated else { return }
        if request.action == .light { return runLight(request) }
        let app = request.app, name = request.load.name
        job = .quitting(name)
        Task {
            // It may have started a call or opened a terminal since the question came up.
            let before = await measure().first { $0.id == request.load.id } ?? request.load
            guard before.block == nil else { return finish(.becameBusy(name)) }
            guard app.terminate() else { return finish(.stillOpen(name)) }
            guard await hasQuit(app) else { return finish(.stillOpen(name)) }
            guard request.action == .reopen, let url = app.bundleURL else {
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
