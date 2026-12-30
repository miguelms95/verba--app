import Foundation
import Observation

struct Recording: Identifiable, Codable, Hashable {
    var id = UUID()
    var date = Date()
    var duration: Double
    var text = ""
    var language = ""
    var audioFile: String

    var title: String {
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return first.isEmpty ? "No transcript" : first
    }
}

@MainActor @Observable
final class RecordingStore {
    private(set) var recordings: [Recording] = []

    let directory: URL
    private var index: URL { directory.appendingPathComponent("recordings.json") }

    init() {
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Verba")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
    }

    func audioURL(_ recording: Recording) -> URL {
        directory.appendingPathComponent(recording.audioFile)
    }

    func add(_ recording: Recording) {
        recordings.insert(recording, at: 0)
        save()
    }

    func update(_ id: Recording.ID, _ change: (inout Recording) -> Void) {
        guard let i = recordings.firstIndex(where: { $0.id == id }) else { return }
        change(&recordings[i])
        save()
    }

    func delete(_ recording: Recording) {
        try? FileManager.default.removeItem(at: audioURL(recording))
        recordings.removeAll { $0.id == recording.id }
        save()
    }

    private func load() {
        if let data = try? Data(contentsOf: index) {
            if let list = try? JSONDecoder().decode([Recording].self, from: data) {
                recordings = list
            } else {
                // Keep an unreadable index aside instead of overwriting it.
                try? FileManager.default.moveItem(at: index, to: directory.appendingPathComponent(
                    "recordings-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
            }
        }
        // Audio left behind by a crash mid-recording shows up so it can be transcribed.
        let known = Set(recordings.map(\.audioFile))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in files where name.hasSuffix(".caf") && !known.contains(name) {
            let url = directory.appendingPathComponent(name)
            let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            recordings.append(Recording(date: date, duration: AudioFiles.duration(url) ?? 0, audioFile: name))
        }
        recordings.sort { $0.date > $1.date }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(recordings) else { return }
        try? data.write(to: index, options: .atomic)
    }
}
