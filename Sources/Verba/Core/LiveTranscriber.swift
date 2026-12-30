import CTinyASR
import Foundation

/// Rough text while you're still speaking. The result that gets pasted or saved comes from
/// `Transcriber`'s full pass, which is more accurate.
final class LiveTranscriber: @unchecked Sendable {
    private let transcriber: Transcriber
    private let queue = DispatchQueue(label: "verba.live", qos: .userInitiated)
    private let lock = NSLock()
    private var generation = 0

    // Only touched on `queue`.
    private var session: OpaquePointer?
    private var audio: [Float] = []
    private var language = LanguageChoice.auto
    private var code = ""
    private var detections = 0
    private var vocabulary = ""
    private var committed: [String] = []
    private var pending: [String] = []
    private var onText: (String) -> Void = { _ in }

    /// Seconds of speech after which the language is guessed, then checked once more.
    private static let detectAt = [1.5, 5.0]
    private static let visibleWords = 60

    init(transcriber: Transcriber) {
        self.transcriber = transcriber
    }

    /// `onText` receives the latest words, on the main queue.
    func start(language: LanguageChoice, vocabulary: String, onText: @escaping (String) -> Void) {
        let current = advance()
        queue.async {
            self.reset()
            guard current == self.current else { return }
            self.language = language
            self.vocabulary = vocabulary
            self.onText = { text in
                DispatchQueue.main.async { if current == self.current { onText(text) } }
            }
        }
    }

    /// 16 kHz mono, as captured.
    func feed(_ samples: [Float]) {
        let current = current
        queue.async {
            if current == self.current { self.process(samples) }
        }
    }

    func stop() {
        _ = advance()
        queue.async { self.reset() }
    }

    private var current: Int { lock.withLock { generation } }

    private func advance() -> Int {
        lock.withLock {
            generation += 1
            return generation
        }
    }

    private func reset() {
        tinyasr_session_free(session)
        session = nil
        audio = []
        code = ""
        detections = 0
        committed = []
        pending = []
    }

    private func process(_ samples: [Float]) {
        // The language is fixed per session, so audio is kept until the last check.
        if language == .auto && detections < Self.detectAt.count {
            audio += samples
            guard Double(audio.count) >= Self.detectAt[detections] * 16_000 else {
                if session != nil { push(samples) }
                return
            }
            detections += 1
            let guess = transcriber.guessLanguage(audio)
            if guess != code || session == nil {
                // Start over in the right language and replay what was said.
                guard open(guess) else { return }
                push(audio)
            } else {
                push(samples)
            }
            if detections == Self.detectAt.count { audio = [] }
            return
        }
        if session == nil && !open(language == .auto ? code : language.rawValue) { return }
        push(samples)
    }

    private func open(_ language: String) -> Bool {
        tinyasr_session_free(session)
        session = nil
        committed = []
        pending = []
        guard let models = transcriber.loadedModels() else { return false }
        var error = [CChar](repeating: 0, count: 256)
        session = tinyasr_session_new(models, language, nil, 0, 0, &error, error.count)
        if session != nil && !vocabulary.isEmpty {
            tinyasr_session_set_context(session, vocabulary, nil, nil, 0)
        }
        code = language
        return session != nil
    }

    private struct Event: Decodable {
        struct Word: Decodable { let text: String }
        let type: String
        let words: [Word]?
        let open: [Word]?
        let tail: [Word]?
    }

    private func push(_ samples: [Float]) {
        guard let session else { return }
        let json = samples.withUnsafeBufferPointer { tinyasr_session_push(session, $0.baseAddress, $0.count) }
        guard let json, let events = try? JSONDecoder().decode(
            [Event].self, from: Data(bytes: json, count: strlen(json))), !events.isEmpty else { return }
        for event in events {
            switch event.type {
            case "commit": committed += event.words?.map(\.text) ?? []
            case "replace": committed = event.words?.map(\.text) ?? []
            case "partial": pending = ((event.open ?? []) + (event.tail ?? [])).map(\.text)
            default: continue
            }
            if event.type == "commit" { pending = [] }
        }
        committed = Array(committed.suffix(Self.visibleWords))
        let words = (committed + pending).filter { !$0.allSatisfy(\.isNewline) }
        onText(words.suffix(Self.visibleWords).joined(separator: " "))
    }
}
