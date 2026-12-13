import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Wrapped: the year told page by page, swiped upwards, each page with a song of the year
/// under it. The same pages, words and songs as the Android app.
struct WrappedView: View {
    @ObservedObject var player: Player
    let onClose: () -> Void

    @ObservedObject private var store = WrappedStore.shared
    @StateObject private var audio = WrappedAudio()
    @Environment(\.scenePhase) private var scenePhase
    @State private var page: WrappedPageKind? = .welcome
    @State private var message: WrappedMessage?
    /// Whether the app's own music was playing when Wrapped opened, to start it again after.
    @State private var resumeMain = false

    private var pages: [WrappedPageKind] { WrappedPageKind.allCases }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(pages) { kind in
                        content(kind)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(kind)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .bottom)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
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
            playPage()
        }
        .onChange(of: page) { _, _ in playPage() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { audio.resume() } else { audio.pause() }
        }
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            Button(action: onClose) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel(Text("Back"))
            // The Blaze stamp on every page: glyph, BLAZIFY WRAPPED and the year.
            HStack(spacing: 8) {
                Image(bundleImage: "blaze_logo_white")
                    .renderingMode(.template)
                    .resizable().scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(WrappedColors.amber)
                Text(verbatim: "BLAZIFY " + String(localized: "Wrapped").uppercased() + " \(WrappedYear.year())")
                    .font(.system(size: 13, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { audio.toggleMute() } label: {
                Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel(Text(verbatim: "Mute"))
        }
        .padding(.horizontal, 4)
        .frame(height: 56)
    }

    private func playPage() {
        guard store.isDataReady, !store.trackMap.isEmpty, let page else { return }
        audio.play(store.trackMap[page])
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
            WrappedMinutesTeasePage(message: message, isDataReady: store.isDataReady) {
                go(to: .minutesReveal)
            }
        case .minutesReveal:
            WrappedMinutesPage(message: message, totalMinutes: stats.totalMinutes, isVisible: visible(kind))
        case .totalSongs:
            WrappedCountPage(title: String(localized: "You've listened to"), count: stats.uniqueSongs,
                             subtitle: String(localized: "unique songs!"), isVisible: visible(kind),
                             glow: WrappedGlow(x: 0.15, y: 0.25))
        case .topSong:
            let song = stats.topSongs.first
            WrappedHeroPage(title: String(localized: "Your most played song is"),
                            image: song?.track.artURL(size: 544), circle: false,
                            name: song?.track.title ?? String(localized: "No data available"),
                            detail: song?.track.artist,
                            minutesLine: String(localized: "You've listened for \(song?.minutes ?? 0) minutes!"),
                            isVisible: visible(kind), glow: WrappedGlow(x: 0.5, y: 0.38))
        case .top5Songs:
            WrappedTopFivePage(title: String(localized: "Your top songs of the year"),
                               items: stats.topSongs.prefix(5).map { song -> WrappedRankItem in
                                   let minutes = String(localized: "\(song.minutes) minutes")
                                   let sub = [song.track.artist, minutes].filter { !$0.isEmpty }.joined(separator: " · ")
                                   return WrappedRankItem(id: song.id, image: song.track.artURL(size: 160),
                                                          title: song.track.title, subtitle: sub)
                               },
                               isVisible: visible(kind), glow: WrappedGlow(x: 0.2, y: 0.15), circle: false)
        case .totalAlbums:
            WrappedCountPage(title: String(localized: "You've listened to"), count: stats.totalAlbums,
                             subtitle: String(localized: "unique albums!"), isVisible: visible(kind),
                             glow: WrappedGlow(x: 0.15, y: 0.75))
        case .topAlbum:
            let album = stats.topAlbum
            WrappedHeroPage(title: String(localized: "Your top album is"),
                            image: album.flatMap { URL(string: $0.thumbnail) }, circle: false,
                            name: album?.title ?? String(localized: "No data available"),
                            detail: album?.artists,
                            minutesLine: String(localized: "You've listened to this album for \(album?.minutes ?? 0) minutes!"),
                            isVisible: visible(kind), glow: WrappedGlow(x: 0.5, y: 0.36))
        case .top5Albums:
            WrappedTopFivePage(title: String(localized: "Your top 5 albums"),
                               items: stats.topAlbums.prefix(5).map { album in
                                   WrappedRankItem(id: album.id, image: URL(string: album.thumbnail), title: album.title,
                                                   subtitle: String(localized: "\(album.minutes) minutes"))
                               },
                               isVisible: visible(kind), glow: WrappedGlow(x: 0.85, y: 0.85), circle: false)
        case .totalArtists:
            WrappedCountPage(title: String(localized: "You've listened to"), count: stats.uniqueArtists,
                             subtitle: String(localized: "unique artists!"), isVisible: visible(kind),
                             glow: WrappedGlow(x: 0.85, y: 0.7))
        case .topArtist:
            let artist = stats.topArtists.first
            WrappedHeroPage(title: String(localized: "Your top artist of the year is"),
                            image: artist?.picture.flatMap { URL(string: $0) }, circle: true,
                            name: artist?.name ?? String(localized: "No data available"), detail: nil,
                            minutesLine: String(localized: "You've listened to them for \(artist?.minutes ?? 0) minutes!"),
                            isVisible: visible(kind), glow: WrappedGlow(x: 0.5, y: 0.4))
        case .top5Artists:
            WrappedTopFivePage(title: String(localized: "Your top artists of the year"),
                               items: stats.topArtists.map { artist in
                                   WrappedRankItem(id: artist.id, image: artist.picture.flatMap { URL(string: $0) },
                                                   title: artist.name,
                                                   subtitle: String(localized: "\(artist.minutes) minutes"))
                               },
                               isVisible: visible(kind), glow: WrappedGlow(x: 0.8, y: 0.2), circle: true)
        case .playlist:
            WrappedPlaylistPage(store: store, isVisible: visible(kind))
        case .conclusion:
            WrappedConclusionPage(onClose: onClose)
        }
    }
}

/// Wrapped's place on Home: the card in season, and Wrapped itself over everything when opened.
struct WrappedHomeSlot: View {
    @ObservedObject var player: Player
    @ObservedObject private var store = WrappedStore.shared
    @State private var open = false

    var body: some View {
        VStack(spacing: 0) {
            if store.showsCard {
                WrappedHomeCard(ready: store.isDataReady) { open = true }
                    .transition(.opacity)
                    .task { await store.prepare() }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: store.showsCard)
        .fullScreenCover(isPresented: $open) {
            WrappedView(player: player) {
                store.markSeen()
                open = false
            }
        }
    }
}
