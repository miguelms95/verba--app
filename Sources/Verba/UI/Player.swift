import AVFoundation
import Observation
import SwiftUI

/// Plays a recording. A meeting has two tracks, kept in step.
@MainActor @Observable
final class Playback {
    static let rates: [Float] = [1, 1.25, 1.5, 2]
    static let bars = 120

    private(set) var time = 0.0
    private(set) var duration = 0.0
    private(set) var isPlaying = false
    /// Loudness along the recording, 0 to 1, for the waveform.
    private(set) var peaks: [Float] = []
    var rate: Float = 1 {
        didSet { players.forEach { $0.rate = rate } }
    }

    private var players: [AVAudioPlayer] = []
    private var urls: [URL] = []
    private var ticker: Task<Void, Never>?

    func load(_ urls: [URL]) async {
        guard urls != self.urls else { return }
        pause()
        self.urls = urls
        players = urls.compactMap { try? AVAudioPlayer(contentsOf: $0) }
        players.forEach {
            $0.enableRate = true
            $0.rate = rate
            $0.prepareToPlay()
        }
        duration = players.map(\.duration).max() ?? 0
        time = 0
        peaks = await Task.detached { Self.peaks(urls) }.value
    }

    /// 1×, 1.25×, 1.5×, 2× and round again.
    func nextRate() {
        let i = Self.rates.firstIndex(of: rate) ?? 0
        rate = Self.rates[(i + 1) % Self.rates.count]
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard let first = players.first else { return }
        if time >= duration - 0.05 { time = 0 }
        players.forEach { $0.currentTime = min(time, $0.duration) }
        // Started at the same moment, so the two tracks don't drift.
        let start = first.deviceCurrentTime + 0.03
        players.filter { time < $0.duration }.forEach { $0.play(atTime: start) }
        isPlaying = true
        ticker?.cancel()
        ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
                if let playing = players.filter(\.isPlaying).max(by: { $0.duration < $1.duration }) {
                    time = playing.currentTime
                } else {
                    time = duration
                    pause()
                }
            }
        }
    }

    func pause() {
        ticker?.cancel()
        ticker = nil
        players.forEach { $0.pause() }
        isPlaying = false
    }

    func seek(to target: Double) {
        let resume = isPlaying
        pause()
        time = min(max(0, target), duration)
        if resume { play() }
    }

    nonisolated private static func peaks(_ urls: [URL]) -> [Float] {
        var result = [Float](repeating: 0, count: bars)
        for url in urls {
            guard let next = try? AudioFiles.reader(url) else { continue }
            // Loudness of each 50 ms, then the loudest within each bar.
            var levels: [Float] = []
            while let chunk = try? next() {
                for start in stride(from: 0, to: chunk.count, by: 800) {
                    let slice = chunk[start..<min(start + 800, chunk.count)]
                    levels.append((slice.reduce(0) { $0 + $1 * $1 } / Float(slice.count)).squareRoot())
                }
            }
            guard !levels.isEmpty else { continue }
            for i in 0..<bars {
                let from = i * levels.count / bars
                let to = max(from + 1, (i + 1) * levels.count / bars)
                result[i] = max(result[i], levels[from..<min(to, levels.count)].max() ?? 0)
            }
        }
        let loudest = result.max() ?? 0
        return loudest > 0 ? result.map { ($0 / loudest).squareRoot() } : result
    }
}

/// Play, skip, a waveform to scrub and the speed.
struct PlayerBar: View {
    let playback: Playback

    var body: some View {
        HStack(spacing: 12) {
            skip("gobackward.10", -10, tr("Back 10 seconds"))
            Button(action: playback.toggle) {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.red.gradient, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isPlaying ? tr("Pause") : tr("Play audio"))
            .tooltip(playback.isPlaying ? tr("Pause") : tr("Play audio"), above: true)
            skip("goforward.10", 10, tr("Forward 10 seconds"))
            time(playback.time)
            Waveform(playback: playback)
                .frame(height: 34)
            time(playback.duration)
            Button(action: playback.nextRate) {
                Text(label(playback.rate))
                    .scaledFont(11, weight: .semibold)
                    .monospacedDigit()
                    // Wide enough for the longest, so the waveform doesn't shift.
                    .frame(minWidth: 38, minHeight: 24)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .tooltip(tr("Playback speed"), above: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func label(_ rate: Float) -> String {
        String(format: "%g×", rate)
    }

    private func time(_ seconds: Double) -> some View {
        Text(formatDuration(seconds))
            .scaledFont(11)
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }

    private func skip(_ icon: String, _ seconds: Double, _ help: String) -> some View {
        Button { playback.seek(to: playback.time + seconds) } label: {
            Image(systemName: icon).font(.system(size: 15)).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tooltip(help, above: true)
    }
}

private struct Waveform: View {
    let playback: Playback

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let peaks = playback.peaks.isEmpty ? [Float](repeating: 0, count: Playback.bars) : playback.peaks
                let step = size.width / CGFloat(peaks.count)
                let played = playback.duration > 0 ? playback.time / playback.duration : 0
                for (i, peak) in peaks.enumerated() {
                    let height = max(2, CGFloat(peak) * size.height)
                    let bar = CGRect(x: CGFloat(i) * step, y: (size.height - height) / 2,
                                     width: max(1, step * 0.6), height: height)
                    context.fill(Path(roundedRect: bar, cornerRadius: bar.width / 2),
                                 with: .color(Double(i) / Double(peaks.count) < played ? .red : .primary.opacity(0.18)))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                playback.seek(to: drag.location.x / geometry.size.width * playback.duration)
            })
        }
        .accessibilityElement()
        .accessibilityLabel(tr("Playback position"))
        .accessibilityValue(formatDuration(playback.time))
        .accessibilityAdjustableAction { playback.seek(to: playback.time + ($0 == .increment ? 10 : -10)) }
    }
}

/// The recognized sentences: click one to hear it.
struct SentenceList: View {
    let playback: Playback
    let sentences: [Meeting.Turn]

    private var current: Int? {
        playback.time > 0 ? sentences.lastIndex { $0.start <= playback.time + 0.05 } : nil
    }

    var body: some View {
        let current = current
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(sentences.indices, id: \.self) { i in
                        row(sentences[i], current: i == current).id(i)
                    }
                    Text(tr("As recognized: edits made in Text don't appear here."))
                        .scaledFont(11)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 12)
                        .padding(.horizontal, 10)
                }
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
            .onChange(of: current) { _, new in
                if let new, playback.isPlaying { withAnimation { scroll.scrollTo(new, anchor: .center) } }
            }
        }
    }

    private func row(_ sentence: Meeting.Turn, current: Bool) -> some View {
        Button {
            playback.seek(to: sentence.start)
            playback.play()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(formatDuration(sentence.start))
                    .scaledFont(11)
                    .monospacedDigit()
                    .foregroundStyle(current ? .red : .secondary)
                    .frame(minWidth: 34, alignment: .trailing)
                VStack(alignment: .leading, spacing: 2) {
                    if !sentence.speaker.isEmpty {
                        Text(Meeting.name(sentence.speaker))
                            .scaledFont(11, weight: .semibold)
                            .foregroundStyle(sentence.speaker == Meeting.me ? Color.accentColor : .orange)
                    }
                    Text(sentence.text)
                        .scaledFont(14)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(current ? Color.red.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
