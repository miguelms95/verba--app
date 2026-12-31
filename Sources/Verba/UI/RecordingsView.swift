import AVFoundation
import Combine
import SwiftUI

struct RecordingsView: View {
    let model: AppModel
    @Environment(\.zoom) private var zoom
    @State private var selection: Recording.ID?
    /// Two or more rows picked with ⌘ or ⇧ click; empty the rest of the time.
    @State private var marked: Set<Recording.ID> = []
    @State private var search = ""
    @State private var tagFilter: String?
    /// Empty when no confirmation is showing.
    @State private var pendingDelete: [Recording] = []
    /// A title being typed, shown in the list before the files are renamed.
    @State private var typing: (id: Recording.ID, title: String)?
    @State private var keyMonitor: Any?

    private var filtered: [Recording] {
        model.store.recordings.filter { recording in
            (tagFilter.map { recording.tags.contains($0) } ?? true)
                && (search.isEmpty || recording.text.localizedStandardContains(search)
                    || recording.title.localizedStandardContains(search)
                    || recording.tags.contains { $0.localizedStandardContains(search) })
        }
    }

    private var days: [(day: Date, items: [Recording])] {
        Dictionary(grouping: filtered) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        content
            .confirmationDialog(pendingDelete.count > 1 ? tr("Delete %d recordings and their audio?", pendingDelete.count)
                                    : tr("Delete this recording and its audio?"),
                                isPresented: Binding(get: { !pendingDelete.isEmpty },
                                                     set: { if !$0 { pendingDelete = [] } }),
                                presenting: pendingDelete) { recordings in
                Button(tr("Delete"), role: .destructive) { delete(recordings) }
            } message: { recordings in
                if let recording = recordings.first, recordings.count == 1 {
                    Text("“\(recording.displayTitle)” · \(recording.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: L10n.locale)))")
                } else {
                    Text(tr("This can't be undone."))
                }
            }
            .onAppear(perform: watchDeleteKey)
            // The last recording with that tag was untagged or deleted.
            .onChange(of: model.store.allTags) { _, tags in
                if let tagFilter, !tags.contains(tagFilter) { self.tagFilter = nil }
            }
            .onChange(of: [search, tagFilter ?? ""]) {
                // Never delete rows that the search has hidden.
                marked.formIntersection(filtered.map(\.id))
                if marked.count < 2 { marked = [] }
                if !filtered.contains(where: { $0.id == selection }) { selection = nil }
            }
            .onDisappear {
                if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
                keyMonitor = nil
            }
    }

    private var markedRecordings: [Recording] {
        filtered.filter { marked.contains($0.id) }
    }

    private func askToDelete(_ recordings: [Recording]) {
        pendingDelete = recordings.filter { !model.transcribing.contains($0.id) }
    }

    /// Deletes and moves the selection to the neighbouring row.
    private func delete(_ recordings: [Recording]) {
        let items = filtered
        let gone = Set(recordings.map(\.id))
        if let current = selected, gone.contains(current.id), let i = items.firstIndex(of: current) {
            selection = (items[(i + 1)...].first { !gone.contains($0.id) }
                ?? items[..<i].last { !gone.contains($0.id) })?.id
        }
        marked = []
        recordings.forEach(model.delete)
    }

