import SwiftUI
import UIKit

/// How a song list is ordered. Mirrors `AutoPlaylistSongSortType`.
enum SongSort: String, CaseIterable, Identifiable {
    case createDate, name, artist, playTime

    var id: String { rawValue }

    var title: String {
        switch self {
        case .createDate: String(localized: "Date added")
        case .name: String(localized: "Name")
        case .artist: String(localized: "Artist")
        case .playTime: String(localized: "Play time")
        }
    }
}

/// A capsule filter above a song list, e.g. the Songs
/// category switching between Library / Liked / Downloaded / Uploaded.
struct SongListFilter: Identifiable, Equatable {
    let id: String
    let title: String
    let tracks: [Track]

    init(_ title: String, _ tracks: [Track]) {
        id = title
        self.title = title
        self.tracks = tracks
    }
}

/// The one song-list design: a large centred
/// cover, the title and totals, shuffle · play · more, then a sort header and
/// the songs. Used by every list in the app so they all look the same.
struct SongListScreen: View {
    @Environment(\.palette) private var palette
    @Environment(\.playerBottomInset) private var bottomInset

    let title: String
    var filters: [SongListFilter] = []
    var tracks: [Track] = []
    @ObservedObject var player: Player
    /// What to say when the list is empty and the host has something better
    /// than "Nothing here yet" — Local music explains where songs come from.
    /// It renders INSIDE the list, under the header, rather than as an overlay:
    /// an overlay sat on top of the cover and the shuffle buttons.
    var emptyMessage: String?
    var emptyActionTitle: String?
    var emptyAction: (() -> Void)?

    @State private var filterIndex = 0
    @State private var sort: SongSort = .createDate
    @State private var descending = true
    @State private var searching = false
    @State private var query = ""
    @State private var showMenu = false
    @State private var showShare = false
    /// The song whose ⋮ menu asked for Add to playlist.
    @State private var playlistTrack: Track?
    /// Artist opened from a song's ⋮ menu.
    @State private var artist: ArtistRoute?

    /// The active filter's songs, or the plain list when there are no filters.
    private var source: [Track] {
        filters.isEmpty ? tracks : (filters[safe: filterIndex]?.tracks ?? [])
    }

