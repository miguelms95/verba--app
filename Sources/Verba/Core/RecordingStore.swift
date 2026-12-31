import Foundation
import Observation

/// One long recording: a Markdown file (front matter + transcript) next to its audio.
struct Recording: Identifiable, Hashable {
    var id = UUID()
    var date = Date()
    var duration: Double
    var title = ""
    var text = ""
    var language = ""
    var tags: [String] = []
    var audioFile: String
    /// Meetings only: the other people, recorded from the Mac's audio output.
    var callAudioFile = ""
    /// File name of the Markdown file, without extension.
    var name: String
    /// Front matter lines added by other apps, kept as they are.
    var extra: [String] = []

    var displayTitle: String {
        if !title.isEmpty { return title }
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return first.isEmpty ? tr("No transcript") : first
    }

    // MARK: Markdown

    var markdown: String {
        var lines = [
            "---",
            "verba: \(id.uuidString)",
            "date: \(Self.dateFormat(date))",
            "duration: \(String(format: "%.1f", duration))",
        ]
        if !language.isEmpty { lines.append("language: \(language)") }
        if !title.isEmpty { lines.append("title: \(Self.quote(title))") }
        if !tags.isEmpty { lines.append("tags: [\(tags.map(Self.quote).joined(separator: ", "))]") }
        lines.append("audio: \(Self.quote(audioFile))")
        if !callAudioFile.isEmpty { lines.append("call_audio: \(Self.quote(callAudioFile))") }
        lines += extra
        lines.append("---")
        return lines.joined(separator: "\n") + "\n\n" + (text.isEmpty ? "" : text + "\n")
    }

    /// nil for Markdown files that aren't Verba's, so a shared folder (an Obsidian vault) is safe.
    init?(markdown: String, name: String) {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return nil }
        var fields: [String: String] = [:]
        var extra: [String] = []
        var tags: [String] = []
        /// Inside a `tags:` block list, as Obsidian writes it.
        var listing = false
        for line in lines[1..<end] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if listing && trimmed.hasPrefix("- ") {
                tags.append(Self.unquote(String(trimmed.dropFirst(2))))
                continue
            }
            listing = false
            if line.hasPrefix("tags:") {
                let value = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                listing = value.isEmpty
                tags = Self.list(value)
                continue
            }
            let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2, ["verba", "date", "duration", "language", "title", "audio", "call_audio"].contains(parts[0]) {
                fields[parts[0]] = Self.unquote(parts[1].trimmingCharacters(in: .whitespaces))
            } else {
                extra.append(line)
            }
        }
        guard let id = fields["verba"].flatMap(UUID.init) else { return nil }
        self.id = id
        self.name = name
        self.extra = extra
        self.tags = Self.cleaned(tags)
        date = fields["date"].flatMap { ISO8601DateFormatter().date(from: $0) } ?? Date()
        duration = fields["duration"].flatMap(Double.init) ?? 0
        language = fields["language"] ?? ""
        title = fields["title"] ?? ""
        audioFile = fields["audio"] ?? ""
        callAudioFile = fields["call_audio"] ?? ""
        text = lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    init(id: UUID = UUID(), date: Date, duration: Double, title: String = "", text: String = "",
         language: String = "", audioFile: String, name: String) {
        self.id = id
        self.date = date
        self.duration = duration
        self.title = title
        self.text = text
        self.language = language
        self.audioFile = audioFile
        self.name = name
    }

    /// Without `#`, blanks or repeats that only differ in case.
    static func cleaned(_ tags: [String]) -> [String] {
        var seen: Set<String> = []
        return tags.compactMap { tag in
            let tag = tag.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespacesAndNewlines))
            return !tag.isEmpty && seen.insert(tag.lowercased()).inserted ? tag : nil
        }
    }

    /// `["a", "b"]`, `[a, b]` or `a, b`.
    private static func list(_ value: String) -> [String] {
        if let data = value.data(using: .utf8), let list = try? JSONDecoder().decode([String].self, from: data) {
            return list
        }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).split(separator: ",")
            .map { unquote($0.trimmingCharacters(in: CharacterSet(charactersIn: " '"))) }
    }

    private static func dateFormat(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    /// A JSON string is also a valid YAML string.
    private static func quote(_ value: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? String(data: encoder.encode(value), encoding: .utf8)) ?? "\"\""
    }

    private static func unquote(_ value: String) -> String {
        guard value.hasPrefix("\"") else { return value }
        return (try? JSONDecoder().decode(String.self, from: Data(value.utf8))) ?? value
    }
}

@MainActor @Observable
final class RecordingStore {
    private(set) var recordings: [Recording] = []
    private(set) var directory: URL

    static let defaultDirectory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("verba")
    private var files: FileManager { .default }

