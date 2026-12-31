import Foundation

/// Merges the two tracks of a meeting into one conversation.
enum Meeting {
    struct Turn: Equatable {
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

    static func transcript(me: [Transcript.Word], others: [Transcript.Word]) -> String {
        let theirs = turns(others, speaker: tr("Others"))
        // Without headphones the microphone also hears the call: drop what is just an echo.
        let mine = turns(me, speaker: tr("Me")).filter { turn in
            let heard = theirs.filter { $0.start < turn.end + 1.5 && $0.end > turn.start - 1.5 }
                .reduce(into: Set<String>()) { $0.formUnion(tokens($1.text)) }
            let said = tokens(turn.text)
            return said.isEmpty || Double(said.filter(heard.contains).count) / Double(said.count) < 0.7
        }

        var merged: [Turn] = []
        for turn in (mine + theirs).sorted(by: { $0.start < $1.start }) {
            if let last = merged.indices.last, merged[last].speaker == turn.speaker {
                merged[last].text += " " + turn.text
                merged[last].end = turn.end
            } else {
                merged.append(turn)
            }
        }
        return merged.map { "\($0.speaker) (\(formatDuration($0.start))): \($0.text)" }.joined(separator: "\n\n")
    }

    private static func tokens(_ text: String) -> [String] {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}
