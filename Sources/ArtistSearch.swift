import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// A song the artist page's search can find: one YouTube gave, or one of the
/// listener's own (history, Liked, Downloads).
struct ArtistSearchHit: Identifiable {
    let track: Track
    /// One of the listener's own songs: a tap plays these as a list, in order.
    let ownList: Bool
    var id: String { track.videoId }
}

/// Search inside the artist: a field over the page that filters the songs on
/// it, the listener's own songs by them and, once it arrives, the artist's
/// whole song list. Accents and capitals do not matter.
struct ArtistSearchOverlay: View {
    @Environment(\.palette) private var palette
    let artistName: String
    let candidates: [ArtistSearchHit]
    let loading: Bool
    @ObservedObject var player: Player
    let onClose: () -> Void

    @State private var query = ""
    @FocusState private var focused: Bool

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    private var results: [ArtistSearchHit] {
        let q = Self.fold(query.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty else { return candidates }
        return candidates.filter { Self.fold($0.track.title).contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(palette.onSurface)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Back"))
                TextField(String(localized: "Search songs by \(artistName)"), text: $query)
                    .font(.blaze(17))
                    .foregroundStyle(palette.onSurface)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .focused($focused)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(palette.onSurfaceVariant)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Clear search"))
                }
            }
            .frame(height: ArtistMetrics.bar)
            .padding(.horizontal, 4)
            if loading {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(palette.accent)
            }
            Rectangle().fill(palette.onSurface.opacity(0.10)).frame(height: 0.5)
            ScrollView {
                LazyVStack(spacing: 0) {
                    let shown = results
                    ForEach(shown) { hit in
                        SongRow(track: hit.track, player: player) { play(hit, shown: shown) }
                            .padding(.leading, 16)
                            .padding(.vertical, 2)
                    }
                    if shown.isEmpty, !query.isEmpty, !loading {
                        Text("No results")
                            .font(.blaze(15))
                            .foregroundStyle(palette.onSurfaceVariant)
                            .padding(.top, 40)
                    }
                }
                .playerBottomPadding()
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(palette.scaffold.ignoresSafeArea())
        .onAppear { focused = true }
    }

    /// A song YouTube gave plays with its radio after it; one of the listener's
    /// own plays with the rest of their own songs shown after it.
    private func play(_ hit: ArtistSearchHit, shown: [ArtistSearchHit]) {
        if hit.ownList {
            let own = shown.filter(\.ownList).map(\.track)
            player.play(own, startAt: own.firstIndex { $0.videoId == hit.track.videoId } ?? 0)
        } else {
            player.playWithRadio(hit.track)
        }
        player.openFullPlayer()
    }
}