    init(directory: URL) {
        self.directory = directory
        try? files.createDirectory(at: directory, withIntermediateDirectories: true)
        reload()
        recoverAudio()
    }

    func audioURL(_ recording: Recording) -> URL {
        directory.appendingPathComponent(recording.audioFile)
    }

    private func markdownURL(_ name: String) -> URL {
        directory.appendingPathComponent(name + ".md")
    }

    /// Timings live in a hidden file, so the folder stays one note and its audio.
    private func sentencesURL(_ name: String) -> URL {
        directory.appendingPathComponent(".\(name).sentences.json")
    }

    /// Empty for recordings transcribed before timings were saved.
    func sentences(_ recording: Recording) -> [Meeting.Turn] {
        guard let data = try? Data(contentsOf: sentencesURL(recording.name)) else { return [] }
        return (try? JSONDecoder().decode([Meeting.Turn].self, from: data)) ?? []
    }

    func setSentences(_ sentences: [Meeting.Turn], for id: Recording.ID) {
        guard let recording = recordings.first(where: { $0.id == id }) else { return }
        try? JSONEncoder().encode(sentences).write(to: sentencesURL(recording.name), options: .atomic)
    }

    /// Picks up edits made to the files by hand or by another app.
    func reload() {
        let names = (try? files.contentsOfDirectory(atPath: directory.path)) ?? []
        var seen: Set<UUID> = []
        recordings = names.filter { $0.hasSuffix(".md") }.sorted().compactMap { file -> Recording? in
            guard let content = try? String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8),
                  let recording = Recording(markdown: content, name: String(file.dropLast(3))),
                  seen.insert(recording.id).inserted else { return nil }
            return recording
        }
        sort()
    }

    /// A free file name such as "2026-12-30 14.05.32" or "2026-12-30 14.05.32 Title".
    func freeName(for date: Date, title: String = "", keeping current: String? = nil) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:").union(.newlines).union(.controlCharacters)
        let clean = String(title.components(separatedBy: forbidden).joined(separator: " ").prefix(80))
            .trimmingCharacters(in: .whitespaces)
        let base = [Self.stamp.string(from: date), clean].filter { !$0.isEmpty }.joined(separator: " ")
        var name = base
        var n = 2
        while name != current, ["md", "caf", "m4a"].contains(where: {
            files.fileExists(atPath: directory.appendingPathComponent("\(name).\($0)").path)
        }) {
            name = "\(base) \(n)"
            n += 1
        }
        return name
    }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return formatter
    }()

    func add(_ recording: Recording) throws {
        try write(recording)
        recordings.append(recording)
        sort()
    }

    func update(_ id: Recording.ID, _ change: (inout Recording) -> Void) throws {
        guard let i = recordings.firstIndex(where: { $0.id == id }) else { return }
        change(&recordings[i])
        try write(recordings[i])
    }

    /// Every tag in use, alphabetically.
    var allTags: [String] {
        Recording.cleaned(recordings.flatMap(\.tags)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Sets the optional title and renames both files to match.
    func rename(_ id: Recording.ID, title: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = recordings.firstIndex(where: { $0.id == id }), recordings[i].title != title else { return }
        var recording = recordings[i]
        let old = recording.name
        recording.title = title
        recording.name = freeName(for: recording.date, title: title, keeping: old)
        if recording.name != old {
            let audio = audioURL(recording)
            if files.fileExists(atPath: audio.path) {
                let newAudio = "\(recording.name).\(audio.pathExtension)"
                try files.moveItem(at: audio, to: directory.appendingPathComponent(newAudio))
                recording.audioFile = newAudio
            }
            if let call = callAudioURL(recording), files.fileExists(atPath: call.path) {
                let newCall = "\(recording.name).call.\(call.pathExtension)"
                try files.moveItem(at: call, to: directory.appendingPathComponent(newCall))
                recording.callAudioFile = newCall
            }
            try files.moveItem(at: markdownURL(old), to: markdownURL(recording.name))
            try? files.moveItem(at: sentencesURL(old), to: sentencesURL(recording.name))
        }
        recordings[i] = recording
        try write(recording)
    }

    func callAudioURL(_ recording: Recording) -> URL? {
        recording.callAudioFile.isEmpty ? nil : directory.appendingPathComponent(recording.callAudioFile)
    }

    func delete(_ recording: Recording) {
        if !recording.audioFile.isEmpty { try? files.removeItem(at: audioURL(recording)) }
        if let call = callAudioURL(recording) { try? files.removeItem(at: call) }
        try? files.removeItem(at: markdownURL(recording.name))
        try? files.removeItem(at: sentencesURL(recording.name))
        recordings.removeAll { $0.id == recording.id }
    }

    /// Removes a recording nobody asked to keep. Its audio goes to the Trash, just in case.
    func discard(_ recording: Recording) {
        if !recording.audioFile.isEmpty { try? files.trashItem(at: audioURL(recording), resultingItemURL: nil) }
        if let call = callAudioURL(recording) { try? files.trashItem(at: call, resultingItemURL: nil) }
        try? files.removeItem(at: markdownURL(recording.name))
        try? files.removeItem(at: sentencesURL(recording.name))
        recordings.removeAll { $0.id == recording.id }
    }

    /// Takes the recordings to another folder. Everything is copied before any original is removed.
    func move(to target: URL) throws {
        guard target.standardizedFileURL != directory.standardizedFileURL else { return }
        try files.createDirectory(at: target, withIntermediateDirectories: true)
        try transfer(recordings, from: directory, to: target)
        directory = target
        reload()
        recoverAudio()
    }

    private func transfer(_ list: [Recording], from source: URL, to target: URL) throws {
        let previous = directory
        directory = target
        defer { directory = previous }
        var copied: [URL] = []
        var originals: [URL] = []
        do {
            for var recording in list {
                let audio = source.appendingPathComponent(recording.audioFile)
                let original = source.appendingPathComponent(recording.name + ".md")
                let timings = source.appendingPathComponent(".\(recording.name).sentences.json")
                recording.name = freeName(for: recording.date, title: recording.title)
                if !recording.audioFile.isEmpty && files.fileExists(atPath: audio.path) {
                    recording.audioFile = "\(recording.name).\(audio.pathExtension)"
                    try files.copyItem(at: audio, to: audioURL(recording))
                    copied.append(audioURL(recording))
                    originals.append(audio)
                }
                let call = source.appendingPathComponent(recording.callAudioFile)
                if !recording.callAudioFile.isEmpty && files.fileExists(atPath: call.path) {
                    recording.callAudioFile = "\(recording.name).call.\(call.pathExtension)"
                    let target = directory.appendingPathComponent(recording.callAudioFile)
                    try files.copyItem(at: call, to: target)
                    copied.append(target)
                    originals.append(call)
                }
                if files.fileExists(atPath: timings.path) {
                    try files.copyItem(at: timings, to: sentencesURL(recording.name))
                    copied.append(sentencesURL(recording.name))
                    originals.append(timings)
                }
                try write(recording)
                copied.append(markdownURL(recording.name))
                originals.append(original)
            }
        } catch {
            copied.forEach { try? files.removeItem(at: $0) }
            throw error
        }
        originals.forEach { try? files.removeItem(at: $0) }
    }

    /// Versions before 0.2 kept a JSON index in Application Support.
    func importLegacy(from old: URL) {
        struct Legacy: Decodable {
            var id: UUID
            var date: Date
            var duration: Double
            var text: String
            var language: String
            var audioFile: String
        }
        let index = old.appendingPathComponent("recordings.json")
        guard let data = try? Data(contentsOf: index),
              let list = try? JSONDecoder().decode([Legacy].self, from: data) else { return }
        let known = Set(recordings.map(\.id))
        let pending = list.filter { !known.contains($0.id) }.map {
            Recording(id: $0.id, date: $0.date, duration: $0.duration, text: $0.text,
                      language: $0.language, audioFile: $0.audioFile, name: "")
        }
        do {
            try transfer(pending, from: old, to: directory)
            try files.moveItem(at: index, to: old.appendingPathComponent("recordings-imported.json"))
            reload()
        } catch {
            // Left where it was; tried again at the next launch.
        }
    }

    /// Audio left behind by a crash mid-recording shows up so it can be transcribed.
    private func recoverAudio() {
        let known = Set(recordings.flatMap { [$0.audioFile, $0.callAudioFile] })
        let names = (try? files.contentsOfDirectory(atPath: directory.path)) ?? []
        for file in names where file.hasSuffix(".caf") && !file.hasSuffix(".call.caf") && !known.contains(file) {
            let name = String(file.dropLast(4))
            // Only files Verba named: the folder may hold other audio.
            guard let date = Self.stamp.date(from: String(name.prefix(19))) else { continue }
            let duration = AudioFiles.duration(directory.appendingPathComponent(file)) ?? 0
            var recording = Recording(date: date, duration: duration, audioFile: file, name: name)
            if names.contains("\(name).call.caf") { recording.callAudioFile = "\(name).call.caf" }
            try? add(recording)
        }
    }

    private func write(_ recording: Recording) throws {
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try recording.markdown.write(to: markdownURL(recording.name), atomically: true, encoding: .utf8)
    }

    private func sort() {
        recordings.sort { $0.date > $1.date }
    }
}
