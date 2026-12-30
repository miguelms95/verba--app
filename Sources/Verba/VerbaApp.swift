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
        .commands { ZoomCommands() }

        MenuBarExtra("Verba", systemImage: "waveform") {
            MenuContent(model: delegate.model)
        }
    }
}

private struct MenuContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Verba") {
            openWindow(id: "main")
            NSApp.activate()
        }
        if case .locked = model.phase {
            Button("Stop Recording") { model.stopLongRecording() }
        } else {
            Button("Start Long Recording") { model.toggleLongRecording() }
        }
        Divider()
        Button("Quit Verba") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
