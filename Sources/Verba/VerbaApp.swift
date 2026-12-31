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
            ZoomCommands(model: delegate.model)
            SettingsCommands(model: delegate.model)
            CommandGroup(after: .newItem) {
                Button(tr("Import Audio…")) { delegate.model.chooseAudioToImport() }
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
        let _ = model.appLanguage
        CommandGroup(replacing: .appSettings) {
            Button(tr("Settings…")) {
                model.section = .settings
                openWindow(id: "main")
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .help) {
            Button(tr("Verba Help")) {
                model.section = .help
                openWindow(id: "main")
            }
            .keyboardShortcut("0", modifiers: .command)
        }
    }
}

private struct MenuContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // Read so the menu is rebuilt when the language changes.
        let _ = model.appLanguage
        Button(tr("Open Verba")) { open(.recordings) }
            .keyboardShortcut("1", modifiers: .command)
        Button(tr("Settings…")) { open(.settings) }
            .keyboardShortcut(",", modifiers: .command)
        Divider()
        // Global shortcuts tell left from right ⌘, which a menu's own key column can't show.
        Button {} label: {
            Text(tr("Dictate at the Cursor"))
            Text(tr("Hold %@", model.shortcut(.dictation).label))
        }
        .disabled(true)
        if case .locked = model.phase {
            item(tr("Stop Recording"), model.shortcut(.longRecording).label) { model.stopLongRecording() }
            item(tr("Cancel Recording"), model.cancelShortcutLabel) { model.cancelRecording() }
        } else {
            item(tr("Record a Meeting"), model.shortcut(.longRecording).label) { model.toggleLongRecording() }
        }
        item(tr("Paste Last Dictation"), model.shortcut(.pasteLast).label) {
            // Lets the menu close first, so the keystroke reaches the app underneath.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { model.pasteLastDictation() }
        }
        .disabled(model.lastDictation == nil)
        Divider()
        Button(tr("Quit Verba")) { NSApp.terminate(nil) }.keyboardShortcut("q")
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
