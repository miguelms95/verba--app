import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case recordings = "Recordings"
    case settings = "Settings"
    var id: String { rawValue }
    var icon: String { self == .recordings ? "waveform" : "gearshape" }
    /// Pressed with ⌘.
    var key: Character { self == .recordings ? "1" : "2" }
}

struct MainView: View {
    let model: AppModel
    @State private var section = Section.recordings
    @State private var showsHints = false
    @State private var flagsMonitor: Any?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            Group {
                switch section {
                case .recordings: RecordingsView(model: model)
                case .settings: SettingsView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .font(.system(size: 13))
        .frame(minWidth: 760, minHeight: 460)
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
                        .font(.system(size: 15, weight: .semibold))
                }
                Text("Speak once. Paste anywhere.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
            ForEach(Section.allCases) { item in
                Button { section = item } label: {
                    HStack {
                        Label(item.rawValue, systemImage: item.icon)
                        Spacer()
                        if showsHints {
                            Text("⌘\(String(item.key))")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(section == item ? Color.primary.opacity(0.08) : .clear,
                                    in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(item.key), modifiers: .command)
            }
            Spacer()
            if !model.microphoneGranted || !model.accessibilityGranted {
                Button { section = .settings } label: {
                    Label("Permissions needed", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .modifier(PointingHandCursor())
                .padding(.horizontal, 8)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 44)
        .padding(.bottom, 12)
        .frame(width: 180)
        .background(.regularMaterial)
    }
}
