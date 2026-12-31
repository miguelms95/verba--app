import Foundation

/// Merges the two tracks of a meeting into one conversation.
enum Meeting {
    struct Turn: Equatable, Codable {
        var speaker: String
        var start: Double
        var end: Double
        var text: String
    }

    /// Splits a track into sentences or stretches separated by a pause.
    static func turns(_ words: [Transcript.Word], speaker: String) -> [Turn] {
        var turns: [Turn] = []
        var open = false
        for word in words {
            if word.text.allSatisfy(\.isNewline) {
                open = false
                continue
            }
            if open, let last = turns.indices.last, word.start - turns[last].end < 1 {
                turns[last].text += (word.join ? "" : " ") + word.text
                turns[last].end = word.end
            } else {
                turns.append(Turn(speaker: speaker, start: word.start, end: word.end, text: word.text))
            }
            open = !(word.text.last.map { ".?!…".contains($0) } ?? false)
        }
        return turns
    }

    /// Speaker keys, as saved; `name` is what gets shown.
    static let me = "me", others = "others"

    static func name(_ speaker: String) -> String {
        speaker == me ? tr("Me") : tr("Others")
    }

    /// Both sides' sentences in the order they were said.
    static func sentences(me words: [Transcript.Word], others theirWords: [Transcript.Word]) -> [Turn] {
        let theirs = turns(theirWords, speaker: others)
        // Without headphones the microphone also hears the call: drop what is just an echo.
        let mine = turns(words, speaker: me).filter { turn in
            let heard = theirs.filter { $0.start < turn.end + 1.5 && $0.end > turn.start - 1.5 }
                .reduce(into: Set<String>()) { $0.formUnion(tokens($1.text)) }
            let said = tokens(turn.text)
            return said.isEmpty || Double(said.filter(heard.contains).count) / Double(said.count) < 0.7
        }

        return (mine + theirs).sorted { $0.start < $1.start }
    }

    static func transcript(_ sentences: [Turn]) -> String {
        var merged: [Turn] = []
        for turn in sentences {
            if let last = merged.indices.last, merged[last].speaker == turn.speaker {
                merged[last].text += " " + turn.text
                merged[last].end = turn.end
            } else {
                merged.append(turn)
            }
        }
        return merged.map { "\(name($0.speaker)) (\(formatDuration($0.start))): \($0.text)" }.joined(separator: "\n\n")
    }

    private static func tokens(_ text: String) -> [String] {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}
