import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// An artist's page, opened over everything else. It carries its own
/// navigation so albums, See all lists and similar artists open inside it.
struct ArtistView: View {
    let browseId: String
    @ObservedObject var player: Player

    var body: some View {
        NavigationStack {
            ArtistPageView(browseId: browseId, player: player)
        }
    }
}

/// The artist page, the same as Android's (ArtistScreen.kt): the photo with its
/// fade and round Search, Share and ⋮ buttons on it; the name with Follow beside
/// it and the counts under it; Play with round Shuffle and Radio; You and the
/// artist from this phone's history; the latest release; chips that jump to each
/// part and stay pinned under a bar with the name once the photo has scrolled
/// away; numbered top songs; Discography with an Albums | Singles switch; videos
/// as wide cards; other rows; similar artists with Follow; About as a card at the
/// end; and links.
struct ArtistPageView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var auth = Auth.shared
    @ObservedObject private var downloads = Downloads.shared
    @ObservedObject private var dial = SpeedDial.shared
    @ObservedObject private var content = ContentPrefs.shared
    let browseId: String
    /// Not observed here: the rows that show what is playing watch it themselves,
    /// so the whole page is not drawn again whenever the player changes.
    let player: Player

    @State private var page: ArtistPage?
    @State private var loading = true
    /// Flipped at once on tap so the button answers, then put back if the account refuses.
    @State private var following: Bool?
    @State private var followBusy = false
    /// Similar artists followed from this page, by channel.
    @State private var similarFollowing: [String: Bool] = [:]
    @State private var you: YouAndArtist?
    @State private var discographyTab = 0

    /// Where the page is scrolled to. Held here but not watched here: only the
    /// pinned bar and the chips watch it, so a line crossed while scrolling
    /// redraws them and not the whole page.
    @State private var scroll = ArtistScrollState()

    @State private var openAlbum: HomeItem?
    @State private var openArtist: ArtistRoute?
    @State private var seeAll: HomeSection?
    @State private var showAbout = false
    @State private var searchOpen = false
    /// The artist's whole song list, fetched only when someone searches the page.
    @State private var allSongs: [Track]?
    @State private var addingToPlaylist = false
    @State private var showMenu = false
    @State private var sharing = false
    @State private var notice: String?

    private static let space = "artistPage"

    var body: some View {
        GeometryReader { outer in
            let statusTop = outer.safeAreaInsets.top
            // A readable column on tablets and in landscape, centred.
            let width = min(outer.size.width, ArtistMetrics.maxWidth)
            ScrollViewReader { proxy in
                ZStack(alignment: .top) {
                    ScrollView {
                        if loading {
                            skeleton(width: width, height: outer.size.height + statusTop, statusTop: statusTop)
                        } else if let page {
                            pageContent(page, width: width, height: outer.size.height + statusTop,
                                        statusTop: statusTop, proxy: proxy)
                        } else {
                            loadFailed(statusTop: statusTop)
                        }
                    }
                    .coordinateSpace(name: Self.space)
                    .ignoresSafeArea(.container, edges: .top)

                    topBar(proxy: proxy)
                }
                .frame(width: width)
                .frame(maxWidth: .infinity)
            }
        }
        .background(palette.scaffold.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openAlbum) { PlaylistView(item: $0, player: player) }
        .navigationDestination(item: $openArtist) { ArtistPageView(browseId: $0.browseId, player: player) }
        .navigationDestination(item: $seeAll) { section in
            HomeSectionScreen(section: section, player: player) { item in open(item) }
        }
        .sheet(isPresented: $showAbout) { aboutSheet }
        .sheet(isPresented: $addingToPlaylist) {
            if let first = topSongs.first {
                AddToPlaylistSheet(track: first, more: Array(topSongs.dropFirst()))
                    .environment(\.palette, palette)
            }
        }
        .confirmationDialog(page?.name ?? "", isPresented: $showMenu, titleVisibility: .hidden) { pageMenu }
        .overlay {
            if searchOpen {
                ArtistSearchOverlay(artistName: page?.name ?? "", candidates: searchCandidates,
                                    loading: allSongs == nil, player: player) { searchOpen = false }
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) { noticeView }
        .task { await load() }
    }

    // MARK: Loading

    private func load() async {
        let fetched = await YouTube.artist(browseId: browseId)
        await MainActor.run {
            // The page waits the moment it takes to read the history, so the You
            // card is there from the start instead of pushing everything down.
            you = fetched.flatMap { ArtistListening.you(ids: ids(of: $0), name: $0.name) }
            page = fetched
            loading = false
        }
    }

    private func ids(of page: ArtistPage) -> Set<String> {
        Set([browseId, page.channelId].compactMap { $0 })
    }

    @ViewBuilder private func loadFailed(statusTop: CGFloat) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "person.slash").font(.blaze(36))
                .foregroundStyle(palette.onSurfaceVariant)
            (Reachability.shared.isOnline ? Text("Couldn't load this artist") : Text("No network connection"))
                .font(.blaze(16))
                .multilineTextAlignment(.center)
                .foregroundStyle(palette.onSurface)
            Button("Retry") {
                loading = true
                Task { await load() }
            }
            .font(.blaze(15, .semibold))
            .tint(palette.accent)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .padding(.top, statusTop + 120)
    }

    // MARK: What the page holds

    private var sections: [ArtistSection] { page?.sections ?? [] }

    private var songSection: ArtistSection? { sections.first { $0.kind == .songs } }
    private var topSongs: [Track] { songSection?.songs ?? [] }
    /// The first two album rows (Albums, Singles & EPs), shown as one Discography with a switch.
    private var albumSections: [ArtistSection] { Array(sections.filter { $0.kind == .albums }.prefix(2)) }

    /// The year in a card's line ("Album • 2024", "Single • 2025"), if it says one.
    private static func year(of item: HomeItem) -> Int? {
        guard let range = item.subtitle.range(of: #"\b(19|20)\d{2}\b"#, options: .regularExpression) else { return nil }
        return Int(item.subtitle[range])
    }

    /// Their newest single or album: YouTube lists newest first, so the first of the latest year.
    private var latestRelease: (item: HomeItem, year: Int)? {
        var best: (item: HomeItem, year: Int)?
        for section in sections where section.kind == .albums {
            for card in section.cards {
                guard let year = Self.year(of: card) else { continue }
                if best == nil || year > best!.year { best = (card, year) }
            }
        }
        return best
    }

    private var subscribers: String? {
        guard content.showSubscriberCount, let s = page?.subscribers, !s.isEmpty else { return nil }
        return s
    }

    private var monthly: String? {
        guard let m = page?.monthly, !m.isEmpty else { return nil }
        return m
    }

    private var about: (body: String, credit: String?) {
        artistSplitAttribution(page?.about ?? "")
    }

    private var showDescription: Bool { content.showArtistDescription && !about.body.isEmpty }

    private var aboutVisible: Bool { page != nil && (showDescription || subscribers != nil || monthly != nil) }

    /// One chip for each part the page has, in the order the page shows them.
    private var chips: [ArtistChip] {
        var out: [ArtistChip] = []
        var seen = Set<String>()
        func add(_ id: String, _ label: String) {
            if seen.insert(id).inserted { out.append(ArtistChip(id: id, label: label)) }
        }
        let firstAlbums = albumSections.first?.id
        for section in sections where !section.songs.isEmpty || !section.cards.isEmpty {
            switch section.kind {
            case .songs: add("songs", String(localized: "Songs"))
            case .albums: if section.id == firstAlbums { add("discography", String(localized: "Discography")) }
            case .videos: add("videos", String(localized: "Videos"))
            case .playlists: add("playlists", String(localized: "Playlists"))
            case .similar: add("similar", String(localized: "Similar"))
            case .other: break
            }
        }
        if aboutVisible { add("about", String(localized: "About")) }
        return out
    }

    private var link: String { "https://music.youtube.com/channel/\(browseId)" }

    // MARK: The page

    @ViewBuilder
    private func pageContent(_ page: ArtistPage, width: CGFloat, height: CGFloat,
                             statusTop: CGFloat, proxy: ScrollViewProxy) -> some View {
        let heroHeight = min(width, height * 0.62)
        let hasHero = !page.thumbnail.isEmpty
        let nameTop = hasHero ? heroHeight - 96 : statusTop + ArtistMetrics.bar + 8
        let list = chips
        let pinnedHeight = statusTop + ArtistMetrics.bar + (list.count >= 2 ? ArtistMetrics.chipRow : 0)
        let collapseAt = max(1, nameTop - statusTop - ArtistMetrics.bar + 40)
        VStack(alignment: .leading, spacing: 0) {
            header(page, width: width, heroHeight: heroHeight, hasHero: hasHero, nameTop: nameTop)
                .background(ScrollMark(space: Self.space) { $0.minY <= -collapseAt } onChange: { now in
                    if scroll.collapsed != now { withAnimation(.easeInOut(duration: 0.15)) { scroll.collapsed = now } }
                })

            if let you {
                YouAndArtistCard(artistName: page.name, you: you,
                                 onPlayFavourites: inRoomAsGuest ? nil : { playFavourites(page) })
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .transition(.opacity)
            }
            if let release = latestRelease {
                LatestReleaseCard(release: release.item, year: release.year,
                                  onOpen: { openAlbum = release.item },
                                  onPlay: inRoomAsGuest ? nil : { playAlbum(release.item) })
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
            }
            if list.count >= 2 {
                ArtistPageChips(scroll: scroll, chips: list) { chip in
                    jump(to: chip, proxy: proxy)
                }
                .padding(.top, 10)
            } else {
                Spacer().frame(height: 8)
            }

            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                sectionView(section, index: index, pinnedHeight: pinnedHeight)
            }

            if aboutVisible {
                anchor("about", pinnedHeight: pinnedHeight)
                ArtistAboutCard(subscribers: subscribers, monthly: monthly,
                                text: showDescription ? about.body : nil,
                                hasWikipediaCredit: about.credit != nil) { showAbout = true }
                    .padding(.horizontal, 16)
                    .padding(.top, 20)
            }
            links
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .background(ScrollMark(space: Self.space) { $0.maxY <= height } onChange: { now in
                    if scroll.atEnd != now { scroll.atEnd = now }
                })
        }
        .playerBottomPadding()
    }

    /// Where a chip lands: a mark the pinned bar's height above the part, so the
    /// part comes to rest just under the bar.
    private func anchor(_ id: String, pinnedHeight: CGFloat) -> some View {
        Color.clear
            .frame(height: pinnedHeight)
            .id("anchor_" + id)
            .background(ScrollMark(space: Self.space) { $0.minY <= 1 } onChange: { now in
                if now { scroll.passed.insert(id) } else { scroll.passed.remove(id) }
            })
            .padding(.top, -pinnedHeight)
            .allowsHitTesting(false)
    }

    private func jump(to chip: ArtistChip, proxy: ScrollViewProxy) {
        withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo("anchor_" + chip.id, anchor: .top) }
    }

    // MARK: Header

    private func header(_ page: ArtistPage, width: CGFloat, heroHeight: CGFloat, hasHero: Bool,
                        nameTop: CGFloat) -> some View {
        let showsFollow = auth.isLoggedIn && page.channelId != nil
        let isFollowing = following ?? page.following
        // The width the name has beside Follow, to tell whether it fits in two lines.
        let nameWidth = width - 32 - (showsFollow ? ArtistFollowPill.width(following: isFollowing) + 12 : 0)
        return ZStack(alignment: .top) {
            if hasHero {
                RemoteImage(url: page.thumbnailURL, size: 1080, logo: false) { palette.surfaceHigh }
                    .frame(maxWidth: .infinity)
                    .frame(height: heroHeight)
                    .clipped()
                    .mask {
                        LinearGradient(stops: [.init(color: .black, location: 0),
                                               .init(color: .black, location: max(0, 1 - min(200, heroHeight * 0.56) / heroHeight)),
                                               .init(color: .clear, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .allowsHitTesting(false)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom, spacing: 12) {
                    ArtistHeaderName(name: page.name.isEmpty ? "Unknown" : page.name, width: nameWidth)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if showsFollow {
                        ArtistFollowPill(following: isFollowing) { toggleFollow() }
                            .disabled(followBusy)
                            .frame(maxWidth: 160)
                            .padding(.bottom, 4)
                    }
                }
                ArtistStatsLine(subscribers: subscribers, monthly: monthly)
                    .padding(.top, 6)
                ArtistActionRow(onPlay: canPlayAll ? { playAll() } : nil,
                                onShuffle: inRoomAsGuest ? nil : { shuffle() },
                                onRadio: page.radioPlaylistId == nil || inRoomAsGuest ? nil : { radio() })
                    .padding(.top, 16)
            }
            .padding(.horizontal, 16)
            .padding(.top, nameTop)
        }
    }

    private func skeleton(width: CGFloat, height: CGFloat, statusTop: CGFloat) -> some View {
        let heroHeight = min(width, height * 0.62)
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .top) {
                SkeletonBox(height: heroHeight, corner: 0)
                    .mask { LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom) }
                VStack(alignment: .leading, spacing: 0) {
                    SkeletonBox(width: width * 0.6, height: 40, corner: 8)
                    SkeletonBox(width: width * 0.7, height: 14).padding(.top, 10)
                    HStack(spacing: 10) {
                        SkeletonBox(height: 52, corner: 26)
                        SkeletonBox(width: 52, height: 52, corner: 26)
                        SkeletonBox(width: 52, height: 52, corner: 26)
                    }
                    .padding(.top, 16)
                }
                .padding(.horizontal, 16)
                .padding(.top, heroHeight - 96)
            }
            SkeletonTrackList(rows: 6).padding(.top, 16)
        }
    }

    // MARK: Top bar

    private func topBar(proxy: ScrollViewProxy) -> some View {
        let name = page?.name ?? ""
        return ArtistTopBar(scroll: scroll, name: name, chips: chips,
                            onBack: { dismiss() },
                            onSearch: page == nil ? nil : { openSearch() },
                            onShare: name.isEmpty ? nil : { shareCard() },
                            onMore: name.isEmpty ? nil : { showMenu = true },
                            onPlay: canPlayAll ? { playAll() } : nil,
                            onChip: { jump(to: $0, proxy: proxy) })
    }

    // MARK: Sections

    @ViewBuilder
    private func sectionView(_ section: ArtistSection, index: Int, pinnedHeight: CGFloat) -> some View {
        let firstOfKind = sections.first { $0.kind == section.kind }?.id == section.id
        switch section.kind {
        case .songs:
            if firstOfKind { anchor("songs", pinnedHeight: pinnedHeight) }
            ArtistSectionTitle(title: section.title,
                               onPlayAll: canPlayAll ? { playAll() } : nil,
                               onSeeAll: seeAllAction(section))
            ForEach(Array(section.songs.enumerated()), id: \.element.id) { rank, song in
                ArtistTopSongRow(rank: rank + 1, track: song, player: player) { tapSong(song) }
            }
        case .albums:
            if section.id == albumSections.first?.id {
                anchor("discography", pinnedHeight: pinnedHeight)
                discography
            } else if !albumSections.contains(where: { $0.id == section.id }) {
                shelf(section)
            }
        case .videos:
            if firstOfKind { anchor("videos", pinnedHeight: pinnedHeight) }
            ArtistSectionTitle(title: section.title, onSeeAll: seeAllAction(section))
            ArtistVideoRow(videos: section.cards, player: player) { open($0) }
        case .playlists:
            if firstOfKind { anchor("playlists", pinnedHeight: pinnedHeight) }
            shelf(section)
        case .similar:
            if firstOfKind { anchor("similar", pinnedHeight: pinnedHeight) }
            ArtistSectionTitle(title: section.title, onSeeAll: seeAllAction(section))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 4) {
                    ForEach(section.cards) { artist in
                        SimilarArtistTile(artist: artist,
                                          following: similarFollowing[artist.browseId ?? ""] ?? false,
                                          onTap: { open(artist) },
                                          onFollow: auth.isLoggedIn && artist.browseId != nil
                                              ? { toggleFollow(similar: artist) } : nil)
                    }
                }
                .padding(.horizontal, 12)
            }
        case .other:
            shelf(section)
        }
    }

    @ViewBuilder private var discography: some View {
        let rows = albumSections
        let selected = min(max(discographyTab, 0), max(rows.count - 1, 0))
        if rows.indices.contains(selected) {
            let section = rows[selected]
            ArtistSectionTitle(title: String(localized: "Discography"), onSeeAll: seeAllAction(section))
            if rows.count > 1 {
                DiscographySwitch(labels: rows.map { "\($0.title) · \($0.cards.count)" },
                                  selected: selected) { discographyTab = $0 }
                    .padding(.bottom, 8)
            }
            cardRow(section.cards, key: "disco_\(selected)")
        }
    }

    @ViewBuilder private func shelf(_ section: ArtistSection) -> some View {
        ArtistSectionTitle(title: section.title, onSeeAll: seeAllAction(section))
        cardRow(section.cards, key: section.id.uuidString)
    }

    private func cardRow(_ cards: [HomeItem], key: String) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 0) {
                ForEach(cards) { card in
                    let isAlbum = (card.browseId ?? "").hasPrefix("MPRE")
                    ArtistGridCard(item: card, onOpen: { open(card) },
                                   onPlay: isAlbum && !inRoomAsGuest ? { playAlbum(card) } : nil)
                }
            }
            .padding(.horizontal, 10)
        }
        .id(key)
    }

    private var links: some View {
        ArtistLinkFlow(spacing: 8) {
            ArtistLinkChip(icon: "globe", label: "YouTube channel") {
                openURL("https://www.youtube.com/channel/\(page?.channelId ?? browseId)")
            }
            ArtistLinkChip(icon: "link", label: "Copy link") { copyLink() }
            ArtistLinkChip(icon: "square.and.arrow.up", label: "Share artist") { shareCard() }
        }
    }

    private var aboutSheet: some View {
        ArtistAboutSheet(name: page?.name ?? "", thumbnail: page?.thumbnailURL,
                         subscribers: subscribers, monthly: monthly,
                         text: showDescription ? about.body : nil, credit: about.credit)
            .environment(\.palette, palette)
    }

    // MARK: The ⋮ menu

    @ViewBuilder private var pageMenu: some View {
        if !topSongs.isEmpty {
            if !inRoomAsGuest {
                Button("Play top songs next") {
                    for song in topSongs { player.playNext(song) }
                }
                Button("Add top songs to queue") { player.addToQueue(topSongs) }
            }
            Button("Download top songs") { downloadTop() }
            Button("Add top songs to playlist") { addingToPlaylist = true }
        }
        Button("Share artist card") { shareCard() }
        Button("Copy link") { copyLink() }
        Button("Open in YouTube Music") { openURL(link) }
        if let page {
            Button(dial.isPinned(browseId) ? LocalizedStringKey("Unpin from speed dial")
                                           : LocalizedStringKey("Pin to speed dial")) {
                dial.toggle(HomeItem(title: page.name, subtitle: page.subscribers, thumbnail: page.thumbnail,
                                     videoId: nil, browseId: browseId, isCircular: true))
            }
        }
    }

    // MARK: Notice

    @ViewBuilder private var noticeView: some View {
        if let notice {
            Text(verbatim: notice)
                .font(.blaze(14, .medium))
                .foregroundStyle(palette.onSurface)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(palette.surfaceHigh))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                .padding(.bottom, 40)
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }

    private func show(_ text: String) {
        withAnimation { notice = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            await MainActor.run { withAnimation { if notice == text { notice = nil } } }
        }
    }

    // MARK: Actions

    private var inRoomAsGuest: Bool {
        ListenTogether.shared.state == .inRoom && !ListenTogether.shared.isHost
    }

    private var canPlayAll: Bool {
        !inRoomAsGuest && (!topSongs.isEmpty || page?.shufflePlaylistId != nil)
    }

    private func seeAllAction(_ section: ArtistSection) -> (() -> Void)? {
        guard let more = section.moreBrowseId, !more.isEmpty else { return nil }
        return {
            if more.hasPrefix("VL") {
                openAlbum = HomeItem(title: section.title, subtitle: page?.name ?? "", thumbnail: page?.thumbnail ?? "",
                                     videoId: nil, browseId: more, isCircular: false)
            } else {
                seeAll = HomeSection(title: section.title, items: section.cards, isSongs: false,
                                     browseId: more, params: section.moreParams)
            }
        }
    }

    private func open(_ item: HomeItem) {
        if let videoId = item.videoId, !videoId.isEmpty, item.browseId == nil {
            guard !inRoomAsGuest else { return }
            player.playWithRadio(item.asTrack)
            player.openFullPlayer()
        } else if let id = item.browseId, item.isCircular || id.hasPrefix("UC") {
            openArtist = ArtistRoute(browseId: id)
        } else if item.browseId != nil {
            openAlbum = item
        }
    }

    /// A top song: the one playing pauses or carries on; another plays with its radio after it.
    private func tapSong(_ song: Track) {
        guard !inRoomAsGuest else { return }
        if player.current?.videoId == song.videoId {
            player.toggle()
        } else {
            player.playWithRadio(song)
            player.openFullPlayer()
        }
    }

    /// Every song of theirs, in order: the whole list behind Top songs, else the top songs.
    private func playAll() {
        guard !inRoomAsGuest, let page else { return }
        let top = topSongs
        Task {
            var songs: [Track] = []
            if let more = songSection?.moreBrowseId, more.hasPrefix("VL") {
                songs = await YouTube.playlist(browseId: more)
            }
            if songs.isEmpty { songs = top }
            if songs.isEmpty, let mix = page.shufflePlaylistId {
                songs = await YouTube.radioPage(playlistId: mix).tracks
            }
            await MainActor.run {
                guard !songs.isEmpty else { return }
                player.play(songs, startAt: 0)
                player.openFullPlayer()
            }
        }
    }

    /// Their shuffle mix, shuffled; the top songs shuffled when YouTube gives none.
    private func shuffle() {
        guard let page else { return }
        let top = topSongs
        Task {
            var songs: [Track] = []
            if let mix = page.shufflePlaylistId {
                songs = await YouTube.radioPage(playlistId: mix).tracks
            }
            if songs.isEmpty { songs = top }
            await MainActor.run {
                guard !songs.isEmpty else { return }
                player.play(songs.shuffled(), startAt: 0)
                player.openFullPlayer()
            }
        }
    }

    /// The artist's radio: their songs and songs like them.
    private func radio() {
        guard let mix = page?.radioPlaylistId else { return }
        Task {
            let songs = await YouTube.radioPage(playlistId: mix).tracks
            await MainActor.run {
                guard !songs.isEmpty else { return }
                player.play(songs, startAt: 0)
                player.openFullPlayer()
            }
        }
    }

    private func playAlbum(_ album: HomeItem) {
        guard let id = album.browseId else { return }
        Task {
            let songs = await YouTube.playlist(browseId: id)
            await MainActor.run {
                guard !songs.isEmpty else { return }
                player.play(songs, startAt: 0)
                player.openFullPlayer()
            }
        }
    }

    /// Your own most played songs by them, as a list.
    private func playFavourites(_ page: ArtistPage) {
        let songs = ArtistListening.favourites(ids: ids(of: page), name: page.name)
        guard !songs.isEmpty else { return }
        player.play(songs, startAt: 0)
        player.openFullPlayer()
    }

    private func downloadTop() {
        let missing = topSongs.filter { !downloads.isDownloaded($0.videoId) }
        if missing.isEmpty {
            show(String(localized: "The top songs are already saved"))
        } else {
            show(missing.count == 1 ? String(localized: "Downloading 1 song")
                                    : String(localized: "Downloading \(missing.count) songs"))
            downloads.downloadAll(missing)
        }
    }

    private func copyLink() {
        UIPasteboard.general.string = link
        show(String(localized: "Link copied"))
    }

    private func openURL(_ string: String) {
        guard let url = URL(string: string) else { return }
        UIApplication.shared.open(url)
    }

    private func shareCard() {
        guard !sharing, let page else { return }
        sharing = true
        show(String(localized: "Making the picture…"))
        let you = self.you
        let link = self.link
        Task {
            let image = await ArtistShareCard.render(name: page.name, photo: page.thumbnailURL, you: you)
            await MainActor.run {
                sharing = false
                var items: [Any] = []
                if let image { items.append(image) }
                if let url = URL(string: link) { items.append(url) }
                LyricShare.present(items)
            }
        }
    }

    private func toggleFollow() {
        guard let channelId = page?.channelId, !followBusy else { return }
        let currently = following ?? page?.following ?? false
        let wanted = !currently
        following = wanted
        followBusy = true
        Task {
            let ok = await YouTube.setFollowing(wanted, channelId: channelId)
            await MainActor.run {
                followBusy = false
                if !ok { following = currently }
            }
        }
    }

    private func toggleFollow(similar artist: HomeItem) {
        guard let id = artist.browseId else { return }
        let currently = similarFollowing[id] ?? false
        similarFollowing[id] = !currently
        Task {
            let ok = await YouTube.setFollowing(!currently, channelId: id)
            await MainActor.run { if !ok { similarFollowing[id] = currently } }
        }
    }

    // MARK: Search

    private func openSearch() {
        withAnimation(.easeInOut(duration: 0.2)) { searchOpen = true }
        guard allSongs == nil else { return }
        guard let more = songSection?.moreBrowseId, more.hasPrefix("VL") else {
            allSongs = []
            return
        }
        Task {
            let songs = await YouTube.playlist(browseId: more)
            await MainActor.run { allSongs = songs }
        }
    }

    /// What the search inside the artist looks through: the songs on the page,
    /// their whole song list once it arrives, their videos, and this phone's own
    /// songs by them.
    private var searchCandidates: [ArtistSearchHit] {
        guard let page else { return [] }
        let videos = sections.filter { $0.kind == .videos }.flatMap(\.cards).map(\.asTrack)
        let online = (topSongs + (allSongs ?? []) + videos).map { ArtistSearchHit(track: $0, ownList: false) }
        let mine = ArtistListening.ownSongs(ids: ids(of: page), name: page.name, player: player)
            .map { ArtistSearchHit(track: $0, ownList: true) }
        var seen = Set<String>()
        return (online + mine).filter { !$0.track.videoId.isEmpty && seen.insert($0.track.videoId).inserted }
    }
}

