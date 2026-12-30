import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            form
            footer
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Text("Everything runs on this Mac. Speech recognition by TinyASR (Apache 2.0).")
            HStack(spacing: 10) {
                Text("Author")
                link("miguelms.es", "https://miguelms.es")
                link("@miguelms_es", "https://x.com/miguelms_es")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.vertical, 14)
    }

    private var form: some View {
        Form {
            SwiftUI.Section("Transcription") {
                Picker("Language", selection: $model.language) {
                    ForEach(LanguageChoice.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Open Verba at login", isOn: $model.launchAtLogin)
            }
            SwiftUI.Section("Shortcuts") {
                ShortcutField(model: model, title: "Dictate at the cursor (hold)", action: .dictation)
                ShortcutField(model: model, title: "Start or stop a long recording", action: .longRecording)
                Button("Restore defaults", action: model.resetShortcuts)
            }
            SwiftUI.Section("Permissions") {
                permission("Microphone", detail: "To hear you", granted: model.microphoneGranted) {
                    model.requestMicrophone()
                }
                permission("Accessibility", detail: "For the shortcuts and pasting",
                           granted: model.accessibilityGranted) {
                    model.requestAccessibility()
                    model.openPrivacyPane("Privacy_Accessibility")
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(.top, 20)
    }

    private func link(_ title: String, _ address: String) -> some View {
        Link(title, destination: URL(string: address)!)
            .modifier(PointingHandCursor())
    }

    private func permission(_ name: String, detail: String, granted: Bool,
                            request: @escaping () -> Void) -> some View {
        LabeledContent {
            if granted {
                Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Allow…", action: request)
            }
        } label: {
            Text(name)
            Text(detail)
        }
    }
}

private struct PointingHandCursor: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.pointerStyle(.link)
        } else {
            content.onHover { $0 ? NSCursor.pointingHand.push() : NSCursor.pop() }
        }
    }
}
