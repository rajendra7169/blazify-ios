import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Wrapped: the year told page by page, swiped upwards, each page with a song of the year
/// under it. The same pages, words and songs as the Android app.
struct WrappedView: View {
    @ObservedObject var player: Player
    /// Opened from the Home card's Video: straight to the last page with the video maker up, once
    /// the year has been counted.
    var startWithVideo = false
    let onClose: () -> Void

    @ObservedObject private var store = WrappedStore.shared
    @StateObject private var audio = WrappedAudio()
    /// The year video maker, over Wrapped. It plays the songs itself, so Wrapped's music waits.
    @State private var showVideo = false
    /// Only the first time, not again when the view comes back.
    @State private var videoOpened = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.palette) private var appPalette
    /// Where the pages are scrolled to, page by page with the fraction between. Kept out of this
    /// view's own state, so a swipe redraws only the counter on the edge and not every page.
    @State private var scroll = WrappedScrollTracker()
    @State private var page: WrappedPageKind? = .welcome
    @State private var message: WrappedMessage?
    /// Whether the app's own music was playing when Wrapped opened, to start it again after.
    @State private var resumeMain = false

    private var pages: [WrappedPageKind] {
        // A year of songs without albums skips the three album pages instead of showing 0 albums
        // and "No data available" twice.
        let noAlbums = store.isDataReady && store.stats.totalAlbums == 0
        let albumPages: Set<WrappedPageKind> = [.totalAlbums, .topAlbum, .top5Albums]
        return WrappedPageKind.allCases.filter { !(noAlbums && albumPages.contains($0)) }
    }

    var body: some View {
        let palette = WrappedPalette.of(dark: appPalette.dark)
        GeometryReader { screen in
            ZStack(alignment: .top) {
                // The pages run under the top bar, so their light fills the screen; their content
                // is kept clear of the bar.
                ZStack {
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(pages.enumerated()), id: \.element) { index, kind in
                                content(kind)
                                    .containerRelativeFrame([.horizontal, .vertical])
                                    .background {
                                        GeometryReader { geo in
                                            Color.clear.preference(
                                                key: WrappedScrollKey.self,
                                                value: CGFloat(index) - geo.frame(in: .scrollView).minY / max(geo.size.height, 1))
                                        }
                                    }
                                    .modifier(WrappedSinkBack(dark: palette.dark))
                                    .id(kind)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $page)
                    .scrollIndicators(.hidden)
                    .onPreferenceChange(WrappedScrollKey.self) { value in
                        if let value { scroll.position = value }
                    }

                    WrappedProgress(tracker: scroll, count: pages.count)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        .allowsHitTesting(false)

                    let index = page.flatMap { pages.firstIndex(of: $0) } ?? 0
                    if index >= 2, index < pages.count - 1 {
                        WrappedSwipeHint()
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, 18)
                            .transition(.opacity.animation(.easeIn(duration: 0.6).delay(1.8)))
                            .id(index)
                    }
                }
                .environment(\.wrappedTopInset, screen.safeAreaInsets.top + 56)
                .ignoresSafeArea(edges: [.top, .bottom])
                topBar(palette)
            }
        }
        .background(palette.background.ignoresSafeArea())
        .environment(\.wrappedBeat, audio.beat)
        .environment(\.wrappedPalette, palette)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            if player.isPlaying {
                resumeMain = true
                player.toggle()
            }
        }
        .onDisappear {
            audio.release()
            if resumeMain, !player.isPlaying { player.toggle() }
        }
        .task {
            await store.prepare()
            if message == nil { message = WrappedMessage.pick(minutes: store.stats.totalMinutes) }
            // Every song is looked up now, in the order the pages need them, then the rest of
            // the year's top ten, which carry on when a page is lingered on.
            audio.prime(pages.compactMap { store.trackMap[$0] } + store.stats.topSongs.prefix(10).map(\.id))
            if startWithVideo, !videoOpened, store.isDataReady {
                videoOpened = true
                page = pages.last
                openVideo()
            }
            playPage()
        }
        .onChange(of: page) { _, _ in playPage() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { if !showVideo { audio.resume() } } else { audio.pause() }
        }
        .fullScreenCover(isPresented: $showVideo, onDismiss: { audio.resume() }) {
            YearVideoView(player: player)
        }
    }

    /// Makes and shares the year video, from the share button at the top or the last page.
    private func openVideo() {
        audio.pause()
        showVideo = true
    }

    private func topBar(_ palette: WrappedPalette) -> some View {
        HStack(spacing: 0) {
            // Round backs so the buttons read on any page behind them.
            Button(action: onClose) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(palette.text)
                    .frame(width: 42, height: 42)
                    .background(palette.text.opacity(0.10), in: Circle())
            }
            .padding(.horizontal, 4)
            .accessibilityLabel(Text("Back"))
            // The Blaze stamp on every page: glyph, BLAZIFY WRAPPED and the year, and the music's
            // beat beside it.
            HStack(spacing: 8) {
                Image(bundleImage: "blaze_logo_white")
                    .renderingMode(.template)
                    .resizable().scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(palette.accent)
                    .wrappedBeatScale(0.18)
                Text(verbatim: "BLAZIFY " + String(localized: "Wrapped").uppercased() + " \(WrappedYear.year())")
                    .font(.system(size: 13, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                WrappedBeatBars()
                    .padding(.leading, 2)
            }
            .padding(.leading, 8)
            Spacer(minLength: 0)
            // Share makes and shares the year video.
            Button(action: openVideo) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.text)
                    .frame(width: 42, height: 42)
                    .background(palette.text.opacity(0.10), in: Circle())
            }
            .padding(.horizontal, 4)
            .accessibilityLabel(Text("Your year as a video"))
            Button { audio.toggleMute() } label: {
                Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.text)
                    .frame(width: 42, height: 42)
                    .background(palette.text.opacity(0.10), in: Circle())
            }
            .padding(.horizontal, 4)
            .accessibilityLabel(Text(audio.isMuted ? "Unmute" : "Mute"))
            // As much room at the right edge as the back button has at the left.
            Spacer().frame(width: 8)
        }
        .padding(.horizontal, 4)
        .frame(height: 56)
    }

    private func playPage() {
        // The video maker plays the songs itself; nothing should start under it.
        guard !showVideo, store.isDataReady, !store.trackMap.isEmpty else { return }
        let current = page ?? pages.first
        guard let current else { return }
        audio.playTrack(store.trackMap[current])
        // The next page's song waits buffered at its chorus, so the swipe fades straight in.
        if let index = pages.firstIndex(of: current), index + 1 < pages.count {
            audio.preload(store.trackMap[pages[index + 1]])
        }
    }

    private func go(to kind: WrappedPageKind) {
        withAnimation(.easeInOut(duration: 0.45)) { page = kind }
    }

    private func visible(_ kind: WrappedPageKind) -> Bool { page == kind }

    @ViewBuilder private func content(_ kind: WrappedPageKind) -> some View {
        let stats = store.stats
        switch kind {
        case .welcome:
            WrappedIntroPage { go(to: .minutesTease) }
        case .minutesTease:
            WrappedMinutesTeasePage(message: message, isDataReady: store.isDataReady, isVisible: visible(kind)) {
                go(to: .minutesReveal)
            }
        case .minutesReveal:
            WrappedMinutesPage(message: message, totalMinutes: stats.totalMinutes, isVisible: visible(kind))
        case .totalSongs:
            WrappedCountPage(title: String(localized: "You've listened to"), count: stats.uniqueSongs,
                             subtitle: String(localized: "unique songs!"), isVisible: visible(kind))
        case .topSong:
            let song = stats.topSongs.first
            WrappedHeroPage(title: String(localized: "Your most played song is"),
                            image: song?.track.artURL(size: 544), circle: false,
                            name: song?.track.title ?? String(localized: "No data available"),
                            detail: song?.track.artist,
                            minutesLine: String(localized: "You've listened for \(song?.minutes ?? 0) minutes!"),
                            isVisible: visible(kind))
        case .top5Songs:
            WrappedTopFivePage(title: String(localized: "Your top songs of the year"),
                               items: stats.topSongs.prefix(5).map { song -> WrappedRankItem in
                                   let minutes = String(localized: "\(song.minutes) minutes")
                                   let sub = [song.track.artist, minutes].filter { !$0.isEmpty }.joined(separator: " · ")
                                   return WrappedRankItem(id: song.id, image: song.track.artURL(size: 160),
                                                          title: song.track.title, subtitle: sub)
                               },
                               isVisible: visible(kind), circle: false)
        case .totalAlbums:
            WrappedCountPage(title: String(localized: "You've listened to"), count: stats.totalAlbums,
                             subtitle: String(localized: "unique albums!"), isVisible: visible(kind))
        case .topAlbum:
            let album = stats.topAlbum
            WrappedHeroPage(title: String(localized: "Your top album is"),
                            image: album.flatMap { URL(string: $0.thumbnail) }, circle: false,
                            name: album?.title ?? String(localized: "No data available"),
                            detail: album?.artists,
                            minutesLine: String(localized: "You've listened to this album for \(album?.minutes ?? 0) minutes!"),
                            isVisible: visible(kind))
        case .top5Albums:
            WrappedTopFivePage(title: String(localized: "Your top 5 albums"),
                               items: stats.topAlbums.prefix(5).map { album in
                                   WrappedRankItem(id: album.id, image: URL(string: album.thumbnail), title: album.title,
                                                   subtitle: String(localized: "\(album.minutes) minutes"))
                               },
                               isVisible: visible(kind), circle: false)
        case .totalArtists:
            WrappedCountPage(title: String(localized: "You've listened to"), count: stats.uniqueArtists,
                             subtitle: String(localized: "unique artists!"), isVisible: visible(kind))
        case .topArtist:
            let artist = stats.topArtists.first
            WrappedHeroPage(title: String(localized: "Your top artist of the year is"),
                            image: artist?.picture.flatMap { URL(string: $0) }, circle: true,
                            name: artist?.name ?? String(localized: "No data available"), detail: nil,
                            minutesLine: String(localized: "You've listened to them for \(artist?.minutes ?? 0) minutes!"),
                            isVisible: visible(kind))
        case .top5Artists:
            WrappedTopFivePage(title: String(localized: "Your top artists of the year"),
                               items: stats.topArtists.map { artist in
                                   WrappedRankItem(id: artist.id, image: artist.picture.flatMap { URL(string: $0) },
                                                   title: artist.name,
                                                   subtitle: String(localized: "\(artist.minutes) minutes"))
                               },
                               isVisible: visible(kind), circle: true)
        case .playlist:
            WrappedPlaylistPage(store: store, isVisible: visible(kind))
        case .conclusion:
            WrappedConclusionPage(isVisible: visible(kind), onMakeVideo: openVideo, onClose: onClose)
        }
    }
}