/// Reports when a view crosses a line in the page's scroll, and only then: a
/// frame of scrolling changes nothing on screen unless the line is crossed.
struct ScrollMark: View {
    let space: String
    let test: (CGRect) -> Bool
    let report: (Bool) -> Void

    init(space: String, _ test: @escaping (CGRect) -> Bool, onChange report: @escaping (Bool) -> Void) {
        self.space = space
        self.test = test
        self.report = report
    }

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .onChange(of: test(geo.frame(in: .named(space))), initial: true) { _, now in report(now) }
        }
    }
}

/// The artist's name under the photo. Short names are big; longer ones step
/// down and may take two lines. A name that still doesn't fit in two lines
/// (beside Follow, or with large text) goes on one line and scrolls through
/// once, then rests at its start, instead of being cut off with "…". Which way
/// is worked out from the width before it is drawn, so the page never jumps.
struct ArtistHeaderName: View {
    @Environment(\.palette) private var palette
    let name: String
    /// The width the name has.
    let width: CGFloat

    var body: some View {
        let size: CGFloat = name.count > 16 ? 30 : 40
        let font = Font.blaze(size, .bold, relativeTo: .largeTitle)
        if Self.fitsInTwoLines(name, size: size, width: width) {
            Text(verbatim: name)
                .font(font)
                .foregroundStyle(palette.onSurface)
                .lineLimit(2)
        } else {
            ArtistNameMarquee(text: name, font: font, color: palette.onSurface)
        }
    }

