import AppKit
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

    enum ShortcutAction: String {
        case dictation, longRecording
    }

    let store: RecordingStore
    private(set) var phase = Phase.idle
    private(set) var startedAt = Date()
    private(set) var processing = 0
    private(set) var transcribing: Set<Recording.ID> = []
    private(set) var message: String?
    private(set) var microphoneGranted = false
    private(set) var accessibilityGranted = false

    var language: LanguageChoice {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") }
    }

    private(set) var dictationShortcut = AppModel.saved(.dictation)
    private(set) var longRecordingShortcut = AppModel.saved(.longRecording)
    /// The shortcut being typed in Settings; global shortcuts pause meanwhile.
    var capturing: ShortcutAction? {
        didSet { hotkeys.isSuspended = capturing != nil }
    }

    private let recorder = AudioRecorder()
    private let transcriber = Transcriber()
    private let hotkeys = HotkeyMonitor()
    private var notch: NotchController?
    private var pendingFile: URL?
    private var pendingName = ""
    private var messageTask: Task<Void, Never>?

    var level: Float { recorder.level }

    init() {
        let custom = UserDefaults.standard.string(forKey: "storageFolder")
        store = RecordingStore(directory: custom.map { URL(fileURLWithPath: $0) } ?? RecordingStore.defaultDirectory)
        store.importLegacy(from: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Verba"))
        language = LanguageChoice(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .auto
    }

    func start() {
        notch = NotchController(model: self)
        transcriber.warmUp()
        hotkeys.dictation = dictationShortcut
        hotkeys.longRecording = longRecordingShortcut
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
        action == .dictation ? dictationShortcut : longRecordingShortcut
    }

    /// Returns why the shortcut was rejected, or nil once saved.
    func setShortcut(_ shortcut: Shortcut, for action: ShortcutAction) -> String? {
        if action == .longRecording && shortcut.key == nil { return "Add a key, such as ↓" }
        if !shortcut.isUsable { return "Include ⌘, ⌥, ⌃ or fn" }
        let other = self.shortcut(action == .dictation ? .longRecording : .dictation)
        if shortcut.key == other.key && shortcut.modifiers == other.modifiers { return "Already in use" }
        if action == .dictation {
            dictationShortcut = shortcut
            hotkeys.dictation = shortcut
        } else {
            longRecordingShortcut = shortcut
            hotkeys.longRecording = shortcut
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut.\(action.rawValue)")
        return nil
    }

    func resetShortcuts() {
        capturing = nil
        for action in [ShortcutAction.dictation, .longRecording] {
            UserDefaults.standard.removeObject(forKey: "shortcut.\(action.rawValue)")
        }
        dictationShortcut = .dictationDefault
        longRecordingShortcut = .longRecordingDefault
        hotkeys.dictation = dictationShortcut
        hotkeys.longRecording = longRecordingShortcut
    }

    private static func saved(_ action: ShortcutAction) -> Shortcut {
        if let data = UserDefaults.standard.data(forKey: "shortcut.\(action.rawValue)"),
           let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data) {
            return shortcut
        }
        return action == .dictation ? .dictationDefault : .longRecordingDefault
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
            show("Could not move recordings: \(error.localizedDescription)")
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
                show("Could not change login item: \(error.localizedDescription)")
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
        Task {
            do {
                let result = try await transcriber.transcribe(samples: audio.samples, language: choice)
                if !result.text.isEmpty { Paster.paste(result.text) }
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
        notch?.show(after: 0)
    }

    func stopLongRecording() {
        guard case .locked(let id) = phase, let file = pendingFile else { return }
        phase = .idle
        pendingFile = nil
        let duration = recorder.stop().duration
        // Saved before transcribing, so a failure never loses the audio.
        do {
            try store.add(Recording(id: id, date: startedAt, duration: duration,
                                    audioFile: file.lastPathComponent, name: pendingName))
        } catch {
            // The audio is on disk and is picked up at the next launch.
            show(error.localizedDescription)
        }
        notch?.update()
        transcribe(id, language: language)
    }

    /// Transcribes (or re-transcribes) a saved recording.
    func transcribe(_ id: Recording.ID, language: LanguageChoice) {
        guard let recording = store.recordings.first(where: { $0.id == id }),
              !transcribing.contains(id) else { return }
        transcribing.insert(id)
        processing += 1
        notch?.update()
        let url = store.audioURL(recording)
        Task {
            do {
                let next = try AudioFiles.reader(url)
                let result = try await transcriber.transcribe(language: language, next: next)
                try store.update(id) {
                    $0.text = result.text
                    $0.language = result.language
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

    func delete(_ recording: Recording) {
        guard !transcribing.contains(recording.id) else { return }
        store.delete(recording)
    }

    // MARK: Helpers

    private func startRecorder() -> Bool {
        guard microphoneGranted else {
            show("Verba needs microphone access")
            requestMicrophone()
            return false
        }
        startedAt = Date()
        message = nil
        recorder.start { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.recorder.stop()
                self.phase = .idle
                self.pendingFile = nil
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