    private var shown: [Track] {
        var list = source

        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            list = list.filter {
                $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q)
            }
        }

        switch sort {
        case .createDate: break   // already newest-first
        case .name: list.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist: list.sort { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
        case .playTime: list.sort { PlayHistory.playCount($0.videoId) > PlayHistory.playCount($1.videoId) }
        }
        // `descending` means "newest / Z→A / most played first", which is how
        // the unsorted list already arrives — so flip only when it's off.
        if sort == .createDate || sort == .playTime {
            if !descending { list.reverse() }
        } else if descending {
            list.reverse()
        }
        return list
    }

    private var totalDuration: String {
        let seconds = Int(source.reduce(0) { $0 + $1.duration })
        guard seconds > 0 else { return "" }
        let h = seconds / 3600, m = (seconds % 3600) / 60
        return h > 0 ? " • \(h)h \(m)m" : " • \(m) min"
    }

    var body: some View {
        ScrollViewReader { scroller in
        ScrollView {
            LazyVStack(spacing: 0) {
                if !filters.isEmpty { filterChips }
                header
                sortHeader

                ForEach(Array(shown.enumerated()), id: \.element.id) { index, track in
                    HStack(spacing: 0) {
                        Button {
                            player.play(shown, startAt: index)
                        } label: {
                            TrackRow(track: track)
                                .padding(.leading, 16)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)

                        // This screen has its own sheet and cover already, so it
                        // takes those two actions over from the menu.
                        SongRowMenu(track: track, player: player,
                                    onAddToPlaylist: { playlistTrack = track },
                                    onOpenArtist: { openArtist(track) })
                            .padding(.trailing, 8)
                    }
                    // Swipe it to the right and it comes up next, as in the
                    // queue and as on Android.
                    .swipeToPlayNext(track, player: player)
                    // So the pill knows whether the playing song is on screen,
                    // and has somewhere to scroll back to.
                    .id(track.videoId)
                }

                if shown.isEmpty {
                    VStack(spacing: 12) {
                        Text(query.isEmpty ? "Nothing here yet" : "No matches")
                            .font(.blaze(15, .semibold))
                            .foregroundStyle(palette.onSurface)
                        if query.isEmpty, let emptyMessage {
                            Text(emptyMessage)
                                .font(.blaze(13))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 36)
                        }
                        if query.isEmpty, let emptyActionTitle, let emptyAction {
                            Button(action: emptyAction) {
                                Text(emptyActionTitle)
                                    .font(.blaze(15, .semibold))
                                    .foregroundStyle(palette.onAccent)
                                    .padding(.horizontal, 26)
                                    .padding(.vertical, 12)
                                    .background(palette.accent)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 32)
                }
            }
            .playerBottomPadding()
        }
        // Opens on the playing song, when it is in this list — in place of
        // the pill that offered to jump there, which was asked for and then
        // found to be in the way. A moment's wait: a lazy list scrolled before
        // it has laid itself out lands somewhere near, not on, the row.
        .onAppear {
            guard let id = player.current?.videoId, shown.contains(where: { $0.videoId == id }) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                scroller.scrollTo(id, anchor: .center)
            }
        }
        }
        .sheet(isPresented: $showShare) {
            SharePlaylistSheet(name: title, songIds: source.map(\.videoId))
                .environment(\.palette, palette)
        }
        .background(palette.scaffold.ignoresSafeArea())
        .navigationTitle(searching ? "" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    withAnimation { searching.toggle() }
                    if !searching { query = "" }
                } label: {
                    Image(systemName: searching ? "xmark" : "magnifyingglass")
                        .foregroundStyle(palette.onSurface)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if searching { searchField }
        }
        .confirmationDialog(title, isPresented: $showMenu, titleVisibility: .visible) {
            Button("Add to queue") { player.addToQueue(source) }
            // Pointless on a list that's already offline (the Downloaded list).
            if !source.allSatisfy({ Downloads.shared.isDownloaded($0.videoId) }) {
                Button("Download all") { Downloads.shared.downloadAll(source) }
            }
            // Songs that already finished stay; only the rest are stopped.
            if source.contains(where: { Downloads.shared.state($0.videoId) == .downloading }) {
                Button("Stop downloading", role: .destructive) { Downloads.shared.cancelAll(source) }
            }
            Button("Export playlist") { export() }
            // Only a playlist of your own can be handed over this way — the link
            // carries song ids, and a filtered view is not a playlist.
            if !source.isEmpty {
                Button("Share as a link") { showShare = true }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $playlistTrack) { AddToPlaylistSheet(track: $0) }
        .fullScreenCover(item: $artist) { ArtistView(browseId: $0.browseId, player: player) }
    }

    // MARK: Filter capsules

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(filters.enumerated()), id: \.element.id) { index, filter in
                    let active = index == filterIndex
                    Text(filter.title)
                        .font(.blaze(13, .semibold))
                        .foregroundStyle(active ? palette.onAccent : palette.onSurface)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(active ? AnyShapeStyle(palette.accent)
                                           : AnyShapeStyle(palette.onSurface.opacity(0.06)))
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                        .onTapGesture { filterIndex = index }
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
    }

    // MARK: Cover · title · transport

    private var header: some View {
        VStack(spacing: 0) {
            RemoteImage(url: source.first?.artURL(size: 720), size: 240) {
                palette.onSurface.opacity(0.06)
            }
            .frame(width: 240, height: 240)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: palette.accent.opacity(0.3), radius: 24, x: 0, y: 10)
            .padding(.top, 8)
            .padding(.bottom, 20)

            Text(title)
                .font(.blaze(26, .bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .foregroundStyle(palette.onSurface)
                .padding(.horizontal, 32)

            Text("\(source.count) song\(source.count == 1 ? "" : "s")\(totalDuration)")
                .font(.blaze(14))
                .foregroundStyle(palette.onSurfaceVariant)
                .padding(.top, 12)

            HStack(spacing: 16) {
                circleButton("shuffle", size: 48, filled: false) {
                    let shuffled = source.shuffled()
                    guard !shuffled.isEmpty else { return }
                    player.play(shuffled, startAt: 0)
                    player.openFullPlayer()
                }
                circleButton("play.fill", size: 72, filled: true) {
                    guard !source.isEmpty else { return }
                    player.play(source, startAt: 0)
                    player.openFullPlayer()
                }
                circleButton("ellipsis", size: 48, filled: false) { showMenu = true }
            }
            .padding(.top, 24)
            .padding(.bottom, 20)
        }
    }

    private func circleButton(_ icon: String, size: CGFloat, filled: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: filled ? 32 : 22, weight: filled ? .bold : .regular))
                .foregroundStyle(filled ? palette.onAccent : palette.onSurface)
                .frame(width: size, height: size)
                .background(filled ? AnyShapeStyle(palette.accent)
                                   : AnyShapeStyle(palette.surfaceHigh))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Sort

    private var sortHeader: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(SongSort.allCases) { option in
                    Button {
                        if sort == option { descending.toggle() } else { sort = option }
                    } label: {
                        Label(option.title, systemImage: sort == option
                              ? (descending ? "arrow.down" : "arrow.up") : "")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(sort.title)
                        .font(.blaze(13, .semibold))
                    Image(systemName: descending ? "arrow.down" : "arrow.up")
                        .font(.blaze(11, .bold))
                }
                .foregroundStyle(palette.accent)
            }
            Spacer()
            Text("\(shown.count)")
                .font(.blaze(13))
                .foregroundStyle(palette.onSurfaceVariant)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.onSurfaceVariant)
            TextField("Search in \(title)", text: $query)
                .foregroundStyle(palette.onSurface)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.surfaceHigh)
        .clipShape(Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background(palette.scaffold)
    }

    /// Resolve the channel when the row didn't carry one (downloads often don't).
    private func openArtist(_ track: Track) {
        if let id = track.artistId {
            artist = ArtistRoute(browseId: id)
            return
        }
        Task {
            let id = await YouTube.resolveArtistId(name: track.artist)
            await MainActor.run {
                artist = id.map(ArtistRoute.init)
            }
        }
    }

    /// Writes the list out as M3U so it can be shared or re-imported.
    private func export() {
        var text = "#EXTM3U\n"
        for track in source {
            text += "#EXTINF:\(Int(track.duration)),\(track.artist) - \(track.title)\n"
            text += "https://music.youtube.com/watch?v=\(track.videoId)\n"
        }
        let name = title.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).m3u")
        try? text.write(to: url, atomically: true, encoding: .utf8)

        let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.rootViewController?
            .present(share, animated: true)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}