    static func fitsInTwoLines(_ name: String, size: CGFloat, width: CGFloat) -> Bool {
        guard width > 0 else { return true }
        let ui = UIFont.systemFont(ofSize: UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: size),
                                   weight: .bold)
        let needed = (name as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                     options: [.usesLineFragmentOrigin],
                                                     attributes: [.font: ui], context: nil)
        return ceil(needed.height) <= ceil(ui.lineHeight * 2) + 1
    }
}

/// A long artist name goes by once, a moment after the page opens, fast enough
/// to read (40 points a second), then rests at its start. The right edge fades
/// so the resting name doesn't end on half a letter. With Reduce Motion on it
/// stays still. Only a name too long for its space moves.
struct ArtistNameMarquee: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String
    let font: Font
    let color: Color

    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private var overflows: Bool { boxWidth > 0 && textWidth > boxWidth + 0.5 }
    /// The space before the name comes round again: a third of the box, as Android's marquee.
    private var gap: CGFloat { max(boxWidth / 3, 24) }

    var body: some View {
        label
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                HStack(spacing: gap) {
                    label
                    if overflows { label }
                }
                .fixedSize()
                .offset(x: offset)
            }
            .clipped()
            .mask { fade }
            .background {
                GeometryReader { box in
                    Color.clear
                        .onAppear { boxWidth = box.size.width }
                        .onChange(of: box.size.width) { _, now in boxWidth = now }
                }
            }
            .background {
                label
                    .fixedSize()
                    .hidden()
                    .background {
                        GeometryReader { measured in
                            Color.clear
                                .onAppear { textWidth = measured.size.width }
                                .onChange(of: measured.size.width) { _, now in textWidth = now }
                        }
                    }
            }
            .task(id: "\(text)|\(overflows)") { await scrollOnce() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: text))
    }

    private var label: some View {
        Text(verbatim: text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
    }

    @ViewBuilder private var fade: some View {
        if overflows {
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black, location: max(0, 1 - 24 / boxWidth)),
                                   .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        } else {
            Color.black
        }
    }

    private func scrollOnce() async {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { offset = 0 }
        guard overflows, !reduceMotion else { return }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        guard !Task.isCancelled else { return }
        let distance = textWidth + gap
        let seconds = Double(distance / 40)
        withAnimation(.linear(duration: seconds)) { offset = -distance }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        guard !Task.isCancelled else { return }
        // The copy behind it now sits exactly where the name began: swap back unseen.
        withTransaction(still) { offset = 0 }
    }
}

