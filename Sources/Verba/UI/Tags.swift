import SwiftUI

/// A small pill: a tag to filter by, or to remove.
struct TagChip: View {
    let tag: String
    var selected = false
    var removable = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(tag).lineLimit(1)
                if removable { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
            }
            .scaledFont(11, weight: .medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(selected ? Color.white : .primary)
            .background(selected ? Color.red : Color.primary.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(removable ? tr("Remove tag %@", tag) : tag)
    }
}

/// Type a tag and press Return, or pick one already in use.
struct TagField: View {
    let suggestions: [String]
    let add: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack(spacing: 2) {
            TextField(tr("Add tag"), text: $text)
                .textFieldStyle(.plain)
                .scaledFont(11)
                .frame(width: 90)
                .onSubmit {
                    add(text)
                    text = ""
                }
            if !suggestions.isEmpty {
                Menu {
                    ForEach(suggestions, id: \.self) { tag in Button(tag) { add(tag) } }
                } label: {
                    Image(systemName: "tag")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(tr("Add tag"))
            }
        }
    }
}
