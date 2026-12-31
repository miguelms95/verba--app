import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case recordings, help, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .help: tr("Help")
        case .recordings: tr("Recordings")
        case .settings: tr("Settings")
        }
    }
    var icon: String {
        switch self {
        case .help: "questionmark.circle"
        case .recordings: "waveform"
        case .settings: "gearshape"
        }
    }
    /// Pressed with ⌘.
    var key: Character {
        switch self {
        case .recordings: "1"
        case .help: "0"
        case .settings: ","
        }
    }
}

struct MainView: View {
    let model: AppModel
    @AppStorage(Zoom.key) private var zoom = 1.0
    @State private var showsHints = false
    @State private var dropTargeted = false
    @State private var flagsMonitor: Any?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            Group {
                switch model.section {
                case .help: HelpView(model: model)
                case .recordings: RecordingsView(model: model)
                case .settings: SettingsView(model: model)
                }
            }
            // Rebuilt when the language changes, so every text is looked up again.
            .id(model.appLanguage)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A light tint keeps text readable over busy wallpapers.
            .background(Color(nsColor: .textBackgroundColor).opacity(0.45))
        }
        // Set directly: the environment below doesn't reach this view's own modifiers.
        .font(.system(size: 13 * zoom))
        .environment(\.zoom, zoom)
        .frame(minWidth: 760, minHeight: 460)
        .background(TranslucentBackground())
        .overlay {
            if dropTargeted { DropHighlight().transition(.opacity.combined(with: .scale(scale: 1.03))) }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: dropTargeted)
        .overlay(FileDrop(isTargeted: $dropTargeted) { urls in
            model.section = .recordings
            model.importAudio(urls)
        })
        .ignoresSafeArea()
        .onAppear(perform: watchLeftCommand)
        .onDisappear {
            if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
            flagsMonitor = nil
            showsHints = false
        }
        // The release goes elsewhere after ⌘Tab.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            showsHints = false
        }
    }

    private func watchLeftCommand() {
        guard flagsMonitor == nil else { return }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            showsHints = UInt64(event.modifierFlags.rawValue) & Shortcut.Modifier.leftCommand.rawValue != 0
            return event
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    // The app icon has a transparent margin; pull it in to line up with the text.
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 30, height: 30)
                        .padding(-3)
                    Text("Verba")
                        .scaledFont(15, weight: .semibold)
                }
                Text(tr("Talk, don't type. Offline."))
                    .scaledFont(10.5)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
            row(.recordings)
            Spacer()
            if let update = model.availableUpdate {
                Link(destination: update.page) {
                    Label(tr("Version %@ available", update.version), systemImage: "arrow.down.circle.fill")
                        .scaledFont(11)
                }
                .modifier(PointingHandCursor())
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
            if !model.microphoneGranted || !model.accessibilityGranted {
                Button { model.section = .settings } label: {
                    Label(tr("Permissions needed"), systemImage: "exclamationmark.triangle.fill")
                        .scaledFont(11)
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .modifier(PointingHandCursor())
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
            row(.help)
            row(.settings)
        }
        .padding(.horizontal, 10)
        .padding(.top, 44)
        .padding(.bottom, 12)
        .frame(width: 180 * zoom)
        .id(model.appLanguage)
    }

    private func row(_ item: Section) -> some View {
        Button { model.section = item } label: {
            HStack {
                Label(item.title, systemImage: item.icon)
                Spacer()
                if showsHints {
                    Text("⌘\(String(item.key))")
                        .scaledFont(11, weight: .medium)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(model.section == item ? Color.primary.opacity(0.08) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(item.key), modifiers: .command)
    }
}
