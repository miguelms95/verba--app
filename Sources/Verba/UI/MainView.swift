import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case recordings = "Recordings"
    case settings = "Settings"
    var id: String { rawValue }
    var icon: String { self == .recordings ? "waveform" : "gearshape" }
    /// Pressed with ⌘.
    var key: Character { self == .recordings ? "1" : "," }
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
                case .recordings: RecordingsView(model: model)
                case .settings: SettingsView(model: model)
                }
            }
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
                Text("Talk, don't type. Offline.")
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
                    Label("Version \(update.version) available", systemImage: "arrow.down.circle.fill")
                        .scaledFont(11)
                }
                .modifier(PointingHandCursor())
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
            if !model.microphoneGranted || !model.accessibilityGranted {
                Button { model.section = .settings } label: {
                    Label("Permissions needed", systemImage: "exclamationmark.triangle.fill")
                        .scaledFont(11)
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .modifier(PointingHandCursor())
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
            row(.settings)
        }
        .padding(.horizontal, 10)
        .padding(.top, 44)
        .padding(.bottom, 12)
        .frame(width: 180 * zoom)
    }
    private func row(_ item: Section) -> some View {
        Button { model.section = item } label: {
            HStack {
                Label(item.rawValue, systemImage: item.icon)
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