/// Wrapped's place on Home: the card in season, and Wrapped itself over everything when opened.
/// Closing Wrapped leaves the card on Home for the rest of the season, so it can be opened again;
/// the card's own ✕ hides it for the year and turns off Settings › Content › Show Wrapped card,
/// which brings it back.
struct WrappedHomeSlot: View {
    @ObservedObject var player: Player
    @Environment(\.palette) private var palette
    @ObservedObject private var store = WrappedStore.shared
    @State private var open = false
    /// The card's Video: Wrapped opens on its last page with the year video maker up.
    @State private var openWithVideo = false
    @State private var hiddenNote = false
    /// The card's ✕ asks first: once hidden it stays gone for the year.
    @State private var confirmHide = false

    var body: some View {
        VStack(spacing: 0) {
            if store.showsCard {
                WrappedHomeCard(
                    ready: store.isDataReady,
                    covers: Self.covers(store.stats),
                    minutes: store.stats.totalMinutes,
                    topArtist: store.stats.topArtists.first?.name,
                    song: WrappedSongColors.of(player.hasTrack ? player.artColor : palette.accent, dark: palette.dark),
                    onOpen: { open = true },
                    onVideo: {
                        openWithVideo = true
                        open = true
                    },
                    onHide: { confirmHide = true })
                    .transition(.opacity)
                    .task {
                        await store.prepare()
                        // Only the first songs' streams and chorus points are looked up here, no
                        // audio, so Wrapped's music starts the moment it opens.
                        WrappedAudio.warm(Array(WrappedPageKind.allCases.compactMap { store.trackMap[$0] }.prefix(2)))
                    }
            } else if hiddenNote {
                Text("Found in Settings > Content")
                    .font(.blaze(13, .semibold))
                    .foregroundStyle(palette.onSurface)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(palette.surfaceHigh)
                    .clipShape(Capsule())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: store.showsCard)
        .animation(.easeInOut(duration: 0.3), value: hiddenNote)
        .alert("Hide Wrapped for this year?", isPresented: $confirmHide) {
            Button("Hide", role: .destructive) { hide() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The Wrapped card goes from Home until next December. You can bring it back in Settings › Content › Show Wrapped card.")
        }
        .fullScreenCover(isPresented: $open, onDismiss: { openWithVideo = false }) {
            WrappedView(player: player, startWithVideo: openWithVideo) { open = false }
                .environment(\.palette, palette)
        }
    }

    /// The covers on the card's wall: the year's most played songs, fifteen at most.
    static func covers(_ stats: WrappedStats) -> [URL] {
        var seen = Set<String>()
        return stats.topSongs.compactMap { $0.track.artURL(size: 200) }
            .filter { seen.insert($0.absoluteString).inserted }
            .prefix(15).map { $0 }
    }

    private func hide() {
        store.hideCard()
        hiddenNote = true
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            hiddenNote = false
        }
    }
}

/// The pages' scroll position, page by page, read by the counter on the edge alone.
final class WrappedScrollTracker: ObservableObject {
    @Published var position: CGFloat = 0
}

/// Every page on screen reports where the pages stand; any one of them is right.
struct WrappedScrollKey: PreferenceKey {
    static var defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        if value == nil { value = nextValue() }
    }
}

