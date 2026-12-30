import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }

    // Shortcuts keep working with the window closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Don't lose a long recording in progress: it is saved and picked up next time.
        model.stopLongRecording()
        return .terminateNow
    }
}

struct VerbaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Verba", id: "main") {
            MainView(model: delegate.model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 760)
        .commands {
            ZoomCommands()
            SettingsCommands(model: delegate.model)
            CommandGroup(after: .newItem) {
                Button("Import Audio…") { delegate.model.chooseAudioToImport() }
                    .keyboardShortcut("o", modifiers: .command)
            }
        }

        MenuBarExtra("Verba", systemImage: "waveform") {
            MenuContent(model: delegate.model)
        }
    }
}

/// ⌘, in the app menu.
private struct SettingsCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                model.section = .settings
                openWindow(id: "main")
            }
            .keyboardShortcut(",", modifiers: .command)
        }
    }
}

private struct MenuContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Verba") { open(.recordings) }
            .keyboardShortcut("1", modifiers: .command)
        Button("Settings…") { open(.settings) }
            .keyboardShortcut(",", modifiers: .command)
        Divider()
        // Global shortcuts tell left from right ⌘, which a menu's own key column can't show.
        Button {} label: {
            Text("Dictate at the Cursor")
            Text("Hold \(model.shortcut(.dictation).label)")
        }
        .disabled(true)
        if case .locked = model.phase {
            item("Stop Recording", model.shortcut(.longRecording).label) { model.stopLongRecording() }
            item("Cancel Recording", model.cancelShortcutLabel) { model.cancelRecording() }
        } else {
            item("Record a Meeting", model.shortcut(.longRecording).label) { model.toggleLongRecording() }
        }
        item("Paste Last Dictation", model.shortcut(.pasteLast).label) {
            // Lets the menu close first, so the keystroke reaches the app underneath.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { model.pasteLastDictation() }
        }
        .disabled(model.lastDictation == nil)
        Divider()
        Button("Quit Verba") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func item(_ title: String, _ shortcut: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
            Text(shortcut)
        }
    }

    private func open(_ section: Section) {
        model.section = section
        openWindow(id: "main")
        NSApp.activate()
    }
}
