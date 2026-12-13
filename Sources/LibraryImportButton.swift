import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The Import playlist capsule in the Library's top row. It never takes the title's room:
/// where the whole label does not fit beside the title (Hindi, a narrow phone, large text) it
/// falls back to the short "Import", then to the word alone, then to the app logos alone.
struct LibraryImportButton: View {
    @Environment(\.palette) private var palette
    let action: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            capsule(logos: true, label: "Import playlist")
            capsule(logos: true, label: "Import")
            capsule(logos: false, label: "Import")
            capsule(logos: true, label: nil)
        }
        .accessibilityLabel(Text("Import playlist"))
    }

    private func capsule(logos: Bool, label: LocalizedStringKey?) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                // Every app a playlist can come from, so it is plain at a glance what can be
                // brought in.
                if logos {
                    ImportLogoStack(size: 18, ring: palette.surfaceHigh)
                }
                if let label {
                    Text(label)
                        .font(.blaze(13, .semibold))
                        .foregroundStyle(palette.onSurface)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(palette.surfaceHigh)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