/// A page leaving upward sinks back: it shrinks, dims and moves at half speed while the next one
/// slides over it.
struct WrappedSinkBack: ViewModifier {
    let dark: Bool

    func body(content: Content) -> some View {
        content.visualEffect { effect, proxy in
            let height = max(proxy.size.height, 1)
            let minY = proxy.frame(in: .scrollView).minY
            let gone = min(max(-minY / height, 0), 1)
            // The page coming in rises forward a little as it slides over.
            let coming = min(max(minY / height, 0), 1)
            return effect
                .offset(y: height * gone * 0.55)
                .scaleEffect(1 - 0.10 * gone - 0.04 * coming)
                .brightness(-(dark ? 0.7 : 0.35) * gone)
        }
    }
}

/// Reels-style page counter: a thin vertical line of segments on the right edge. Pages already
/// seen and the current one are amber, the one swiping in fills as you drag, the rest are faint.
struct WrappedProgress: View {
    @ObservedObject var tracker: WrappedScrollTracker
    let count: Int
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        Canvas { ctx, size in
            let gap: CGFloat = 5
            let h = (size.height - gap * CGFloat(count - 1)) / CGFloat(count)
            let c = tracker.position
            for i in 0..<count {
                let y = CGFloat(i) * (h + gap)
                let cell = Path(roundedRect: CGRect(x: 0, y: y, width: size.width, height: h), cornerRadius: size.width / 2)
                ctx.fill(cell, with: .color(palette.faint))
                let fill = min(max(c + 1 - CGFloat(i), 0), 1)
                if fill > 0 {
                    let done = Path(roundedRect: CGRect(x: 0, y: y, width: size.width, height: h * fill),
                                    cornerRadius: size.width / 2)
                    ctx.fill(done, with: .color(CGFloat(i) <= c.rounded(.down) ? palette.accent : palette.soft))
                }
            }
        }
        .frame(width: 3, height: CGFloat(count * 22))
        .padding(.trailing, 7)
    }
}