/// A numbered top song: its place, the song, and its ⋮ menu. Liked, explicit and
/// a Saved mark once it is downloaded sit before the artist.
struct ArtistTopSongRow: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var downloads = Downloads.shared
    let rank: Int
    let track: Track
    @ObservedObject var player: Player
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onTap) {
                HStack(spacing: 0) {
                    Text(verbatim: String(rank))
                        .font(.blaze(14, .bold))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .lineLimit(1)
                        .frame(width: 24)
                        .padding(.leading, 8)
                    HStack(spacing: 12) {
                        RemoteImage(url: track.thumbnailURL, size: 56) { palette.onSurface.opacity(0.10) }
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay {
                                if player.current?.videoId == track.videoId {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.4))
                                    PlayingBars(color: .white, height: 16)
                                        .opacity(player.isPlaying ? 1 : 0.6)
                                }
                            }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: track.title)
                                .font(.blaze(16, .semibold))
                                .foregroundStyle(palette.onSurface)
                                .lineLimit(1)
                            HStack(spacing: 4) {
                                badges
                                Text(verbatim: line)
                                    .font(.blaze(14))
                                    .foregroundStyle(palette.onSurfaceVariant)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 8)
                    .padding(.vertical, 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            SongRowMenu(track: track, player: player)
                .padding(.trailing, 8)
        }
    }

    private var line: String {
        track.duration > 0 ? "\(track.artist) • \(artistTime(track.duration))" : track.artist
    }

    @ViewBuilder private var badges: some View {
        if player.favorites.contains(track.videoId) {
            Image(systemName: "heart.fill")
                .font(.system(size: 11))
                .foregroundStyle(palette.accent)
        }
        if track.isExplicit {
            Image(systemName: "e.square.fill")
                .font(.system(size: 12))
                .foregroundStyle(palette.onSurfaceVariant)
        }
        if downloads.isDownloaded(track.videoId) {
            HStack(spacing: 2) {
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 12, weight: .semibold))
                Text("Saved")
                    .font(.blaze(11, .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.accent)
            .padding(.trailing, 2)
        } else {
            DownloadRing(videoId: track.videoId)
        }
    }
}

