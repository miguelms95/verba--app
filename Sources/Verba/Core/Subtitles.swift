import Foundation

/// SubRip (.srt) from the recognized sentences.
enum Subtitles {
    /// About two lines on screen.
    private static let longest = 84

    static func srt(_ sentences: [Meeting.Turn]) -> String {
        var cues: [(start: Double, end: Double, text: String)] = []
        for sentence in sentences {
            var pieces: [String] = []
            for word in sentence.text.split(separator: " ") {
                if let last = pieces.indices.last, pieces[last].count + word.count < longest {
                    pieces[last] += " " + word
                } else {
                    pieces.append(String(word))
                }
            }
            // Only the sentence is timed: share it out by length.
            let total = pieces.reduce(0) { $0 + $1.count }
            var start = sentence.start
            for piece in pieces {
                let end = start + (sentence.end - sentence.start) * Double(piece.count) / Double(total)
                let speaker = sentence.speaker.isEmpty ? "" : Meeting.name(sentence.speaker) + ": "
                cues.append((start, end, speaker + piece))
                start = end
            }
        }
        return cues.enumerated().map { i, cue in
            "\(i + 1)\n\(time(cue.start)) --> \(time(cue.end))\n\(cue.text)\n"
        }.joined(separator: "\n")
    }

    private static func time(_ seconds: Double) -> String {
        let ms = Int((max(0, seconds) * 1000).rounded())
        return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
}
