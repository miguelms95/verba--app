import AppKit
import Observation
import SwiftUI

struct NotchMetrics: Equatable {
    var notchWidth: CGFloat
    var height: CGFloat
    var wing: CGFloat = 92

    var width: CGFloat { notchWidth + wing * 2 }
    /// The box under the notch that holds the live text.
    let textHeight: CGFloat = 50

    init(screen: NSScreen) {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchWidth = screen.frame.width - left.width - right.width
            height = screen.safeAreaInsets.top
        } else {
            // No notch (external display): a small pill at the top centre.
            notchWidth = 24
            height = 32
        }
    }
}

@MainActor @Observable
final class NotchState {
    var metrics = NotchMetrics(screen: NSScreen.screens[0])
    var visible = false
    /// Decided when a recording starts, so the panel doesn't jump while words arrive.
    var showsText = false
}

private final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A non-activating panel: clicking Stop never takes focus away from the app you're in.
@MainActor
final class NotchController {
    private unowned let model: AppModel
    private let state = NotchState()
    private let panel: NSPanel
    private var pending: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.contentView = ClickThroughHostingView(rootView: NotchView(model: model, state: state))
    }

    private var hasContent: Bool {
        model.phase != .idle || model.processing > 0 || model.message != nil
    }

    func show(after delay: Double) {
        pending?.cancel()
        pending = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, hasContent else { return }
            present()
        }
    }

    /// Refreshes visibility after the model changed.
    func update() {
        pending?.cancel()
        if hasContent {
            if state.visible { present() }
            return
        }
        state.visible = false
        pending = Task {
            try? await Task.sleep(for: .seconds(0.3))
            guard !Task.isCancelled else { return }
            panel.orderOut(nil)
        }
    }

    private func present() {
        let showsText = model.showsLiveText && model.phase != .idle && model.message == nil
        if showsText != state.showsText || !state.visible, let screen = NSScreen.main ?? NSScreen.screens.first {
            state.metrics = NotchMetrics(screen: screen)
            state.showsText = showsText
            let size = NSSize(width: state.metrics.width,
                              height: state.metrics.height + (showsText ? state.metrics.textHeight : 0))
            panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                                  width: size.width, height: size.height), display: true)
        }
        // Only the Stop button needs the mouse.
        if case .locked = model.phase { panel.ignoresMouseEvents = false } else { panel.ignoresMouseEvents = true }
        panel.orderFrontRegardless()
        state.visible = true
    }
}

struct NotchView: View {
    let model: AppModel
    let state: NotchState

    var body: some View {
        let metrics = state.metrics
        VStack(spacing: 0) {
            bar(metrics)
            if state.showsText { liveText(metrics) }
        }
        .foregroundStyle(.white)
        .frame(width: state.visible ? metrics.width : metrics.notchWidth)
        .background(.black)
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: state.showsText ? 18 : 12,
                                          bottomTrailingRadius: state.showsText ? 18 : 12))
        .opacity(state.visible ? 1 : 0)
        .frame(width: metrics.width, height: metrics.height + (state.showsText ? metrics.textHeight : 0),
               alignment: .top)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: state.visible)
        .environment(\.colorScheme, .dark)
    }

    /// Always the last two lines: older words scroll out of the top.
    private func liveText(_ metrics: NotchMetrics) -> some View {
        Text(model.liveText.isEmpty ? tr("Listening…") : model.liveText)
            .font(.system(size: 12))
            .foregroundStyle(model.liveText.isEmpty ? .secondary : .primary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: metrics.width - 28, alignment: .leading)
            .frame(height: 30, alignment: model.liveText.count > 50 ? .bottomLeading : .topLeading)
            .clipped()
            .padding(.top, 6)
            .frame(height: metrics.textHeight, alignment: .top)
    }

    private func bar(_ metrics: NotchMetrics) -> some View {
        HStack(spacing: 0) {
            if let message = model.message {
                // Text goes in the wings: the middle is hidden behind the camera.
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                    .frame(width: metrics.wing)
                Spacer(minLength: 0)
                Text(message)
                    .font(.system(size: 9))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(width: metrics.wing - 8)
                    .padding(.trailing, 8)
            } else {
                leading.frame(width: metrics.wing)
                Spacer(minLength: 0)
                trailing.frame(width: metrics.wing)
            }
        }
        .frame(height: metrics.height)
    }

    @ViewBuilder private var leading: some View {
        if model.phase == .idle {
            ProgressView().controlSize(.small)
        } else {
            TimelineView(.periodic(from: model.startedAt, by: 0.5)) { context in
                HStack(spacing: 7) {
                    Circle().fill(.red).frame(width: 9, height: 9)
                    Text(formatDuration(context.date.timeIntervalSince(model.startedAt)))
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                }
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        switch model.phase {
        case .idle:
            Text(tr("Transcribing")).font(.system(size: 11)).foregroundStyle(.secondary)
        case .dictating:
            LevelMeter(model: model)
        case .locked:
            Button(action: model.stopLongRecording) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 1.5).fill(.white).frame(width: 8, height: 8)
                    Text(tr("Stop")).font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.white.opacity(0.18), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct LevelMeter: View {
    let model: AppModel
    private let weights: [CGFloat] = [0.5, 0.8, 1, 0.75, 0.45]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.08)) { _ in
            let level = CGFloat(model.level)
            HStack(spacing: 2.5) {
                ForEach(weights.indices, id: \.self) { i in
                    Capsule().frame(width: 2.5, height: 3 + 13 * level * weights[i])
                }
            }
            .animation(.linear(duration: 0.08), value: level)
        }
    }
}

func formatDuration(_ seconds: Double) -> String {
    let s = max(0, Int(seconds))
    return s >= 3600
        ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}