/// The links under About, wrapping onto a new line when they do not fit.
struct ArtistLinkFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += row + spacing
                x = 0
                row = 0
            }
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += row + spacing
                x = bounds.minX
                row = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}

/// The Videos row. It watches the player itself, to mark the video playing.
struct ArtistVideoRow: View {
    let videos: [HomeItem]
    @ObservedObject var player: Player
    let onTap: (HomeItem) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(videos) { video in
                    ArtistVideoCard(video: video, isActive: player.current?.videoId == video.videoId) {
                        onTap(video)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// Where the artist page is scrolled to: whether the photo has gone (the bar is
/// pinned), which parts have reached the bar, and whether the end is in view.
final class ArtistScrollState: ObservableObject {
    @Published var collapsed = false
    @Published var passed: Set<String> = []
    @Published var atEnd = false

    /// The chip of the part under the bar: the last one at the end of the page.
    func active(in chips: [ArtistChip]) -> String? {
        if atEnd { return chips.last?.id }
        return chips.last { passed.contains($0.id) }?.id ?? chips.first?.id
    }
}

/// The chip row in the page: the first chip lit until the bar is pinned, then the part on screen.
struct ArtistPageChips: View {
    @ObservedObject var scroll: ArtistScrollState
    let chips: [ArtistChip]
    let onTap: (ArtistChip) -> Void

    var body: some View {
        ArtistSectionChips(chips: chips, selected: scroll.collapsed ? scroll.active(in: chips) : chips.first?.id,
                           onTap: onTap)
    }
}

/// The bar at the top. Over the photo: back, and Search, Share and ⋮ as round
/// buttons with their own scrim. Once the photo has scrolled away: a solid bar
/// with the name and a small Play button, and the chips with the part on screen lit.
struct ArtistTopBar: View {
    @Environment(\.palette) private var palette
    @ObservedObject var scroll: ArtistScrollState
    let name: String
    let chips: [ArtistChip]
    let onBack: () -> Void
    let onSearch: (() -> Void)?
    let onShare: (() -> Void)?
    let onMore: (() -> Void)?
    let onPlay: (() -> Void)?
    let onChip: (ArtistChip) -> Void

    var body: some View {
        ZStack(alignment: .top) {
            if scroll.collapsed {
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        barButton("chevron.left", "Back", action: onBack)
                        // A name too long for the bar scrolls through once, then rests at its start.
                        ArtistNameMarquee(text: name, font: .blaze(22, .bold), color: palette.onSurface)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let onPlay {
                            Button(action: onPlay) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(palette.onAccent)
                                    .frame(width: 40, height: 40)
                                    .background(Circle().fill(artistPlayGradient(palette)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Play"))
                            .padding(.trailing, onMore == nil ? 8 : 0)
                        }
                        if let onMore { barButton("ellipsis", "More", action: onMore) }
                    }
                    .frame(height: ArtistMetrics.bar)
                    .padding(.horizontal, 4)
                    if chips.count >= 2 {
                        ArtistSectionChips(chips: chips, selected: scroll.active(in: chips), onTap: onChip)
                    }
                    Rectangle().fill(palette.onSurface.opacity(0.10)).frame(height: 0.5)
                }
                .background(palette.scaffold.ignoresSafeArea(edges: .top))
                .transition(.opacity)
            } else {
                HStack(spacing: 8) {
                    ArtistOverlayButton(icon: "chevron.left", label: "Back", action: onBack)
                    Spacer(minLength: 0)
                    if let onSearch { ArtistOverlayButton(icon: "magnifyingglass", label: "Search", action: onSearch) }
                    if let onShare { ArtistOverlayButton(icon: "square.and.arrow.up", label: "Share", action: onShare) }
                    if let onMore { ArtistOverlayButton(icon: "ellipsis", label: "More", action: onMore) }
                }
                .frame(height: ArtistMetrics.bar)
                .padding(.horizontal, 10)
                .transition(.opacity)
            }
        }
    }

    private func barButton(_ icon: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(palette.onSurface)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}
