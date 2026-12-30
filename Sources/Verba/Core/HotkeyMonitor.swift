import AppKit

/// Global shortcuts through an event tap (needs the Accessibility permission).
///  - dictation: active while held
///  - long recording: press to start, press again to stop
///  - paste the last dictation again
///  - Esc with the long recording's modifiers: discard the recording
final class HotkeyMonitor {
    var onHoldStart: () -> Void = {}
    var onHoldEnd: () -> Void = {}
    var onHoldCancel: () -> Void = {}
    var onLockKey: () -> Void = {}
    var onPasteLast: () -> Void = {}
    var onCancelKey: () -> Void = {}

    var dictation = Shortcut.dictationDefault
    var longRecording = Shortcut.longRecordingDefault
    var pasteLast = Shortcut.pasteLastDefault
    var isLongRecording = false

    /// Held with Esc to cancel. Plain Esc is left alone: it would end a meeting by accident.
    var cancelModifiers: UInt64 {
        [longRecording.modifiers, dictation.modifiers].first { $0 != 0 } ?? Shortcut.Modifier.rightCommand.rawValue
    }
    /// Set while a new shortcut is being typed in Settings.
    var isSuspended = false {
        didSet { if isSuspended && holding { finish(onHoldCancel) } }
    }

    private var tap: CFMachPort?
    private var holding = false
    /// Modifiers currently down.
    private var held: UInt64 = 0
    /// Keys whose press was swallowed, so repeats and release are swallowed too.
    private var swallowed: Set<Int64> = []

    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, info in
            let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(info!).takeUnretainedValue()
            return monitor.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask, callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        return true
    }

    /// Returns true to swallow the event. Callbacks are dispatched so the tap returns immediately.
    func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // A release may have been missed.
            if holding { finish(onHoldCancel) }
            held = 0
            swallowed = []
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == Paster.eventTag { return false }
        let key = event.getIntegerValueField(.keyboardEventKeycode)

        if type == .flagsChanged {
            let previous = held
            held = Shortcut.modifiers(in: event.flags.rawValue)
            if isSuspended { return false }
            if holding {
                if held & dictation.modifiers != dictation.modifiers {
                    finish(onHoldEnd)
                } else if held != dictation.modifiers {
                    finish(onHoldCancel)
                }
            } else if dictation.key == nil, held == dictation.modifiers, previous & ~held == 0, previous != held {
                // Reached by pressing, not by letting go of an extra modifier.
                begin()
            }
            return false
        }
        if isSuspended { return false }

        switch type {
        case .keyDown:
            if swallowed.contains(key) { return true }
            let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if !repeated && key == 53 && ((holding && held == dictation.modifiers)
                || (isLongRecording && held == cancelModifiers)) {
                holding = false
                swallowed.insert(key)
                DispatchQueue.main.async(execute: onCancelKey)
                return true
            }
            if !repeated && key == pasteLast.key && held == pasteLast.modifiers {
                if holding { finish(onHoldCancel) }
                swallowed.insert(key)
                DispatchQueue.main.async(execute: onPasteLast)
                return true
            }
            if !repeated && key == longRecording.key && held == longRecording.modifiers {
                holding = false
                swallowed.insert(key)
                DispatchQueue.main.async(execute: onLockKey)
                return true
            }
            if !repeated && key == dictation.key && held == dictation.modifiers {
                swallowed.insert(key)
                begin()
                return true
            }
            // Any other key means a normal shortcut such as ⌘C.
            if holding { finish(onHoldCancel) }
        case .keyUp:
            if swallowed.remove(key) != nil {
                if holding && key == dictation.key { finish(onHoldEnd) }
                return true
            }
        case .leftMouseDown, .rightMouseDown:
            if holding { finish(onHoldCancel) }
        default:
            break
        }
        return false
    }

    private func begin() {
        holding = true
        DispatchQueue.main.async(execute: onHoldStart)
    }

    private func finish(_ action: @escaping () -> Void) {
        holding = false
        DispatchQueue.main.async(execute: action)
    }
}
