import CTinyASR
import Foundation

enum LanguageChoice: String, CaseIterable, Identifiable {
    case auto, es, en
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: tr("Auto-detect")
        case .es: "Español"
        case .en: "English"
        }
    }
}

struct Transcript {
    struct Word {
        var text: String
        var start: Double
        var end: Double
        /// Written without a space before it.
        var join: Bool
    }

    var text: String
    var language: String
    var words: [Word] = []
}

struct TranscriberError: LocalizedError {
    let errorDescription: String?
}

/// TinyASR wrapper. The C objects aren't thread-safe, so everything runs on one high-priority queue.
final class Transcriber: @unchecked Sendable {
    private let queue = DispatchQueue(label: "verba.transcriber", qos: .userInitiated)
    private var models: OpaquePointer?
    private var lid: OpaquePointer?
    private var lastLanguage = "es"
    /// What the live preview may use from its own thread: set once loading finishes.
    private let shared = NSLock()
    private var ready: (models: OpaquePointer, lid: OpaquePointer?, language: String)?

    static let sampleRate = 16_000

    private static var modelsDirectory: URL {
        if let path = ProcessInfo.processInfo.environment["VERBA_MODELS"] {
            return URL(fileURLWithPath: path)
        }
        return Bundle.main.resourceURL!.appendingPathComponent("Models")
    }

    /// Loads the models ahead of the first dictation.
    func warmUp() {
        queue.async { try? self.load() }
    }

    /// The models can serve several sessions at once, each on its own thread.
    func loadedModels() -> OpaquePointer? {
        shared.withLock { ready?.models }
    }

    /// Spanish or English; falls back to the language of the last transcript.
    func guessLanguage(_ samples: [Float]) -> String {
        guard let state = shared.withLock({ ready }) else { return "es" }
        return Self.detect(samples, lid: state.lid, fallback: state.language)
    }

    private func load() throws {
        if models != nil { return }
        let dir = Self.modelsDirectory
        let path = { (name: String) in dir.appendingPathComponent(name).path }
        var err = [CChar](repeating: 0, count: 512)

        guard let m = tinyasr_load_file(path("en-es-it-pt.tzf"), path("silero_vad.onnx"), &err, err.count) else {
            throw TranscriberError(errorDescription: tr("Could not load the speech model: %@", String(cString: err)))
        }
        _ = tinyasr_set_para_file(m, path("tinypar.tpar"), &err, err.count)

        var cores: Int32 = 4
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0)
        tinyasr_set_threads(m, UInt32(max(1, min(cores, 8))))
        models = m

        defer { shared.withLock { ready = (m, lid, lastLanguage) } }

        // Without the detector, "auto" falls back to the last language used.
        if let data = try? Data(contentsOf: dir.appendingPathComponent("tinylid.bin")),
           let vad = try? Data(contentsOf: dir.appendingPathComponent("silero_vad.onnx")) {
            lid = data.withUnsafeBytes { tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, data.count) }
            if let lid {
                _ = vad.withUnsafeBytes { tinylid_set_vad(lid, $0.bindMemory(to: UInt8.self).baseAddress, vad.count) }
            }
        }
    }

    /// `next` returns successive chunks of 16 kHz mono audio, then nil.
    /// `vocabulary`: names and terms to favour, separated by spaces or new lines.
    func transcribe(language: LanguageChoice, vocabulary: String = "",
                    next: @escaping () throws -> [Float]?) async throws -> Transcript {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try self.run(language: language, vocabulary: vocabulary, next: next) })
            }
        }
    }

    func transcribe(samples: [Float], language: LanguageChoice, vocabulary: String = "") async throws -> Transcript {
        var pending: [Float]? = samples
        return try await transcribe(language: language, vocabulary: vocabulary) {
            defer { pending = nil }
            return pending
        }
    }

    private func run(language: LanguageChoice, vocabulary: String,
                     next: () throws -> [Float]?) throws -> Transcript {
        try load()

        // Buffer up to 30 s, enough for the language detector.
        var head: [Float] = []
        while head.count < 30 * Self.sampleRate, let chunk = try next() {
            head += chunk
        }
        let code = language == .auto ? Self.detect(head, lid: lid, fallback: lastLanguage) : language.rawValue
        lastLanguage = code
        shared.withLock { ready?.language = code }

        var err = [CChar](repeating: 0, count: 512)
        guard let file = tinyasr_file_new(models, code, 0, &err, err.count) else {
            throw TranscriberError(errorDescription: String(cString: err))
        }
        defer { tinyasr_file_free(file) }
        if !vocabulary.isEmpty {
            // Passed as the "title", the library's highest priority. It keeps up to 32 terms.
            tinyasr_file_set_context(file, vocabulary, nil, nil, 0)
        }

        var words: [Word] = []
        func drain() {
            while let json = tinyasr_file_next(file) {
                let data = Data(bytes: json, count: strlen(json))
                words += (try? JSONDecoder().decode([Word].self, from: data)) ?? []
            }
        }
        func push(_ samples: [Float]) {
            samples.withUnsafeBufferPointer { tinyasr_file_push(file, $0.baseAddress, $0.count) }
            drain()
        }

        push(head)
        while let chunk = try next() { push(chunk) }
        tinyasr_file_finish(file)
        drain()

        return Transcript(text: Self.join(words), language: code, words: words.map {
            Transcript.Word(text: $0.text, start: $0.start, end: $0.end, join: $0.join == true)
        })
    }

    private static func detect(_ samples: [Float], lid: OpaquePointer?, fallback: String) -> String {
        guard let lid, !samples.isEmpty else { return fallback }
        var out = [CChar](repeating: 0, count: 32)
        var probability: Float = 0
        let found = samples.withUnsafeBufferPointer {
            tinylid_detect(lid, $0.baseAddress, $0.count, "es,en", &out, out.count, &probability)
        }
        guard found == 1 else { return fallback }
        // Very short phrases are hard to tell apart: when unsure, stay with the previous language.
        if samples.count < 2 * sampleRate && probability < 0.75 { return fallback }
        return String(cString: out)
    }

    private struct Word: Decodable {
        let text: String
        let start: Double
        let end: Double
        let join: Bool?
    }

    private static func join(_ words: [Word]) -> String {
        var text = ""
        for word in words {
            if word.text.allSatisfy(\.isNewline) {
                text += word.text
            } else {
                if !text.isEmpty && text.last?.isNewline == false && word.join != true { text += " " }
                text += word.text
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
