import AVFoundation
import Combine
import SwiftUI

struct RecordingsView: View {
    let model: AppModel
    @State private var selection: Recording.ID?
    @State private var search = ""
    @State private var pendingDelete: Recording?
    @State private var keyMonitor: Any?

    private var filtered: [Recording] {
        search.isEmpty ? model.store.recordings
            : model.store.recordings.filter {
                $0.text.localizedStandardContains(search) || $0.title.localizedStandardContains(search)
            }
    }

    private var days: [(day: Date, items: [Recording])] {
        Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        content
            .confirmationDialog("Delete this recording and its audio?",
                                isPresented: Binding(get: { pendingDelete != nil },
                                                     set: { if !$0 { pendingDelete = nil } }),
                                presenting: pendingDelete) { recording in
                Button("Delete", role: .destructive) { delete(recording) }
            } message: { recording in
                Text("“\(recording.displayTitle)” · \(recording.date.formatted(date: .abbreviated, time: .shortened))")
            }
            .onAppear(perform: watchDeleteKey)
            .onDisappear {
                if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
                keyMonitor = nil
            }
    }

    private func askToDelete(_ recording: Recording) {
        guard !model.transcribing.contains(recording.id) else { return }
        pendingDelete = recording
    }

    /// Deletes and moves the selection to the neighbouring row.
    private func delete(_ recording: Recording) {
        let items = filtered
        if selected?.id == recording.id, let i = items.firstIndex(of: recording) {
            selection = i + 1 < items.count ? items[i + 1].id : (i > 0 ? items[i - 1].id : nil)
        }
        model.delete(recording)
    }

    /// ⌫ / ⌦ on the selected recording. Left alone while typing in the search field.
    private func watchDeleteKey() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 51 || event.keyCode == 117,
                  let window = event.window, window.sheetParent == nil, window.attachedSheet == nil,
                  !(window.firstResponder is NSText),
                  let selected else { return event }
            askToDelete(selected)
            return nil
        }
    }

    @ViewBuilder private var content: some View {
        if model.store.recordings.isEmpty {
            ContentUnavailableView {
                Label("No recordings yet", systemImage: "waveform")
            } description: {
                Text("Press \(model.longRecordingShortcut.label) to start a long recording.\nHold \(model.dictationShortcut.label) to dictate where your cursor is.")
            }
        } else {
            HStack(spacing: 0) {
                list.frame(width: 260)
                Divider()
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $search).textFieldStyle(.plain)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(days, id: \.day) { group in
                        Text(dayTitle(group.day))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, 10)
                            .padding(.bottom, 3)
                        ForEach(group.items) { row($0) }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
            }
        }
    }

    private var selected: Recording? {
        filtered.first { $0.id == selection } ?? filtered.first
    }

    private func row(_ recording: Recording) -> some View {
        Button {
            selection = recording.id
            // Leave the search field, so ⌫ applies to the row.
            NSApp.keyWindow?.makeFirstResponder(nil)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.transcribing.contains(recording.id) ? "Transcribing…" : recording.displayTitle)
                    .lineLimit(1)
                Text("\(recording.date.formatted(date: .omitted, time: .shortened)) · \(formatDuration(recording.duration))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(selected?.id == recording.id ? Color.primary.opacity(0.08) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Copy text") { Paster.copy(recording.text) }
            Button("Delete…", role: .destructive) { askToDelete(recording) }
        }
    }

    @ViewBuilder private var detail: some View {
        if let selected {
            RecordingDetail(model: model, recording: selected) { askToDelete(selected) }.id(selected.id)
        } else {
            Text("No matches").foregroundStyle(.secondary)
        }
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.day().month(.wide).year())
    }
}

private struct RecordingDetail: View {
    let model: AppModel
    let recording: Recording
    let onDelete: () -> Void
    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var title = ""
    @FocusState private var titleFocused: Bool

    private let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
    private var busy: Bool { model.transcribing.contains(recording.id) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("\(recording.date.formatted(date: .abbreviated, time: .shortened)) · \(formatDuration(recording.duration))\(recording.language.isEmpty ? "" : " · " + recording.language.uppercased())")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                iconButton(playing ? "pause" : "play", help: playing ? "Pause" : "Play audio", action: togglePlay)
                iconButton("doc.on.doc", help: "Copy text") { Paster.copy(recording.text) }
                Menu {
                    Button("Auto-detect") { model.transcribe(recording.id, language: .auto) }
                    Button("Español") { model.transcribe(recording.id, language: .es) }
                    Button("English") { model.transcribe(recording.id, language: .en) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Transcribe again")
                .disabled(busy)
                iconButton("trash", help: "Delete (⌫)", action: onDelete)
                    .disabled(busy)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            Divider()
            TextField("Add a title", text: $title)
                .textFieldStyle(.plain)
                .font(.system(size: 18, weight: .semibold))
                .focused($titleFocused)
                .onSubmit { titleFocused = false }
                .disabled(busy)
                .padding(.horizontal, 24)
                .padding(.top, 20)
            if busy {
                ProgressView("Transcribing…").controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Text(recording.text.isEmpty ? "No transcript. Use ↻ to transcribe." : recording.text)
                        .font(.system(size: 14))
                        .lineSpacing(5)
                        .textSelection(.enabled)
                        .frame(maxWidth: 640, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                }
            }
        }
        .onReceive(tick) { _ in
            if playing, player?.isPlaying != true { playing = false }
        }
        .onAppear { title = recording.title }
        .onChange(of: recording.title) { _, new in title = new }
        .onChange(of: titleFocused) { _, focused in
            if !focused { model.rename(recording.id, title: title) }
        }
        .onDisappear {
            player?.stop()
            // Only when edited here, so a change made in another app isn't undone.
            if titleFocused { model.rename(recording.id, title: title) }
        }
    }

    private func togglePlay() {
        if playing {
            player?.pause()
            playing = false
            return
        }
        let url = model.store.audioURL(recording)
        if player?.url != url { player = try? AVAudioPlayer(contentsOf: url) }
        playing = player?.play() ?? false
    }

    private func iconButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 26, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}
