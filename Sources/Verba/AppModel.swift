import AppKit
import UniformTypeIdentifiers
import ApplicationServices
import AVFoundation
import Observation
import ServiceManagement

@MainActor @Observable
final class AppModel {
    enum Phase: Equatable {
        case idle
        /// The dictation shortcut is held.
        case dictating
        /// Long recording, until Stop.
        case locked(Recording.ID)
    }

    enum ShortcutAction: String, CaseIterable {
        case dictation, longRecording, pasteLast
    }

    let store: RecordingStore
    /// The words so far, while recording.
    private(set) var liveText = ""
    var appLanguage: AppLanguage {
        didSet {
            L10n.use(appLanguage)
            updateStatus = ""
        }
    }
    var theme: Theme {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: "theme")
            theme.apply()
        }
    }
    var showsLiveText: Bool {
        didSet { UserDefaults.standard.set(showsLiveText, forKey: "liveText") }
    }
    private(set) var phase = Phase.idle {
        didSet {
            if phase == .idle {
                live.stop()
                liveText = ""
            }
            if case .locked = phase { hotkeys.isLongRecording = true } else { hotkeys.isLongRecording = false }
        }
    }
    /// Kept in memory only, to paste it again.
    private(set) var lastDictation: String?
    private(set) var startedAt = Date()
    private(set) var processing = 0
    private(set) var transcribing: Set<Recording.ID> = []
    private(set) var message: String?
    private(set) var microphoneGranted = false
    private(set) var accessibilityGranted = false

    var language: LanguageChoice {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") }
    }

    /// Names and terms to favour, one per line.
    var vocabulary: String {
        didSet { UserDefaults.standard.set(vocabulary, forKey: "vocabulary") }
    }

    /// "heard => written", one per line.
    var replacements: String {
        didSet { UserDefaults.standard.set(replacements, forKey: "replacements") }
    }

    /// The page shown in the main window.
    /// The first launch opens on Help, later ones on the recordings.
    var section = UserDefaults.standard.bool(forKey: "seenWelcome") ? Section.recordings : .help
    private(set) var pasteLastShortcut = AppModel.saved(.pasteLast)
    private(set) var dictationShortcut = AppModel.saved(.dictation)
    private(set) var longRecordingShortcut = AppModel.saved(.longRecording)
    /// The shortcut being typed in Settings; global shortcuts pause meanwhile.
    var capturing: ShortcutAction? {
        didSet { hotkeys.isSuspended = capturing != nil }
    }

    private let recorder = AudioRecorder()
    private let transcriber: Transcriber
    private let live: LiveTranscriber
    private let hotkeys = HotkeyMonitor()
    private var notch: NotchController?
    private var pendingFile: URL?
    private var pendingName = ""
    private var pendingCallFile: URL?
    /// SystemAudioTap, which needs macOS 14.2.
    private var callTap: AnyObject?
    private(set) var availableUpdate: Updates.Release?
    private(set) var updateStatus = ""

    var checksForUpdates: Bool {
        didSet {
            UserDefaults.standard.set(checksForUpdates, forKey: "checksForUpdates")
            if checksForUpdates { checkForUpdates() } else { availableUpdate = nil; updateStatus = "" }
        }
    }
    private var messageTask: Task<Void, Never>?

    var level: Float { recorder.level }

    init() {
        let custom = UserDefaults.standard.string(forKey: "storageFolder")
        store = RecordingStore(directory: custom.map { URL(fileURLWithPath: $0) } ?? RecordingStore.defaultDirectory)
        store.importLegacy(from: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Verba"))
        let transcriber = Transcriber()
        self.transcriber = transcriber
        live = LiveTranscriber(transcriber: transcriber)
        appLanguage = L10n.saved
        theme = UserDefaults.standard.string(forKey: "theme").flatMap(Theme.init) ?? .system
        showsLiveText = UserDefaults.standard.object(forKey: "liveText") as? Bool ?? true
        checksForUpdates = UserDefaults.standard.object(forKey: "checksForUpdates") as? Bool ?? true
        replacements = UserDefaults.standard.string(forKey: "replacements") ?? ""
        vocabulary = UserDefaults.standard.string(forKey: "vocabulary") ?? ""
        language = LanguageChoice(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .auto
    }

    func start() {
        theme.apply()
        UserDefaults.standard.set(true, forKey: "seenWelcome")
        notch = NotchController(model: self)
        transcriber.warmUp()
        hotkeys.dictation = dictationShortcut
        hotkeys.longRecording = longRecordingShortcut
        hotkeys.pasteLast = pasteLastShortcut
        hotkeys.onPasteLast = { [weak self] in MainActor.assumeIsolated { self?.pasteLastDictation() } }
        hotkeys.onCancelKey = { [weak self] in MainActor.assumeIsolated { self?.cancelRecording() } }
        hotkeys.onHoldStart = { [weak self] in MainActor.assumeIsolated { self?.beginDictation() } }
        hotkeys.onHoldEnd = { [weak self] in MainActor.assumeIsolated { self?.endDictation() } }
        hotkeys.onHoldCancel = { [weak self] in MainActor.assumeIsolated { self?.cancelDictation() } }
        hotkeys.onLockKey = { [weak self] in MainActor.assumeIsolated { self?.toggleLongRecording() } }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isBusy else { return }
                self.store.reload()
            }
        }
        if checksForUpdates { checkForUpdates() }
        Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                if self?.checksForUpdates == true { self?.checkForUpdates() }
            }
        }
        requestMicrophone()
        if !AXIsProcessTrusted() { requestAccessibility() }
        refreshPermissions()
        // Permissions are granted in System Settings, with no callback.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermissions() }
        }
    }

    // MARK: Shortcuts

    func shortcut(_ action: ShortcutAction) -> Shortcut {
        switch action {
        case .dictation: dictationShortcut
        case .longRecording: longRecordingShortcut
        case .pasteLast: pasteLastShortcut
        }
    }

    var cancelShortcutLabel: String {
        _ = (dictationShortcut, longRecordingShortcut)
        let modifiers = Shortcut(modifiers: hotkeys.cancelModifiers).label
        return "\(modifiers) + Esc"
    }

    /// Returns why the shortcut was rejected, or nil once saved.
    func setShortcut(_ shortcut: Shortcut, for action: ShortcutAction) -> String? {
        if action != .dictation && shortcut.key == nil { return tr("Add a key, such as ↓") }
        if !shortcut.isUsable { return tr("Include ⌘, ⌥, ⌃ or fn") }
        if shortcut.key == 53 { return tr("Esc is used to cancel") }
        let taken = ShortcutAction.allCases.filter { $0 != action }.contains {
            let other = self.shortcut($0)
            return shortcut.key == other.key && shortcut.modifiers == other.modifiers
        }
        if taken { return tr("Already in use") }
        assign(shortcut, to: action)
        UserDefaults.standard.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut.\(action.rawValue)")
        return nil
    }

    func resetShortcuts() {
        capturing = nil
        for action in ShortcutAction.allCases {
            UserDefaults.standard.removeObject(forKey: "shortcut.\(action.rawValue)")
            assign(Self.saved(action), to: action)
        }
    }

    private func assign(_ shortcut: Shortcut, to action: ShortcutAction) {
        switch action {
        case .dictation:
            dictationShortcut = shortcut
            hotkeys.dictation = shortcut
        case .longRecording:
            longRecordingShortcut = shortcut
            hotkeys.longRecording = shortcut
        case .pasteLast:
            pasteLastShortcut = shortcut
            hotkeys.pasteLast = shortcut
        }
    }

    private static func saved(_ action: ShortcutAction) -> Shortcut {
        if let data = UserDefaults.standard.data(forKey: "shortcut.\(action.rawValue)"),
           let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data) {
            return shortcut
        }
        switch action {
        case .dictation: return .dictationDefault
        case .longRecording: return .longRecordingDefault
        case .pasteLast: return .pasteLastDefault
        }
    }

    // MARK: Updates

    func checkForUpdates() {
        updateStatus = tr("Checking…")
        Task {
            do {
                availableUpdate = try await Updates.newerRelease()
                updateStatus = availableUpdate == nil ? tr("You're up to date") : ""
            } catch {
                updateStatus = tr("Could not check: %@", error.localizedDescription)
            }
        }
    }

    // MARK: Meeting

    static var canRecordMeetings: Bool {
        if #available(macOS 14.2, *) { true } else { false }
    }

    /// Also captures what the Mac plays, so a call is written down from both sides.
    private func startCallTap() {
        guard #available(macOS 14.2, *) else { return }
        let file = store.directory.appendingPathComponent("\(pendingName).call.caf")
        let tap = SystemAudioTap()
        do {
            try tap.start(writingTo: file)
            callTap = tap
            pendingCallFile = file
        } catch {
            try? FileManager.default.removeItem(at: file)
            show(error.localizedDescription)
        }
    }

    private func stopCallTap() {
        if #available(macOS 14.2, *) { (callTap as? SystemAudioTap)?.stop() }
        callTap = nil
    }

    // MARK: Paste again and cancel

    func pasteLastDictation() {
        guard let lastDictation else { return show(tr("No dictation yet")) }
        Paster.paste(lastDictation)
    }

    /// Throws away the recording in progress: nothing is pasted or added to the history.
    func cancelRecording() {
        switch phase {
        case .idle:
            break
        case .dictating:
            cancelDictation()
        case .locked:
            phase = .idle
            recorder.stop()
            stopCallTap()
            if let call = pendingCallFile { try? FileManager.default.trashItem(at: call, resultingItemURL: nil) }
            pendingCallFile = nil
            // To the Trash, not deleted: a long recording may be hard to repeat.
            if let file = pendingFile { try? FileManager.default.trashItem(at: file, resultingItemURL: nil) }
            pendingFile = nil
            show(tr("Discarded. Audio is in Trash"))
        }
    }

    // MARK: Import

    /// Copies audio or video files into the history and transcribes them.
    func importAudio(_ urls: [URL]) {
        Task {
            for url in urls {
                processing += 1
                notch?.update()
                let temporary = store.directory.appendingPathComponent(".import-\(UUID().uuidString).caf")
                do {
                    try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
                    try await Task.detached { try await AudioFiles.convert(url, to: temporary) }.value
                    let date = Date()
                    let title = url.deletingPathExtension().lastPathComponent
                    let name = store.freeName(for: date, title: title)
                    let file = store.directory.appendingPathComponent("\(name).caf")
                    try FileManager.default.moveItem(at: temporary, to: file)
                    let recording = Recording(date: date, duration: AudioFiles.duration(file) ?? 0, title: title,
                                              audioFile: file.lastPathComponent, name: name)
                    try store.add(recording)
                    transcribe(recording.id, language: language, discardIfEmpty: true)
                } catch {
                    try? FileManager.default.removeItem(at: temporary)
                    show(error.localizedDescription)
                }
                processing -= 1
                notch?.update()
            }
        }
    }

    func chooseAudioToImport() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        panel.allowsMultipleSelection = true
        panel.prompt = tr("Import")
        if panel.runModal() == .OK { importAudio(panel.urls) }
    }

    // MARK: Storage

    /// Recording or transcribing: the files must stay where they are.
    var isBusy: Bool { phase != .idle || processing > 0 }

    func setStorageFolder(_ url: URL) {
        guard !isBusy else { return }
        do {
            try store.move(to: url)
            UserDefaults.standard.set(url.path, forKey: "storageFolder")
        } catch {
            show(tr("Could not move recordings: %@", error.localizedDescription))
        }
    }

    /// Saves a transcript edited by hand.
    func setText(_ id: Recording.ID, _ text: String) {
        guard !transcribing.contains(id) else { return }
        do { try store.update(id) { $0.text = text } } catch { show(error.localizedDescription) }
    }

    func rename(_ id: Recording.ID, title: String) {
        guard !transcribing.contains(id) else { return }
        do { try store.rename(id, title: title) } catch { show(error.localizedDescription) }
    }

    // MARK: Permissions

    private func refreshPermissions() {
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        if microphone != microphoneGranted { microphoneGranted = microphone }
        let trusted = AXIsProcessTrusted()
        let ready = trusted && hotkeys.start()
        if ready != accessibilityGranted { accessibilityGranted = ready }
    }

    func requestMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        } else if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            openPrivacyPane("Privacy_Microphone")
        }
    }

    func requestAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    func openPrivacyPane(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                show(tr("Could not change login item: %@", error.localizedDescription))
            }
        }
    }

    // MARK: Dictation (held shortcut)

    private func beginDictation() {
        guard phase == .idle, startRecorder() else { return }
        phase = .dictating
        // A short delay keeps the notch quiet when the key is part of another shortcut.
        notch?.show(after: 0.2)
    }

    private func endDictation() {
        guard phase == .dictating else { return }
        phase = .idle
        let audio = recorder.stop()
        // A tap, not a dictation.
        guard Date().timeIntervalSince(startedAt) >= 0.3, !audio.samples.isEmpty else {
            notch?.update()
            return
        }
        processing += 1
        notch?.update()
        let choice = language
        let terms = vocabulary
        Task {
            do {
                let result = try await transcriber.transcribe(samples: audio.samples, language: choice,
                                                              vocabulary: terms)
                let text = Replacements(replacements).apply(result.text)
                if !text.isEmpty {
                    lastDictation = text
                    Paster.paste(text)
                }
            } catch {
                show(error.localizedDescription)
            }
            processing -= 1
            notch?.update()
        }
    }

    private func cancelDictation() {
        guard phase == .dictating else { return }
        phase = .idle
        recorder.stop()
        notch?.update()
    }

    // MARK: Long recording

    func toggleLongRecording() {
        switch phase {
        case .locked:
            stopLongRecording()
        case .idle:
            if startRecorder() { lock() }
        case .dictating:
            lock()
        }
    }

    private func lock() {
        let id = UUID()
        let name = store.freeName(for: startedAt)
        let file = store.directory.appendingPathComponent("\(name).caf")
        do {
            try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
            try recorder.persist(to: file)
        } catch {
            recorder.stop()
            phase = .idle
            show(error.localizedDescription)
            return
        }
        pendingFile = file
        pendingName = name
        phase = .locked(id)
        startCallTap()
        notch?.show(after: 0)
    }

    func stopLongRecording() {
        guard case .locked(let id) = phase, let file = pendingFile else { return }
        phase = .idle
        pendingFile = nil
        let duration = recorder.stop().duration
        stopCallTap()
        var recording = Recording(id: id, date: startedAt, duration: duration,
                                  audioFile: file.lastPathComponent, name: pendingName)
        recording.callAudioFile = pendingCallFile?.lastPathComponent ?? ""
        pendingCallFile = nil
        // Saved before transcribing, so a failure never loses the audio.
        do {
            try store.add(recording)
        } catch {
            // The audio is on disk and is picked up at the next launch.
            show(error.localizedDescription)
        }
        notch?.update()
        transcribe(id, language: language, discardIfEmpty: true)
    }

    /// Transcribes (or re-transcribes) a saved recording.
    /// `discardIfEmpty`: a new recording without any recognized text isn't kept.
    func transcribe(_ id: Recording.ID, language: LanguageChoice, discardIfEmpty: Bool = false) {
        guard let recording = store.recordings.first(where: { $0.id == id }),
              !transcribing.contains(id) else { return }
        transcribing.insert(id)
        processing += 1
        notch?.update()
        let url = store.audioURL(recording)
        let callURL = store.callAudioURL(recording)
        let terms = vocabulary
        Task {
            do {
                let next = try AudioFiles.reader(url)
                let result = try await transcriber.transcribe(language: language, vocabulary: terms, next: next)
                var text = result.text
                var callURL = callURL
                var sentences = Meeting.turns(result.words, speaker: "")
                if let silent = callURL {
                    let call = try await transcriber.transcribe(language: language, vocabulary: terms,
                                                                next: try AudioFiles.reader(silent))
                    if call.words.isEmpty {
                        // Nobody on the other side: a plain note, without speaker labels.
                        try? FileManager.default.removeItem(at: silent)
                        try store.update(id) { $0.callAudioFile = "" }
                        callURL = nil
                    } else {
                        sentences = Meeting.sentences(me: result.words, others: call.words)
                    }
                }
                let rules = Replacements(replacements)
                for i in sentences.indices { sentences[i].text = rules.apply(sentences[i].text) }
                // A meeting is rebuilt from its sentences, so rules never touch the speaker labels.
                text = callURL == nil ? rules.apply(text) : Meeting.transcript(sentences)
                if discardIfEmpty, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let empty = store.recordings.first(where: { $0.id == id }) {
                    store.discard(empty)
                    show(tr("No speech. Nothing saved"))
                    transcribing.remove(id)
                    processing -= 1
                    notch?.update()
                    return
                }
                try store.update(id) {
                    $0.text = text
                    $0.language = result.language
                }
                store.setSentences(sentences, for: id)
                if let callURL, callURL.pathExtension == "caf" {
                    let compressed = try await Task.detached { try AudioFiles.compress(callURL) }.value
                    try store.update(id) { $0.callAudioFile = compressed.lastPathComponent }
                }
                if url.pathExtension == "caf" {
                    let compressed = try await Task.detached { try AudioFiles.compress(url) }.value
                    try store.update(id) { $0.audioFile = compressed.lastPathComponent }
                }
            } catch {
                show(error.localizedDescription)
            }
            transcribing.remove(id)
            processing -= 1
            notch?.update()
        }
    }

    func addTag(_ tag: String, to ids: Set<Recording.ID>) {
        // Commas separate several; a tag already in use keeps its spelling.
        let new = tag.split(separator: ",").map(String.init)
        let known = store.allTags
        changeTags(ids) { tags in
            tags + Recording.cleaned(new).map { name in
                known.first { $0.caseInsensitiveCompare(name) == .orderedSame } ?? name
            }
        }
    }

    func removeTag(_ tag: String, from ids: Set<Recording.ID>) {
        changeTags(ids) { $0.filter { $0.caseInsensitiveCompare(tag) != .orderedSame } }
    }

    private func changeTags(_ ids: Set<Recording.ID>, _ change: ([String]) -> [String]) {
        for id in ids where !transcribing.contains(id) {
            do { try store.update(id) { $0.tags = Recording.cleaned(change($0.tags)) } }
            catch { show(error.localizedDescription) }
        }
    }

    func exportSubtitles(_ recording: Recording) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "srt") ?? .plainText]
        panel.nameFieldStringValue = recording.name + ".srt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Subtitles.srt(store.sentences(recording)).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            show(error.localizedDescription)
        }
    }

    func delete(_ recording: Recording) {
        guard !transcribing.contains(recording.id) else { return }
        store.delete(recording)
    }

    // MARK: Helpers

    private func startRecorder() -> Bool {
        guard microphoneGranted else {
            show(tr("Verba needs microphone access"))
            requestMicrophone()
            return false
        }
        startedAt = Date()
        message = nil
        liveText = ""
        if showsLiveText {
            let rules = Replacements(replacements)
            live.start(language: language, vocabulary: vocabulary) { [weak self] text in
                MainActor.assumeIsolated {
                    if self?.phase != .idle { self?.liveText = rules.apply(text) }
                }
            }
            recorder.onSamples = { [live] in live.feed($0) }
        } else {
            recorder.onSamples = nil
        }
        recorder.start { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.recorder.stop()
                self.stopCallTap()
                self.phase = .idle
                self.pendingFile = nil
                self.pendingCallFile = nil
                self.show(error.localizedDescription)
            }
        }
        return true
    }

    private func show(_ text: String) {
        message = text
        notch?.show(after: 0)
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            message = nil
            notch?.update()
        }
    }
}
