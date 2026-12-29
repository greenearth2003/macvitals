import CryptoKit
import Foundation
import Security

/// "3.0.0", with or without a leading "v".
struct Version: Comparable, CustomStringConvertible {
    let parts: [Int]

    init?(_ text: String) {
        let numbers = text.drop { $0 == "v" }.split(separator: ".", omittingEmptySubsequences: false)
        parts = numbers.compactMap { $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        if parts.isEmpty || parts.count != numbers.count { return nil }
    }
    var description: String { parts.map(String.init).joined(separator: ".") }

    private func part(_ i: Int) -> Int { i < parts.count ? parts[i] : 0 }
    static func == (a: Version, b: Version) -> Bool { !(a < b) && !(b < a) }
    static func < (a: Version, b: Version) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) where a.part(i) != b.part(i) { return a.part(i) < b.part(i) }
        return false
    }
}

/// The releases on GitHub. These are the only network requests that MacVitals makes, and only when someone asks for an update.
enum Releases {
    static let page = URL(string: "https://github.com/greenearth2003/macvitals/releases")!

    /// GitHub forwards "latest" to the page of the newest release, whose address ends in its version.
    static func latest() async throws -> Version {
        var request = URLRequest(url: page.appendingPathComponent("latest"))
        request.httpMethod = "HEAD"
        let (_, response) = try await session.data(for: request)
        // A hotel or company network may answer with a page of its own.
        guard (response as? HTTPURLResponse)?.statusCode == 200, let address = response.url, address.absoluteString.hasPrefix(page.absoluteString + "/tag/"),
              let version = Version(address.lastPathComponent) else { throw UpdateProblem.unreachable }
        return version
    }
    static func files(of version: Version) -> URL { page.appendingPathComponent("download/v\(version)") }

    /// Keeps no cookies and no cache.
    static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 20
        settings.timeoutIntervalForResource = 300
        return URLSession(configuration: settings)
    }()
}

enum UpdateProblem: Error, Equatable {
    case unreachable            // no connection, or an answer that makes no sense
    case locked                 // this user may not change the folder that the app is in
    case damaged                // not the files that were released
    case needsNewerMacOS(String)
    case notReplaced, notOpened
}

/// A downloaded and checked release, ready to take the place of what is installed.
struct Update {
    private let folder: URL
    private let swaps: [(old: URL, new: URL)]

    /// Downloads the app, and the terminal tool if it is installed. Changes nothing that is in use.
    static func prepare(_ version: Version, from source: URL, app: URL, tool: URL?) async throws -> Update {
        let files = FileManager.default
        for old in [app, tool].compactMap({ $0 }) where !files.isWritableFile(atPath: old.deletingLastPathComponent().path) { throw UpdateProblem.locked }
        // On the same volume as the app, so that taking its place is a matter of renaming.
        guard let folder = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw UpdateProblem.locked }
        do {
            let sums = String(decoding: try Data(contentsOf: await fetch("SHA256SUMS", from: source, to: folder)), as: UTF8.self)
            func download(_ name: String) async throws -> URL {
                let file = try await fetch(name, from: source, to: folder)
                let sum = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
                guard checksum(of: name, in: sums) == sum else { throw UpdateProblem.damaged }
                return file
            }
            let unpacked = folder.appendingPathComponent("new")
            try await run("/usr/bin/ditto", "-x", "-k", download("MacVitals-arm64.zip").path, unpacked.path)
            var swaps = [(old: app, new: unpacked.appendingPathComponent("MacVitals.app"))]
            try check(swaps[0].new, is: version, replacing: app)
            if let tool {
                try await run("/usr/bin/tar", "-xzf", download("macvitals-cli-arm64.tar.gz").path, "-C", unpacked.path, "macvitals")
                swaps.append((old: tool, new: unpacked.appendingPathComponent("macvitals")))
                guard isProgram(swaps[1].new) else { throw UpdateProblem.damaged }
            }
            return Update(folder: folder, swaps: swaps)
        } catch {
            try? files.removeItem(at: folder)
            throw error is UpdateProblem ? error : UpdateProblem.damaged
        }
    }

    /// All of it or nothing. The old app is moved aside, not overwritten: it is still running.
    func putInPlace() throws {
        var done = 0
        do {
            for (old, new) in swaps {
                try FileManager.default.moveItem(at: old, to: aside(old))
                do { try FileManager.default.moveItem(at: new, to: old) } catch {
                    try? FileManager.default.moveItem(at: aside(old), to: old)
                    throw error
                }
                done += 1
            }
        } catch {
            undo(done)
            throw UpdateProblem.notReplaced
        }
    }
    /// Back to what was installed before.
    func undo() { undo(swaps.count) }
    private func undo(_ count: Int) {
        for (old, new) in swaps.prefix(count).reversed() {
            try? FileManager.default.moveItem(at: old, to: new)
            try? FileManager.default.moveItem(at: aside(old), to: old)
        }
    }
    private func aside(_ old: URL) -> URL { folder.appendingPathComponent("old " + old.lastPathComponent) }

    // MARK: checks

    /// The line of `shasum -a 256` for a file.
    static func checksum(of name: String, in sums: String) -> String? {
        for line in sums.split(whereSeparator: \.isNewline) {
            let words = line.split(separator: " ")
            if words.count == 2, words[1] == name, words[0].count == 64 { return words[0].lowercased() }
        }
        return nil
    }

    static func check(_ new: URL, is version: Version, replacing old: URL) throws {
        let info = { (app: URL) in NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:] }
        let now = info(old), next = info(new)
        guard let id = now["CFBundleIdentifier"] as? String, next["CFBundleIdentifier"] as? String == id,
              (next["CFBundleShortVersionString"] as? String).flatMap(Version.init) == version else { throw UpdateProblem.damaged }
        var code: SecStaticCode?, rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(id)\"" as CFString, [], &rule) == errSecSuccess,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), rule) == errSecSuccess else { throw UpdateProblem.damaged }
        // Otherwise the update would leave an app that cannot be opened.
        if let needed = next["LSMinimumSystemVersion"] as? String, let least = Version(needed) {
            let mac = ProcessInfo.processInfo.operatingSystemVersion
            if let here = Version("\(mac.majorVersion).\(mac.minorVersion).\(mac.patchVersion)"), here < least { throw UpdateProblem.needsNewerMacOS(needed) }
        }
    }

    /// A file of its own that can be run, not a link into another folder.
    static func isProgram(_ file: URL) -> Bool {
        (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true && FileManager.default.isExecutableFile(atPath: file.path)
    }

    // MARK: helpers

    private static func fetch(_ name: String, from source: URL, to folder: URL) async throws -> URL {
        let file = folder.appendingPathComponent(name)
        do {
            let (downloaded, response) = try await Releases.session.download(from: source.appendingPathComponent(name))
            guard (response as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { throw UpdateProblem.unreachable }
            try FileManager.default.moveItem(at: downloaded, to: file)
        } catch { throw UpdateProblem.unreachable }
        return file
    }
    private static func run(_ tool: String, _ arguments: String...) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let status: Int32 = try await withCheckedThrowingContinuation { done in
            process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                done.resume(throwing: error)
            }
        }
        guard status == 0 else { throw UpdateProblem.damaged }
    }
}
