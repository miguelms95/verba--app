import AppKit
import SwiftUI

/// Shows a shortcut; click it, then press the new keys. Esc cancels.
struct ShortcutField: View {
    let model: AppModel
    let title: String
    let action: AppModel.ShortcutAction

    @State private var monitor: Any?
    @State private var peak: UInt64 = 0
    @State private var problem: String?

    private var recording: Bool { monitor != nil }

    var body: some View {
        LabeledContent {
            Button(recording ? tr("Press keys…") : model.shortcut(action).label) {
                recording ? stop() : start()
            }
            .foregroundStyle(recording ? Color.accentColor : .primary)
        } label: {
            Text(title)
            if let problem {
                Text(problem).foregroundStyle(.orange)
            } else if recording {
                Text(tr("Esc to cancel"))
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
        .onChange(of: model.capturing) { _, capturing in
            if capturing != action { stop() }
        }
    }

    private func start() {
        problem = nil
        peak = 0
        model.capturing = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        if model.capturing == action { model.capturing = nil }
    }

    private func handle(_ event: NSEvent) {
        let held = Shortcut.modifiers(in: UInt64(event.modifierFlags.rawValue))
        if event.type == .keyDown {
            // `peak` only counts modifiers seen going down, so arrows and F-keys don't add fn.
            if event.keyCode == 53 && peak == 0 { return stop() }
            submit(Shortcut(modifiers: peak, key: Int64(event.keyCode), keyLabel: Shortcut.label(for: event)))
        } else if held != 0 {
            peak |= held
        } else if peak != 0 {
            // All modifiers released without a key.
            submit(Shortcut(modifiers: peak))
        }
    }

    private func submit(_ shortcut: Shortcut) {
        peak = 0
        if let error = model.setShortcut(shortcut, for: action) {
            problem = error
        } else {
            problem = nil
            stop()
        }
    }
}
