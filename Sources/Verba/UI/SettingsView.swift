import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            form.scaledFont(13)
            footer
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Text("Everything runs on this Mac. Speech recognition by TinyASR (Apache 2.0).")
            HStack(spacing: 10) {
                Text("Author")
                link("miguelms.es", "https://miguelms.es")
            }
        }
        .scaledFont(11)
        .foregroundStyle(.secondary)
        .padding(.vertical, 14)
    }

    private var form: some View {
        Form {
            SwiftUI.Section("Transcription") {
                Picker("Language", selection: $model.language) {
                    ForEach(LanguageChoice.allCases) { Text($0.label).tag($0) }
                }
                Picker("Theme", selection: $model.theme) {
                    ForEach(Theme.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Live text under the notch", isOn: $model.showsLiveText)
                Toggle("Open Verba at login", isOn: $model.launchAtLogin)
            }
            SwiftUI.Section("Shortcuts") {
                ShortcutField(model: model, title: "Dictate at the cursor (hold)", action: .dictation)
                ShortcutField(model: model, title: "Start or stop a meeting", action: .longRecording)
                ShortcutField(model: model, title: "Paste the last dictation again", action: .pasteLast)
                LabeledContent("Cancel a recording", value: model.cancelShortcutLabel)
                Button("Restore defaults", action: model.resetShortcuts)
            }
            SwiftUI.Section("Dictionary") {
                TextEditor(text: $model.vocabulary)
                    .scaledFont(13)
                    .scrollContentBackground(.hidden)
                    .frame(height: 90)
                Text("Names, brands and jargon, one per line (up to 32). They nudge the recognition; they aren't guaranteed.")
                    .foregroundStyle(.secondary)
            }
            SwiftUI.Section("Storage") {
                LabeledContent {
                    Button("Show in Finder") { NSWorkspace.shared.open(model.store.directory) }
                } label: {
                    Text("Recordings folder")
                    Text((model.store.directory.path as NSString).abbreviatingWithTildeInPath)
                }
                HStack {
                    Button("Choose Folder…", action: chooseFolder)
                    if model.store.directory.standardizedFileURL != RecordingStore.defaultDirectory.standardizedFileURL {
                        Button("Use ~/verba") { model.setStorageFolder(RecordingStore.defaultDirectory) }
                    }
                }
                .disabled(model.isBusy)
            }
            SwiftUI.Section("Updates") {
                Toggle(isOn: $model.checksForUpdates) {
                    Text("Check for new versions")
                    Text("Asks GitHub once a day. Nothing about you or your recordings is sent.")
                }
                LabeledContent {
                    if let update = model.availableUpdate {
                        Link("Download \(update.version)", destination: update.page)
                            .modifier(PointingHandCursor())
                    } else {
                        Button("Check Now", action: model.checkForUpdates)
                    }
                } label: {
                    Text("Version \(Updates.currentVersion)")
                    if !model.updateStatus.isEmpty { Text(model.updateStatus) }
                }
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

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        panel.message = "Your recordings will be moved to this folder."
        panel.directoryURL = model.store.directory
        if panel.runModal() == .OK, let url = panel.url { model.setStorageFolder(url) }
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

struct PointingHandCursor: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.pointerStyle(.link)
        } else {
            content.onHover { $0 ? NSCursor.pointingHand.push() : NSCursor.pop() }
        }
    }
}
