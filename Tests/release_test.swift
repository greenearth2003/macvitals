// Tests of updating: versions, checksums, and replacing an installed app with a downloaded one. Uses small stand-ins in a temporary folder.
import Foundation

@main
struct ReleaseTest {
    static let files = FileManager.default
    static let root = files.temporaryDirectory.appendingPathComponent("macvitals-release-test-\(ProcessInfo.processInfo.processIdentifier)")
    static let source = root.appendingPathComponent("source"), home = root.appendingPathComponent("home")
    static let app = home.appendingPathComponent("Applications/MacVitals.app"), tool = home.appendingPathComponent("bin/macvitals")
    static var checks = 0, failures = 0

    static func expect(_ name: String, _ ok: Bool) {
        checks += 1
        if !ok { failures += 1 }
        print(ok ? "ok  " : "FAIL", name)
    }
    @discardableResult static func run(_ tool: String, _ arguments: [String], in folder: URL) -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try! process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0, "\(tool) \(arguments)")
        return String(decoding: data, as: UTF8.self)
    }
    static func write(_ text: String, _ file: URL) {
        try! files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! text.write(to: file, atomically: true, encoding: .utf8)
    }
    /// A signed app that is nothing but a copy of `true`.
    static func makeApp(at place: URL, _ version: String, id: String = "test.macvitals", macOS: String = "14.0") {
        try? files.removeItem(at: place)
        try! files.createDirectory(at: place.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try! files.copyItem(atPath: "/usr/bin/true", toPath: place.appendingPathComponent("Contents/MacOS/MacVitals").path)
        let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "MacVitals", "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": macOS]
        (info as NSDictionary).write(to: place.appendingPathComponent("Contents/Info.plist"), atomically: true)
        run("/usr/bin/codesign", ["--force", "--sign", "-", place.path], in: root)
    }
    static func release(_ version: String, id: String = "test.macvitals", macOS: String = "14.0", spoil: (URL) -> Void = { _ in }) {
        try? files.removeItem(at: source)
        try! files.createDirectory(at: source, withIntermediateDirectories: true)
        let new = root.appendingPathComponent("made/MacVitals.app")
        makeApp(at: new, version, id: id, macOS: macOS)
        spoil(new)
        run("/usr/bin/ditto", ["-c", "-k", "--keepParent", new.path, source.appendingPathComponent("MacVitals-arm64.zip").path], in: root)
        write("tool \(version)", root.appendingPathComponent("made/macvitals"))
        try! files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent("made/macvitals").path)
        run("/usr/bin/tar", ["-czf", source.appendingPathComponent("macvitals-cli-arm64.tar.gz").path, "macvitals"], in: root.appendingPathComponent("made"))
        write(run("/usr/bin/shasum", ["-a", "256", "MacVitals-arm64.zip", "macvitals-cli-arm64.tar.gz"], in: source), source.appendingPathComponent("SHA256SUMS"))
    }
    static func installOld() {
        makeApp(at: app, "3.0.0")
        write("tool 3.0.0", tool)
        try! files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    }
    static var installed: String {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
        return "\(info?["CFBundleShortVersionString"] ?? "none"), \((try? String(contentsOf: tool, encoding: .utf8)) ?? "none")"
    }
    static func problem(_ version: String = "3.1.0", tool: URL? = tool) async -> UpdateProblem? {
        do {
            _ = try await Update.prepare(Version(version)!, from: source, app: app, tool: tool)
            return nil
        } catch { return error as? UpdateProblem }
    }

    static func main() async throws {
        defer { try? files.removeItem(at: root) }
        let v = { Version($0) }
        expect("reads a tag", v("v3.0.0")?.description == "3.0.0")
        expect("numbers, not letters: 3.10 is newer than 3.9", v("3.10.0")! > v("3.9.9")!)
        expect("a missing part counts as zero", v("3.1")! == v("3.1.0")! && v("3.1")! < v("3.1.1")!)
        expect("an older one is not newer", !(v("2.2.1")! > v("3.0.0")!))
        for bad in ["", "v", "releases", "3.x", "3..1", "3.0.0-beta", "-1.0", "99999999999999999999"] { expect("not a version: \"\(bad)\"", v(bad) == nil) }

        let sum = String(repeating: "Ab", count: 32)
        expect("finds a checksum", Update.checksum(of: "a.zip", in: "\(sum)  b.zip\n\(sum)  a.zip\n") == sum.lowercased())
        expect("needs the exact name", Update.checksum(of: "a.zip", in: "\(sum)  aa.zip\n") == nil)
        expect("needs a whole checksum", Update.checksum(of: "a.zip", in: "abc  a.zip\n") == nil)

        try files.createDirectory(at: root, withIntermediateDirectories: true)
        installOld()
        release("3.1.0")
        var update = try await Update.prepare(Version("3.1.0")!, from: source, app: app, tool: tool)
        expect("downloading changes nothing", installed == "3.0.0, tool 3.0.0")
        try update.putInPlace()
        expect("replaces the app and the tool", installed == "3.1.0, tool 3.1.0")
        update.undo()
        expect("puts both back", installed == "3.0.0, tool 3.0.0")

        update = try await Update.prepare(Version("3.1.0")!, from: source, app: app, tool: nil)
        try update.putInPlace()
        expect("leaves a tool alone that it was not told about", installed == "3.1.0, tool 3.0.0")

        installOld()
        update = try await Update.prepare(Version("3.1.0")!, from: source, app: app, tool: tool)
        try files.removeItem(at: tool)
        do { try update.putInPlace(); expect("fails if a file cannot be replaced", false) } catch { expect("fails if a file cannot be replaced", error as? UpdateProblem == .notReplaced) }
        expect("and then puts the app back", installed == "3.0.0, none")

        installOld()
        let refused: [(String, UpdateProblem, () -> Void)] = [
            ("nothing to download", .unreachable, { try! files.removeItem(at: source) }),
            ("the app is missing", .unreachable, { release("3.1.0"); try! files.removeItem(at: source.appendingPathComponent("MacVitals-arm64.zip")) }),
            ("the app is not the one in the checksums", .damaged, { release("3.1.0"); write("something else", source.appendingPathComponent("MacVitals-arm64.zip")) }),
            ("the tool is not the one in the checksums", .damaged, { release("3.1.0"); write("something else", source.appendingPathComponent("macvitals-cli-arm64.tar.gz")) }),
            ("no checksums", .damaged, { release("3.1.0"); write("", source.appendingPathComponent("SHA256SUMS")) }),
            ("another version", .damaged, { release("3.2.0") }),
            ("another app", .damaged, { release("3.1.0", id: "test.other") }),
            ("an app changed after it was signed", .damaged, { release("3.1.0") { write("more", $0.appendingPathComponent("Contents/Resources/more")) } }),
            ("an app for a newer macOS", .needsNewerMacOS("99.0"), { release("3.1.0", macOS: "99.0") }),
        ]
        for (name, wanted, prepare) in refused {
            prepare()
            let got = await problem()
            expect("refuses: \(name)", got == wanted && installed == "3.0.0, tool 3.0.0")
        }

        release("3.1.0")
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: app.deletingLastPathComponent().path)
        let got = await problem()
        expect("refuses: a folder that may not be changed", got == .locked)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.deletingLastPathComponent().path)

        let link = home.appendingPathComponent("bin/link")
        try files.createSymbolicLink(at: link, withDestinationURL: tool)
        expect("a link is not a tool of its own", Update.isProgram(tool) && !Update.isProgram(link) && !Update.isProgram(home))

        print("\(checks) checks, \(failures) failed")
        if failures > 0 { exit(1) }
    }
}
