import SwiftUI

/// Looks for a newer release when asked to, and installs it if the user agrees.
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable { case idle, checking, latest, found(Version), installing(Version), failed(UpdateProblem) }
    @Published private(set) var state = State.idle
    /// Whether the question "update now?" is on screen.
    @Published var asking = false

    let current = Version(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") ?? Version("0")!
    /// Where the README installs the terminal tool. nil if it is not there, or only a link to somewhere else.
    let tool: URL? = {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/macvitals")
        return Update.isProgram(file) ? file : nil
    }()

    var busy: Bool {
        switch state {
        case .checking, .installing: true
        default: false
        }
    }

    func check() {
        guard !busy else { return }
        state = .checking
        Task {
            do {
                let newest = try await Releases.latest()
                state = newest > current ? .found(newest) : .latest
                asking = newest > current
            } catch { state = .failed(.unreachable) }
        }
    }

    func install() {
        guard case .found(let version) = state else { return }
        state = .installing(version)
        Task {
            do {
                let app = Bundle.main.bundleURL
                let update = try await Update.prepare(version, from: Releases.files(of: version), app: app, tool: tool)
                try update.putInPlace()
                let settings = NSWorkspace.OpenConfiguration()
                settings.createsNewApplicationInstance = true      // this one is still open
                settings.arguments = ["-ApplePersistenceIgnoreState", "YES"]     // or a closed main window would stay closed, as if nothing had started
                do { try await NSWorkspace.shared.openApplication(at: app, configuration: settings) } catch {
                    update.undo()
                    throw UpdateProblem.notOpened
                }
                NSApp.terminate(nil)
            } catch { state = .failed(error as? UpdateProblem ?? .damaged) }
        }
    }
}
