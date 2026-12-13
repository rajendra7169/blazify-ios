import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The What's new page: the new features first, then Blazify's main features, then the full
/// release notes. Opened from Settings › About › What's new, and by See more on the popup Home
/// shows once after an update. Each card plays a short demo of its feature.

/// The words of a card heading, with the part between asterisks in `accent`. A translation that
/// lost the asterisks, or has them in the wrong place, shows the heading in one colour.
enum WhatsNewText {
    static func accented(_ key: String, accent: Color) -> Text {
        let words = NSLocalizedString(key, comment: "")
        let parts = words.components(separatedBy: "*")
        guard parts.count >= 3, parts.count % 2 == 1 else {
            return Text(verbatim: words.replacingOccurrences(of: "*", with: ""))
        }
        var out = Text(verbatim: "")
        for (i, part) in parts.enumerated() where !part.isEmpty {
            out = out + (i % 2 == 1 ? Text(verbatim: part).foregroundColor(accent) : Text(verbatim: part))
        }
        return out
    }

    /// The running app's version, as Settings › About shows it.
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
}

/// One feature: its demo, a heading with the key words in the accent colour, and a line or two.
struct WhatsNewFeatureCard: View {
    @Environment(\.palette) private var palette
    let entry: WhatsNewEntry
    let playing: Bool

    var body: some View {
        // Wide (a phone held sideways, an iPad): the demo beside the words, so a screen holds
        // several cards instead of one.
        ViewThatFits(in: .horizontal) {
            // Ideally 520 wide, so it is picked only where that much room is free.
            HStack(alignment: .center, spacing: 16) {
                demo.frame(width: 230)
                words.frame(minWidth: 0, idealWidth: 274, maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 14) {
                demo
                words
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var demo: some View {
        FeatureDemoView(demo: entry.demo, icon: entry.icon, playing: playing)
            .frame(maxWidth: .infinity)
            .frame(height: 132)
            .background(palette.surfaceHigh)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            WhatsNewText.accented(entry.heading, accent: palette.accent)
                .font(.blaze(16, .semibold))
                .foregroundStyle(palette.onSurface)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(LocalizedStringKey(entry.description))
                .font(.blaze(14))
                .foregroundStyle(palette.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WhatsNewPage: View {
    @Environment(\.palette) private var palette
    let version: String
    let newEntries: [WhatsNewEntry]
    let onClose: () -> Void
    let onOpenReleaseNotes: () -> Void
    var onPreviewPopup: (() -> Void)?

    @State private var showAll = false
    /// Cards on screen, in the order they came into view. Two at most animate at once; the rest
    /// hold their still frame.
    @State private var visible: [String] = []

    private static let playingAtOnce = 2
    private static let maxPageWidth: CGFloat = 600

    private var core: [WhatsNewEntry] { WhatsNewCatalog.availableCore() }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text(String(format: NSLocalizedString("What's new in %@", comment: ""), version))
                    .font(.blaze(22, .semibold))
                    .foregroundStyle(palette.onSurface)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.blaze(17, .semibold))
                        .foregroundStyle(palette.onSurface)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
            }
            .padding(.leading, 20).padding(.trailing, 4).padding(.top, 8).padding(.bottom, 4)

            ScrollView {
                LazyVStack(spacing: 12) {
                    if !newEntries.isEmpty {
                        sectionHeader("New in this version")
                        ForEach(newEntries) { entry in card(entry, key: "new_\(entry.id)") }
                    }
                    sectionHeader("What Blazify can do")
                    let shown = showAll ? core : Array(core.prefix(WhatsNewCatalog.highlightCount))
                    ForEach(shown) { entry in card(entry, key: "core_\(entry.id)") }
                    if core.count > WhatsNewCatalog.highlightCount { seeAllRow }
                    Button(action: onOpenReleaseNotes) {
                        Text("Full release notes")
                            .font(.blaze(15, .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    if let onPreviewPopup {
                        Button(action: onPreviewPopup) {
                            Text(verbatim: "Show the popup (debug builds only)")
                                .font(.blaze(14))
                                .foregroundStyle(palette.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 24)
            }
            .playerBottomPadding()
        }
        .background(palette.scaffold.ignoresSafeArea())
    }

    private func card(_ entry: WhatsNewEntry, key: String) -> some View {
        WhatsNewFeatureCard(entry: entry, playing: visible.prefix(Self.playingAtOnce).contains(key))
            .frame(maxWidth: Self.maxPageWidth)
            .onAppear { if !visible.contains(key) { visible.append(key) } }
            .onDisappear { visible.removeAll { $0 == key } }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .font(.blaze(14, .semibold))
            .foregroundStyle(palette.accent)
            .frame(maxWidth: Self.maxPageWidth, alignment: .leading)
            .padding(.leading, 4).padding(.top, 12)
            .accessibilityAddTraits(.isHeader)
    }

    private var seeAllRow: some View {
        Button { withAnimation(.easeInOut(duration: 0.25)) { showAll.toggle() } } label: {
            HStack {
                Text(LocalizedStringKey(showAll ? "Show fewer" : "See all features"))
                    .font(.blaze(14, .semibold))
                    .foregroundStyle(palette.accent)
                Spacer()
                Image(systemName: showAll ? "chevron.up" : "chevron.down")
                    .font(.blaze(14, .semibold))
                    .foregroundStyle(palette.accent)
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: Self.maxPageWidth)
            .background(palette.surface.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Settings › About › What's new: the latest release's features, whatever was seen before.
/// Debug builds show every card in the catalog instead, the next release's included, so they can
/// be checked before that version number exists.
struct WhatsNewScreen: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var showChangelog = false
    @State private var previewPopup = false

    private var entries: [WhatsNewEntry] {
        #if DEBUG
        return WhatsNewCatalog.previewEntries()
        #else
        return WhatsNewCatalog.newEntries(WhatsNewCatalog.latestUpTo(WhatsNewText.appVersion))
        #endif
    }

    private var version: String {
        #if DEBUG
        return WhatsNewCatalog.releases.first?.version ?? WhatsNewText.appVersion
        #else
        return WhatsNewText.appVersion
        #endif
    }

    private var preview: (() -> Void)? {
        #if DEBUG
        return { previewPopup = true }
        #else
        return nil
        #endif
    }

    var body: some View {
        WhatsNewPage(version: version, newEntries: entries,
                     onClose: { dismiss() },
                     onOpenReleaseNotes: { showChangelog = true },
                     onPreviewPopup: preview)
            .sheet(isPresented: $showChangelog) {
                ChangelogView().environment(\.palette, palette)
            }
            .fullScreenCover(isPresented: $previewPopup) {
                WhatsNewPopup(version: version, entries: entries,
                              onSkip: { previewPopup = false },
                              onSeeMore: { previewPopup = false })
                    .environment(\.palette, palette)
                    .presentationBackground(.clear)
            }
    }
}
