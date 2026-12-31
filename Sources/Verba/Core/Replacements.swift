import Foundation

/// "heard => written" rules, applied to whatever is recognized.
struct Replacements {
    private var written: [String: String] = [:]
    private var pattern: NSRegularExpression?

    /// One rule per line, with `=>` or `→`. An empty right side removes the words.
    init(_ rules: String) {
        for line in rules.split(whereSeparator: \.isNewline) {
            let parts = line.replacingOccurrences(of: "→", with: "=>").components(separatedBy: "=>")
            guard parts.count == 2 else { continue }
            let heard = parts[0].trimmingCharacters(in: .whitespaces)
            if !heard.isEmpty { written[heard.lowercased()] = parts[1].trimmingCharacters(in: .whitespaces) }
        }
        guard !written.isEmpty else { return }
        // Longest first, in one pass, so rules never feed each other. Whole words only.
        let words = written.keys.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern)
        pattern = try? NSRegularExpression(
            pattern: "(?<![\\p{L}\\p{N}])(?:\(words.joined(separator: "|")))(?![\\p{L}\\p{N}])",
            options: .caseInsensitive)
    }

    func apply(_ text: String) -> String {
        guard let pattern else { return text }
        var result = text
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result),
                  let new = written[result[range].lowercased()] else { continue }
            result.replaceSubrange(range, with: new)
        }
        return result
    }
}
