import SwiftUI

/// A "?" that lists the files Verba can transcribe.
struct FormatsButton: View {
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            Image(systemName: "questionmark.circle").contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .tooltip(tr("Supported formats"))
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("Supported formats")).font(.headline)
                group(tr("Audio"), "MP3, M4A, WAV, AAC, FLAC, AIFF, CAF, OGG, Opus")
                group(tr("Video (only the sound is used)"), "MP4, MOV")
                Text(tr("MKV, WebM and WMA don't work."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 250, alignment: .leading)
            .padding(16)
        }
    }

    private func group(_ title: String, _ formats: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: formats)
        }
    }
}