/// The ⋮ menu on every song row.
struct SongRowMenu: View {
    @Environment(\.palette) private var palette
    let track: Track
    @ObservedObject var player: Player
    /// Hosts with their own navigation can take these over; everywhere else the
    /// menu presents them itself.
    var onAddToPlaylist: (() -> Void)?
    var onOpenArtist: (() -> Void)?
    @ObservedObject private var downloads = Downloads.shared
    @ObservedObject private var dial = SpeedDial.shared
    @ObservedObject private var together = ListenTogether.shared

    @State private var playlistTrack: Track?
    @State private var artist: ArtistRoute?

    private var isFavorite: Bool { player.favorites.contains(track.videoId) }
    private var isDownloaded: Bool { downloads.isDownloaded(track.videoId) }

    var body: some View {
        Menu {
            // The four reached for most, as a row of tiles at the top — Download
            // among them, as on Android and in the player's menu, not near the foot.
            ControlGroup {
                Button { player.playNext(track) } label: {
                    Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                }
                Button {
                    if let onAddToPlaylist { onAddToPlaylist() } else { playlistTrack = track }
                } label: {
                    Label("Add to playlist", systemImage: "plus.circle")
                }
                if LocalMusic.isLocal(track.videoId) {
                    // A file only this phone has is already kept, and cannot be shared.
                    Button { player.addToQueue([track]) } label: {
                        Label("Add to queue", systemImage: "text.badge.plus")
                    }
                } else {
                    switch downloads.state(track.videoId) {
                    case .done:
                        Button(role: .destructive) { downloads.remove(track.videoId) } label: {
                            Label("Remove download", systemImage: "checkmark.circle.fill")
                        }
                    case .downloading:
                        // Stops it where it is; a half-arrived song is not kept.
                        Button { downloads.cancel(track.videoId) } label: {
                            Label("Stop downloading", systemImage: "xmark.circle")
                        }
                    case .none:
                        Button { downloads.download(track) } label: {
                            Label("Download", systemImage: "arrow.down.circle")
                        }
                    }
                    Button { share() } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
            }

            if !LocalMusic.isLocal(track.videoId) {
                // A guest in a room asks the host; the host decides what plays.
                if together.state == .inRoom, !together.isHost {
                    Button { together.suggest(track) } label: {
                        Label("Suggest to the room", systemImage: "person.2.wave.2")
                    }
                }
                Button { player.addToQueue([track]) } label: {
                    Label("Add to queue", systemImage: "text.badge.plus")
                }
            }
            Button { player.setFavorite(track, liked: !isFavorite) } label: {
                Label(isFavorite ? "Remove from favourites" : "Add to favourites",
                      systemImage: isFavorite ? "heart.slash" : "heart")
            }
            Button { dial.toggle(track) } label: {
                Label(dial.isPinned(track.videoId)
                      ? "Unpin from speed dial" : "Pin to speed dial",
                      systemImage: dial.isPinned(track.videoId) ? "pin.slash" : "pin")
            }

            Divider()

            if LocalMusic.isLocal(track.videoId) {
                Button(role: .destructive) { LocalMusic.shared.remove(track.videoId) } label: {
                    Label("Remove from this phone", systemImage: "trash")
                }
            } else {
                Button {
                    if let onOpenArtist { onOpenArtist() } else { openArtist() }
                } label: {
                    Label("View artist", systemImage: "person")
                }
                // The artist credited on this row, so a whole artist can go
                // from here rather than song by song.
                if !track.artist.isEmpty {
                    let name = track.artist
                        .components(separatedBy: CharacterSet(charactersIn: ",&"))
                        .first?.trimmingCharacters(in: .whitespaces) ?? track.artist
                    let blocked = BlockedArtists.shared.isBlocked(id: track.artistId, name: name)
                    Button(role: blocked ? nil : .destructive) {
                        if blocked {
                            BlockedArtists.shared.unblock(id: track.artistId, name: name)
                        } else {
                            BlockedArtists.shared.block(id: track.artistId, name: name)
                        }
                    } label: {
                        Label(blocked ? "Unblock \(name)" : "Block \(name)",
                              systemImage: blocked ? "person.crop.circle.badge.checkmark" : "nosign")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.blaze(16))
                .foregroundStyle(palette.onSurfaceVariant)
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .sheet(item: $playlistTrack) { AddToPlaylistSheet(track: $0) }
        .fullScreenCover(item: $artist) { ArtistView(browseId: $0.browseId, player: player) }
    }

    /// Resolve the channel when the row didn't carry one (downloads often don't).
    private func openArtist() {
        if let id = track.artistId {
            artist = ArtistRoute(browseId: id)
            return
        }
        Task {
            let id = await YouTube.resolveArtistId(name: track.artist)
            await MainActor.run {
                artist = id.map(ArtistRoute.init)
            }
        }
    }

    private func share() {
        guard let url = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.rootViewController?
            .present(sheet, animated: true)
    }
}
