import SwiftUI

/// Accepts files dropped anywhere on the window. It sits on top so the transcript editor doesn't
/// take them as text; clicks pass straight through.
struct FileDrop: NSViewRepresentable {
    /// Files that can be imported are hovering over the window.
    @Binding var isTargeted: Bool
    let onDrop: ([URL]) -> Void

    func makeNSView(context: Context) -> DropView {
        let view = DropView()
        view.registerForDraggedTypes([.fileURL])
        return view
    }

    func updateNSView(_ view: DropView, context: Context) {
        view.onDrop = onDrop
        view.onTargeted = { isTargeted = $0 }
    }

    final class DropView: NSView {
        var onDrop: ([URL]) -> Void = { _ in }
        var onTargeted: (Bool) -> Void = { _ in }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            let accepted = !urls(sender).isEmpty
            onTargeted(accepted)
            return accepted ? .copy : []
        }

        override func draggingExited(_ sender: NSDraggingInfo?) { onTargeted(false) }
        override func draggingEnded(_ sender: NSDraggingInfo) { onTargeted(false) }

        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            onTargeted(false)
            let files = urls(sender)
            if !files.isEmpty { onDrop(files) }
            return !files.isEmpty
        }

        private func urls(_ sender: NSDraggingInfo) -> [URL] {
            sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [
                .urlReadingFileURLsOnly: true,
                .urlReadingContentsConformToTypes: ["public.audio", "public.movie"],
            ]) as? [URL] ?? []
        }
    }
}

/// Shown while audio is dragged over the window.
struct DropHighlight: View {
    @State private var phase: CGFloat = 0

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(
                    LinearGradient(colors: [.red, .orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing),
                    style: StrokeStyle(lineWidth: 2.5, dash: [10, 8], dashPhase: phase))
                .padding(30)
            VStack(spacing: 14) {
                Image(systemName: "waveform")
                    .font(.system(size: 54, weight: .medium))
                    .foregroundStyle(.red)
                    .symbolEffect(.variableColor.iterative)
                Text(tr("Drop to transcribe")).font(.system(size: 22, weight: .semibold))
                Text(tr("Audio or video · stays on your Mac"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        // The dashes march around the edge.
        .onAppear {
            withAnimation(.linear(duration: 0.6).repeatForever(autoreverses: false)) { phase = -18 }
        }
    }
}
