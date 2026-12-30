import CTinyASR
import Foundation

enum LanguageChoice: String, CaseIterable, Identifiable {
    case auto, es, en
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: "Auto-detect"
        case .es: "Español"
        case .en: "English"
        }
    }
}

struct Transcript {
    var text: String
    var language: String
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

    private func load() throws {
        if models != nil { return }
        let dir = Self.modelsDirectory
        let path = { (name: String) in dir.appendingPathComponent(name).path }
        var err = [CChar](repeating: 0, count: 512)

        guard let m = tinyasr_load_file(path("en-es-it-pt.tzf"), path("silero_vad.onnx"), &err, err.count) else {
            throw TranscriberError(errorDescription: "Could not load the speech model: \(String(cString: err))")
        }
        _ = tinyasr_set_para_file(m, path("tinypar.tpar"), &err, err.count)

        var cores: Int32 = 4
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.perflevel0.physicalcpu", &cores, &size, nil, 0)
        tinyasr_set_threads(m, UInt32(max(1, min(cores, 8))))
        models = m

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
    func transcribe(language: LanguageChoice, next: @escaping () throws -> [Float]?) async throws -> Transcript {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try self.run(language: language, next: next) })
            }
        }
    }

    func transcribe(samples: [Float], language: LanguageChoice) async throws -> Transcript {
        var pending: [Float]? = samples
        return try await transcribe(language: language) {
            defer { pending = nil }
            return pending
        }
    }

    private func run(language: LanguageChoice, next: () throws -> [Float]?) throws -> Transcript {
        try load()

        // Buffer up to 30 s, enough for the language detector.
        var head: [Float] = []
        while head.count < 30 * Self.sampleRate, let chunk = try next() {
            head += chunk
        }
        let code = language == .auto ? detect(head) : language.rawValue
        lastLanguage = code

        var err = [CChar](repeating: 0, count: 512)
        guard let file = tinyasr_file_new(models, code, 0, &err, err.count) else {
            throw TranscriberError(errorDescription: String(cString: err))
        }
        defer { tinyasr_file_free(file) }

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

        return Transcript(text: Self.join(words), language: code)
    }

    private func detect(_ samples: [Float]) -> String {
        guard let lid, !samples.isEmpty else { return lastLanguage }
        var out = [CChar](repeating: 0, count: 32)
        var probability: Float = 0
        let found = samples.withUnsafeBufferPointer {
            tinylid_detect(lid, $0.baseAddress, $0.count, "es,en", &out, out.count, &probability)
        }
        guard found == 1 else { return lastLanguage }
        // Very short phrases are hard to tell apart: when unsure, stay with the previous language.
        if samples.count < 2 * Self.sampleRate && probability < 0.75 { return lastLanguage }
        return String(cString: out)
    }

    private struct Word: Decodable {
        let text: String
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
