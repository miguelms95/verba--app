import SwiftUI

/// A short tour of what Verba does, one feature per slide.
struct HelpView: View {
    let model: AppModel
    @Environment(\.zoom) private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var forward = true

    struct Slide {
        var icon: String
        var title: String
        var text: String
        var keys: [String] = []
        var button: (title: String, action: () -> Void)?
        /// Shows a small copy of the notch as it looks while recording.
        var notch = false
        var formats = false
        /// The story of the name, laid out like on the website.
        var motto = false
    }

    private var slides: [Slide] {
        [
            Slide(icon: "quote.opening", title: tr("Why “Verba”? It's Latin for words."),
                  text: tr("Spoken words fly away, written ones remain."), motto: true),
            Slide(icon: "text.cursor", title: tr("Dictate anywhere"),
                  text: tr("Hold the keys, speak, and let go. The text is pasted where your cursor is."),
                  keys: [model.dictationShortcut.label], notch: true),
            Slide(icon: "person.2.wave.2", title: tr("Record a meeting or a note"),
                  text: tr("Press once to start and again to stop. Verba writes down your voice and the call audio, and saves it in Recordings."),
                  keys: [model.longRecordingShortcut.label],
                  button: (tr("Record a Meeting"), model.toggleLongRecording), notch: true),
            Slide(icon: "arrow.down.doc", title: tr("Drop a file to transcribe"),
                  text: tr("Drag an audio or video file onto this window."),
                  keys: ["⌘O"], button: (tr("Import Audio…"), model.chooseAudioToImport), formats: true),
            Slide(icon: "keyboard", title: tr("Handy shortcuts"),
                  text: tr("Paste your last dictation again, or cancel a recording you don't want."),
                  keys: [model.pasteLastShortcut.label, model.cancelShortcutLabel]),
            Slide(icon: "lock.shield", title: tr("Private and offline"),
                  text: tr("Your audio and text never leave your Mac. Verba transcribes Spanish and English."),
                  button: (tr("Go to Recordings"), { model.section = .recordings })),
        ]
    }

    var body: some View {
        let slides = slides
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            Text(tr("Welcome to Verba"))
                .scaledFont(13, weight: .medium)
                .foregroundStyle(.secondary)
            ZStack {
                Group {
                    if slides[index].motto { Motto(slide: slides[index]) } else { card(slides[index]) }
                }
                    .id(index)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 330 * zoom)
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
                go(to: index + (drag.translation.width < 0 ? 1 : -1))
            })

            HStack(spacing: 18) {
                arrow("chevron.left", key: .leftArrow, step: -1)
                HStack(spacing: 7) {
                    ForEach(slides.indices, id: \.self) { i in
                        Button { go(to: i) } label: {
                            Capsule()
                                .fill(i == index ? Color.red : Color.primary.opacity(0.18))
                                .frame(width: i == index ? 20 : 7, height: 7)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(slides[i].title)
                    }
                }
                arrow("chevron.right", key: .rightArrow, step: 1)
            }
            Spacer(minLength: 0)
        }
        .padding(32)
    }

    private func card(_ slide: Slide) -> some View {
        VStack(spacing: 14) {
            Image(systemName: slide.icon)
                .font(.system(size: 52 * zoom, weight: .light))
                .foregroundStyle(.red)
                .frame(height: 70 * zoom)
            if slide.notch { notch }
            Text(slide.title).scaledFont(24, weight: .semibold)
            Text(slide.text)
                .scaledFont(14)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                ForEach(slide.keys, id: \.self) { keys in
                    Text(keys)
                        .scaledFont(12, weight: .medium)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.12)))
                }
            }
            if let button = slide.button {
                HStack(spacing: 8) {
                    Button(button.title, action: button.action)
                        .controlSize(.large)
                    if slide.formats { FormatsButton() }
                }
                .padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
    }

    private var notch: some View {
        HStack(spacing: 46) {
            HStack(spacing: 6) {
                Circle().fill(.red).frame(width: 8, height: 8)
                Text("0:07").font(.system(size: 11, weight: .medium).monospacedDigit())
            }
            Image(systemName: "waveform")
                .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(height: 28)
        .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12))
        .accessibilityHidden(true)
    }

    private func arrow(_ icon: String, key: KeyEquivalent, step: Int) -> some View {
        Button { go(to: index + step) } label: {
            Image(systemName: icon).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .keyboardShortcut(key, modifiers: [])
        .disabled(!slides.indices.contains(index + step))
    }

    private func go(to target: Int) {
        guard slides.indices.contains(target), target != index else { return }
        forward = target > index
        withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { index = target }
    }
}

private struct Motto: View {
    let slide: HelpView.Slide
    @Environment(\.zoom) private var zoom
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The spoken words drift away; the written ones get underlined and stay.
    @State private var settled = false

    var body: some View {
        VStack(spacing: 18) {
            Text(slide.title).scaledFont(15).foregroundStyle(.secondary)
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    ForEach(Array("Verba volant,".enumerated()), id: \.offset) { i, letter in
                        Text(String(letter))
                            .offset(y: drifting ? -CGFloat(3 + (i * 37) % 12) : 0)
                            .rotationEffect(.degrees(drifting ? Double((i * 53) % 18) - 9 : 0))
                            .opacity(drifting ? 0.55 : 1)
                            .animation(.easeOut(duration: 1.4).delay(0.5 + Double(i) * 0.05), value: settled)
                    }
                }
                .foregroundStyle(.secondary)
                Text("scripta manent.")
                    .overlay(alignment: .bottomLeading) {
                        Capsule().fill(.red).frame(height: 3)
                            .scaleEffect(x: settled || reduceMotion ? 1 : 0, anchor: .leading)
                            .animation(.easeInOut(duration: 0.8).delay(1.3), value: settled)
                    }
            }
            .font(.system(size: 46 * zoom, weight: .semibold, design: .serif).italic())
            .accessibilityElement()
            .accessibilityLabel("Verba volant, scripta manent")
            VStack(spacing: 4) {
                Text(slide.text).scaledFont(14).foregroundStyle(.secondary)
                Text(tr("Verba catches yours before they go.")).scaledFont(14, weight: .semibold)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .onAppear { settled = true }
    }

    private var drifting: Bool { settled && !reduceMotion }
}
