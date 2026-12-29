// Checks the translation against the source code: nothing missing, nothing left over, and the same values in both.
// Usage: translation_test SOURCE_FOLDER STRINGS_FILE
import Foundation

@main
struct TranslationTest {
    static func matches(_ pattern: String, in text: String) -> [[String]] {
        let all = NSRange(text.startIndex..., in: text)
        return try! NSRegularExpression(pattern: pattern).matches(in: text, range: all).map { match in
            (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
    }
    static func values(_ text: String) -> [String] { matches(#"%(?:\d+\$)?[-0-9.*]*(?:@|d|f)"#, in: text.replacingOccurrences(of: "%%", with: "")).map { $0[0] } }

    static func main() {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1]), file = URL(fileURLWithPath: CommandLine.arguments[2])
        let words = NSDictionary(contentsOf: file) as? [String: String] ?? [:]
        let lines = matches(#"(?m)^"((?:[^"\\]|\\.)*)"\s*="#, in: (try? String(contentsOf: file, encoding: .utf8)) ?? "").map { $0[1] }
        let sources = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        var used: Set<String> = [], problems: [String] = []
        let string = #""((?:[^"\\\n]|\\.)*)""#
        for source in sources {
            let text = try! String(contentsOf: source, encoding: .utf8)
            for match in matches(#"\btr\("# + string, in: text) { used.insert(match[1].replacingOccurrences(of: "\\\"", with: "\"")) }
            // Plain English handed straight to a view would stay English.
            for match in matches(#"\b(?:Text|Button|Label|Toggle|Picker|Card|Slider|TextField|help|accessibilityLabel)\((?:title: )?"# + string, in: text) where match[1].contains(where: \.isLowercase) && !match[1].hasPrefix("\\(") && match[1] != "MacVitals" {
                problems.append("not translated in \(source.lastPathComponent): \(match[1])")
            }
        }
        problems += Dictionary(grouping: lines) { $0 }.filter { $0.value.count > 1 }.map { "translated twice: \($0.key)" }
        problems += used.subtracting(words.keys).map { "no translation: \($0)" }
        problems += Set(words.keys).subtracting(used).map { "no longer used: \($0)" }
        problems += words.filter { values($0.key) != values($0.value) }.map { "different values: \($0.key)" }
        problems.sorted().forEach { print("FAIL", $0) }
        print("\(used.count) texts, \(problems.count) failed")
        exit(used.isEmpty || !problems.isEmpty ? 1 : 0)
    }
}