    private func click(_ recording: Recording) {
        let flags = NSEvent.modifierFlags
        var picked = marked.isEmpty ? Set([selected?.id].compactMap { $0 }) : marked
        if flags.contains(.command) {
            if picked.remove(recording.id) == nil { picked.insert(recording.id) }
        } else if flags.contains(.shift),
                  let from = filtered.firstIndex(where: { $0.id == selected?.id }),
                  let to = filtered.firstIndex(of: recording) {
            picked = Set(filtered[min(from, to)...max(from, to)].map(\.id))
        } else {
            picked = [recording.id]
        }
        marked = picked.count > 1 ? picked : []
        // ⇧ keeps its starting row; unmarking the open row opens another marked one.
        if picked.count == 1 {
            selection = picked.first
        } else if flags.contains(.command) {
            selection = picked.contains(recording.id) ? recording.id
                : filtered.first { picked.contains($0.id) }?.id
        }
        // Leave the search field, so ⌫ applies to the rows.
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    /// ⌫ / ⌦ on the selected recording. Left alone while typing in the search field.
    private func watchDeleteKey() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 51 || event.keyCode == 117,
                  let window = event.window, window.sheetParent == nil, window.attachedSheet == nil,
                  !(window.firstResponder is NSText),
                  let selected else { return event }
            askToDelete(marked.isEmpty ? [selected] : markedRecordings)
            return nil
        }
    }

    @ViewBuilder private var content: some View {
        if model.store.recordings.isEmpty {
            ContentUnavailableView {
                Label(tr("No recordings yet"), systemImage: "waveform")
            } description: {
                Text(tr("Press %@ to record a meeting or a note.\nHold %@ to dictate where your cursor is.",
                        model.longRecordingShortcut.label, model.dictationShortcut.label))
            } actions: {
                Button(tr("Import Audio…"), action: model.chooseAudioToImport)
                Button(tr("Record a Meeting"), action: model.toggleLongRecording)
                FormatsButton()
            }
        } else {
            HStack(spacing: 0) {
                list.frame(width: 260 * zoom)
                Divider()
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("Search"), text: $search).textFieldStyle(.plain)
                if AppModel.canRecordMeetings {
                    Button(action: model.toggleLongRecording) {
                        Image(systemName: "person.2.wave.2").contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.phase != .idle)
                    .tooltip(tr("Record a meeting"))
                }
                Button(action: model.chooseAudioToImport) {
                    Image(systemName: "square.and.arrow.down").contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tooltip(tr("Import audio  ⌘O"))
                FormatsButton()
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            // Tooltips hang below this bar, over the list.
            .zIndex(1)
            Divider()
            if !model.store.allTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.store.allTags, id: \.self) { tag in
                            TagChip(tag: tag, selected: tag == tagFilter) {
                                tagFilter = tag == tagFilter ? nil : tag
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                }
                Divider()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(days, id: \.day) { group in
                        Text(dayTitle(group.day))
                            .scaledFont(11, weight: .medium)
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

    /// The clicked recording stays open even if an edit stops it matching the search.
    private var selected: Recording? {
        model.store.recordings.first { $0.id == selection } ?? filtered.first
    }

    private func row(_ recording: Recording) -> some View {
        var shown = recording
        if let typing, typing.id == recording.id { shown.title = typing.title }
        let highlighted = marked.isEmpty ? selected?.id == recording.id : marked.contains(recording.id)
        return Button { click(recording) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.transcribing.contains(recording.id) ? tr("Transcribing…") : shown.displayTitle)
                    .lineLimit(1)
                Text("\(recording.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: L10n.locale))) · \(formatDuration(recording.duration))")
                    .scaledFont(11)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(highlighted ? Color.primary.opacity(0.08) : .clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if marked.contains(recording.id) {
                Button(tr("Copy text")) { Paster.copy(markedRecordings.map(\.text).joined(separator: "\n\n")) }
                Button(tr("Delete %d Recordings…", marked.count), role: .destructive) { askToDelete(markedRecordings) }
            } else {
                Button(tr("Copy text")) { Paster.copy(recording.text) }
                Button(tr("Delete…"), role: .destructive) { askToDelete([recording]) }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if !marked.isEmpty {
            ContentUnavailableView {
                Label(tr("%d recordings selected", marked.count), systemImage: "checklist")
            } description: {
                VStack(spacing: 10) {
                    // Tags on any of them; removing takes it off all.
                    HStack(spacing: 6) {
                        ForEach(Recording.cleaned(markedRecordings.flatMap(\.tags)), id: \.self) { tag in
                            TagChip(tag: tag, removable: true) { model.removeTag(tag, from: marked) }
                        }
                    }
                    TagField(suggestions: model.store.allTags) { model.addTag($0, to: marked) }
                }
            } actions: {
                Button(tr("Delete…"), role: .destructive) { askToDelete(markedRecordings) }
            }
        } else if let selected {
            RecordingDetail(model: model, recording: selected,
                            onEdit: { selection = selected.id },
                            onTitle: { title in
                                if let title {
                                    selection = selected.id
                                    typing = (selected.id, title)
                                } else if typing?.id == selected.id {
                                    typing = nil
                                }
                            },
                            onDelete: { askToDelete([selected]) })
                .id(selected.id)
        } else {
            Text(tr("No matches")).foregroundStyle(.secondary)
        }
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return tr("Today") }
        if Calendar.current.isDateInYesterday(day) { return tr("Yesterday") }
        return day.formatted(.dateTime.day().month(.wide).year().locale(L10n.locale))
    }
}

private struct RecordingDetail: View {
    let model: AppModel
    let recording: Recording
    let onEdit: () -> Void
    /// The title as it's typed; nil once editing ends.
    let onTitle: (String?) -> Void
    let onDelete: () -> Void
    @State private var draft = ""
    /// Typed here and not yet written to disk.
    @State private var unsaved = false
    @State private var autosave: Task<Void, Never>?
    @State private var playback = Playback()
    @State private var sentences: [Meeting.Turn] = []
    @State private var spaceMonitor: Any?
    @AppStorage("showsSentences") private var showsSentences = false
    @State private var title = ""
    @FocusState private var titleFocused: Bool

    private var busy: Bool { model.transcribing.contains(recording.id) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("\(recording.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: L10n.locale))) · \(formatDuration(recording.duration))\(recording.language.isEmpty ? "" : " · " + recording.language.uppercased())")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    // Shrinks rather than cutting off when zoomed in.
                    .minimumScaleFactor(0.7)
                Spacer()
                Picker("", selection: $showsSentences) {
                    Text(tr("Text")).tag(false)
                    Text(tr("Sentences")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .padding(.trailing, 6)
                iconButton("doc.on.doc", help: tr("Copy text")) { Paster.copy(draft) }
                Menu {
                    Button(tr("Auto-detect")) { transcribeAgain(.auto) }
                    Button("Español") { transcribeAgain(.es) }
                    Button("English") { transcribeAgain(.en) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(busy)
                .tooltip(tr("Transcribe again"))
                iconButton("captions.bubble", help: tr("Export subtitles (.srt)")) {
                    model.exportSubtitles(recording)
                }
                .disabled(busy || sentences.isEmpty)
                iconButton("trash", help: tr("Delete (⌫)"), action: onDelete)
                    .disabled(busy)
            }
            .padding(.horizontal, 16)
            .frame(height: 44)
            // Tooltips hang below this bar, over the text.
            .zIndex(1)
            Divider()
            TextField(tr("Add a title"), text: $title)
                .textFieldStyle(.plain)
                .scaledFont(18, weight: .semibold)
                .focused($titleFocused)
                .onSubmit { titleFocused = false }
                .disabled(busy)
                .padding(.horizontal, 24)
                .padding(.top, 20)
            tagRow
            if busy {
                ProgressView(tr("Transcribing…")).controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Group {
                    if !showsSentences {
                        editor
                    } else if sentences.isEmpty {
                        noSentences
                    } else {
                        SentenceList(playback: playback, sentences: sentences)
                    }
                }
                .frame(maxHeight: .infinity)
                Divider()
                PlayerBar(playback: playback)
            }
        }
        // Again after transcribing: the audio is compressed and the timings are new.
        .task(id: busy) {
            guard !busy else { return playback.pause() }
            sentences = model.store.sentences(recording)
            await playback.load([model.store.audioURL(recording)] + [model.store.callAudioURL(recording)].compactMap { $0 })
        }
        // Playing into a new recording would transcribe it again.
        .onChange(of: model.phase) { _, phase in
            if phase != .idle { playback.pause() }
        }
        .onAppear(perform: watchSpaceKey)
        .onAppear {
            title = recording.title
            draft = recording.text
        }
        // Transcribed again, or edited in another app.
        .onChange(of: recording.text) { _, new in
            if new != draft.trimmingCharacters(in: .whitespacesAndNewlines) {
                autosave?.cancel()
                unsaved = false
                draft = new
            }
        }
        // Before leaving: another app may edit the file, or Verba may quit.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            save()
            if titleFocused { model.rename(recording.id, title: title) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            save()
            if titleFocused { model.rename(recording.id, title: title) }
        }
        .onChange(of: recording.title) { _, new in title = new }
        .onChange(of: title) { _, new in
            if titleFocused { onTitle(new) }
        }
        .onChange(of: titleFocused) { _, focused in
            if !focused {
                model.rename(recording.id, title: title)
                onTitle(nil)
            }
        }
        .onDisappear {
            save()
            playback.pause()
            if let spaceMonitor { NSEvent.removeMonitor(spaceMonitor) }
            spaceMonitor = nil
            // Only when edited here, so a change made in another app isn't undone.
            if titleFocused { model.rename(recording.id, title: title) }
            onTitle(nil)
        }
    }

    private var tagRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(recording.tags, id: \.self) { tag in
                    TagChip(tag: tag, removable: true) { model.removeTag(tag, from: [recording.id]) }
                }
                TagField(suggestions: model.store.allTags.filter { !recording.tags.contains($0) }) {
                    model.addTag($0, to: [recording.id])
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
        }
        .disabled(busy)
    }

    private var editor: some View {
        // Only typing goes through this setter, so loading text never marks it unsaved.
        let text = Binding(get: { draft }, set: { new in
            guard new != draft else { return }
            draft = new
            unsaved = true
            onEdit()
            autosave?.cancel()
            autosave = Task {
                try? await Task.sleep(for: .seconds(0.6))
                if !Task.isCancelled { save() }
            }
        })
        return TextEditor(text: text)
            .scaledFont(14)
            .lineSpacing(5)
            .scrollContentBackground(.hidden)
            .overlay(alignment: .topLeading) {
                if draft.isEmpty {
                    Text(tr("No transcript. Type here, or use ↻ to transcribe."))
                        .scaledFont(14)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: 650)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 19)
            .padding(.vertical, 14)
    }

    private func save() {
        guard unsaved else { return }
        autosave?.cancel()
        unsaved = false
        model.setText(recording.id, draft)
    }

    private func transcribeAgain(_ language: LanguageChoice) {
        save()
        model.transcribe(recording.id, language: language)
    }

    private var noSentences: some View {
        ContentUnavailableView {
            Label(tr("No sentence timings yet"), systemImage: "text.line.first.and.arrowtriangle.forward")
        } description: {
            Text(tr("Transcribe again to get them. It replaces the current text."))
        } actions: {
            Button(tr("Transcribe again")) { transcribeAgain(model.language) }
        }
    }

    /// Space plays and pauses, except while typing.
    private func watchSpaceKey() {
        guard spaceMonitor == nil else { return }
        spaceMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [playback] event in
            guard event.keyCode == 49, event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
                  let window = event.window, window.attachedSheet == nil,
                  !(window.firstResponder is NSText) else { return event }
            playback.toggle()
            return nil
        }
    }

    private func iconButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 26, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tooltip(help)
    }
}
