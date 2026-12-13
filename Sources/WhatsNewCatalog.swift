import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// What's new: the cards each release brings, each marked new, improved or fixed, and the rule
/// that shows them once after an update and never on a fresh install. The same cards and the
/// same rule as the Android app.
///
/// Plain Foundation only, so the rule can be compiled and tested on a machine with no Xcode
/// (scripts/whatsnew-test).

/// Which small animation a feature card plays above its words.
enum WhatsNewDemo: String {
    case sleepTimer, download, recognition, searchOffline, spatialSound, queueSwipe, lyrics,
         equalizer, trending, keepsPlaying, accounts, playerDesigns, together, localMusic,
         lookAndFeel, videoArt, cast
    /// Make video on the lyrics, the editor with its words lighting up, and Poster picked.
    case lyricVideo
    /// The Home Wrapped card, then the most played song with its disc and the minutes counting.
    case wrapped
    /// The year video picker, the wait screen, then the finished video with Share.
    case yearVideo
    /// Report a problem: one tap on what's wrong, what is sent, then Copy.
    case report
    /// Import playlist: a link goes in, its app is found, then the flame fills as the songs arrive.
    case playlistImport
    /// A finger taps the feature's own icon. Stands in until a feature has a demo of its own.
    case tapIcon
}

/// What kind of news a card is: something new, something better, or something that works again.
enum WhatsNewKind {
    case new, improved, fixed
}

/// One feature as the What's new page shows it.
///
/// `heading` is the English text, which is also its key in Localizable.strings; the words to
/// colour sit between asterisks, so a translation can move them.
struct WhatsNewEntry: Identifiable {
    let id: String
    let heading: String
    let description: String
    let demo: WhatsNewDemo
    /// An SF Symbol, the feature's own icon in the app.
    let icon: String
    var kind: WhatsNewKind = .new
    /// False for a feature this build does not have.
    var available: () -> Bool = { true }
}

struct WhatsNewRelease {
    let version: String
    let entries: [WhatsNewEntry]

    func with(entries: [WhatsNewEntry]) -> WhatsNewRelease {
        WhatsNewRelease(version: version, entries: entries)
    }
}

/// Everything the What's new page can show. Next release: add one release at the top of
/// `releases` and its strings, nothing else.
///
/// The iPhone app numbers its versions on its own, so each Android release's cards sit under
/// the iPhone version that brings them: Android 9.19.0 is 0.5.0 here and 9.20.0 is 0.6.0.
enum WhatsNewCatalog {
    /// At most this many new-feature cards, however many versions were skipped.
    static let maxNew = 9

    /// How many of `coreFeatures` the page shows before "See all features".
    static let highlightCount = 5

    /// Newest first.
    static let releases: [WhatsNewRelease] = [
        WhatsNewRelease(version: "0.8.0", entries: [
            WhatsNewEntry(id: "any_lyrics_video",
                          heading: "A video from *any lyrics*",
                          description: "Lyrics without timing, like most Nepali and Hindi songs, can become a video too. Move the part until the words match the singing.",
                          demo: .lyricVideo, icon: "film", kind: .improved),
            WhatsNewEntry(id: "wrapped_button",
                          heading: "*Wrapped* is one tap away",
                          description: "The Wrapped button on the greeting card opens your year, and closing the Wrapped card now asks first.",
                          demo: .wrapped, icon: "party.popper", kind: .improved),
            WhatsNewEntry(id: "long_words",
                          heading: "Library fits *long words*",
                          description: "In Hindi and other long languages, on narrow phones and with large text, the Import button shortens to fit beside the title.",
                          demo: .tapIcon, icon: "books.vertical", kind: .fixed),
        ]),
        WhatsNewRelease(version: "0.7.0", entries: [
            WhatsNewEntry(id: "lyric_video",
                          heading: "Lyrics as a *video*",
                          description: "Tap Make video on the lyrics, choose the part, then style the words or set them on your photos. Tap the words to move or resize them.",
                          demo: .lyricVideo, icon: "film"),
            WhatsNewEntry(id: "playlist_import",
                          heading: "Bring playlists from *any app*",
                          description: "Paste a link from Spotify, Apple Music, YouTube Music, JioSaavn, Deezer or Gaana. Blazify knows the app and finds every song.",
                          demo: .playlistImport, icon: "text.badge.plus"),
            WhatsNewEntry(id: "wrapped",
                          heading: "Your year, *Wrapped*",
                          description: "Your top songs play as one flowing mix and every page moves with the beat. Open it from the card on Home.",
                          demo: .wrapped, icon: "party.popper"),
            WhatsNewEntry(id: "year_video",
                          heading: "Your year as a *video*",
                          description: "30 seconds of your top five with their real sound and lyrics. Share it from the greeting card.",
                          demo: .yearVideo, icon: "play.rectangle.on.rectangle"),
            WhatsNewEntry(id: "together_page",
                          heading: "A new *Blaze Together*",
                          description: "Host or join in one switch, paste a code or link, and see who is listening at a glance.",
                          demo: .together, icon: "person.3", kind: .improved),
            WhatsNewEntry(id: "fewer_stops",
                          heading: "*Fewer stops*, more music",
                          description: "Downloads keep their covers offline, damaged copies are fetched again, and quick taps no longer stop a song.",
                          demo: .keepsPlaying, icon: "music.note.list", kind: .fixed),
            WhatsNewEntry(id: "report_problem",
                          heading: "Reports that *explain themselves*",
                          description: "One tap says what went wrong, and the report carries what is needed to fix it, nothing private.",
                          demo: .report, icon: "ladybug", kind: .improved),
        ]),
        WhatsNewRelease(version: "0.6.0", entries: [
            WhatsNewEntry(id: "spatial_sound",
                          heading: "*3D sound* moves the song around you",
                          description: "Surround places it on speakers round you, 8D circles your head. Find it in Settings › Playback.",
                          demo: .spatialSound, icon: "headphones"),
            WhatsNewEntry(id: "offline_search",
                          heading: "*Search* works with no connection",
                          description: "It finds your downloaded, cached and local songs by title, artist or album.",
                          demo: .searchOffline, icon: "magnifyingglass"),
            WhatsNewEntry(id: "radio_player",
                          heading: "A *vintage radio* plays your songs",
                          description: "A new player design: the cover in its window, a dial needle that follows the song, one knob to play and pause and one for the volume.",
                          demo: .playerDesigns, icon: "radio"),
            WhatsNewEntry(id: "trending_country",
                          heading: "*Trending* follows your country",
                          description: "Charts and a new shelf on Home show what is popular where you live.",
                          demo: .trending, icon: "chart.line.uptrend.xyaxis", kind: .improved),
            WhatsNewEntry(id: "keeps_playing",
                          heading: "Up next *matches your mood*",
                          description: "A song from Home is followed by more in its language and style, and music keeps playing when a list ends.",
                          demo: .keepsPlaying, icon: "music.note.list", kind: .fixed),
            WhatsNewEntry(id: "video_art_finder",
                          heading: "*Video Art* finds the real music video",
                          description: "No more covers, live or lyric uploads when the song's own video exists.",
                          demo: .videoArt, icon: "play.rectangle", kind: .fixed),
        ]),
        WhatsNewRelease(version: "0.5.0", entries: [
            WhatsNewEntry(id: "accounts",
                          heading: "*Switch accounts* with one tap",
                          description: "The Google accounts you sign in to are kept, so you can move between them.",
                          demo: .accounts, icon: "person"),
            WhatsNewEntry(id: "queue_swipe",
                          heading: "*Swipe right* to play a song next",
                          description: "The queue has no lock: drag to reorder, swipe left to remove.",
                          demo: .queueSwipe, icon: "hand.draw", kind: .improved),
            WhatsNewEntry(id: "recognition_wave",
                          heading: "*Song recognition* listens with a sound wave",
                          description: "It shows when it is listening and searching, with tips when a song is not found.",
                          demo: .recognition, icon: "waveform", kind: .improved),
        ]),
    ]

    /// Blazify's main features, the highlights first.
    static let coreFeatures: [WhatsNewEntry] = [
        WhatsNewEntry(id: "downloads",
                      heading: "*Download* songs to play offline",
                      description: "Tap the arrow on a song, album or playlist, and it plays with no connection.",
                      demo: .download, icon: "arrow.down.circle"),
        WhatsNewEntry(id: "lyrics",
                      heading: "*Synced lyrics* light up word by word",
                      description: "With translation and romanization, from the sources you choose.",
                      demo: .lyrics, icon: "quote.bubble"),
        WhatsNewEntry(id: "player_designs",
                      heading: "*Seven player designs* to choose from",
                      description: "Classic, Ring, Full Art, Record, Cassette, Radio and Video Art, coloured by the song.",
                      demo: .playerDesigns, icon: "paintpalette"),
        WhatsNewEntry(id: "equalizer",
                      heading: "A *10-band equalizer* with presets",
                      description: "Drag each band, pick a preset, and set the bass and stereo width.",
                      demo: .equalizer, icon: "slider.vertical.3"),
        WhatsNewEntry(id: "sleep_timer",
                      heading: "*Sleep timer* stops the music for you",
                      description: "Tap the moon in the player and pick the minutes, or stop at the end of the song.",
                      demo: .sleepTimer, icon: "moon"),
        WhatsNewEntry(id: "together",
                      heading: "*Blaze Together* plays in sync with friends",
                      description: "Share a room code and everyone hears the same song at the same moment.",
                      demo: .together, icon: "person.2"),
        WhatsNewEntry(id: "recognition",
                      heading: "*Recognise* the song playing around you",
                      description: "Tap the microphone in the search bar and Blazify names the song.",
                      demo: .recognition, icon: "waveform"),
        WhatsNewEntry(id: "local_music",
                      heading: "*Your own music* plays beside streaming",
                      description: "Music files on your phone share the same library, queue and player.",
                      demo: .localMusic, icon: "folder"),
        WhatsNewEntry(id: "look_and_feel",
                      heading: "*Look & Feel* restyles the app",
                      description: "Theme, player, mini-player, lyrics and Home, with a live preview as you go.",
                      demo: .lookAndFeel, icon: "circle.lefthalf.filled"),
        WhatsNewEntry(id: "video_art",
                      heading: "*Video Art* plays the music video",
                      description: "The song's own video plays behind the player, muted and in step.",
                      demo: .videoArt, icon: "play.rectangle"),
        WhatsNewEntry(id: "cast",
                      heading: "*Cast* to your TV",
                      description: "Send the music to a Chromecast or Google TV from the player.",
                      demo: .cast, icon: "tv"),
    ]

    /// The core features this build has.
    static func availableCore(_ features: [WhatsNewEntry] = coreFeatures) -> [WhatsNewEntry] {
        features.filter { $0.available() }
    }

    /// Every release's cards, newest first and with no limit. Debug builds show these from
    /// Settings, so the next release's cards can be checked before its version number exists.
    static func previewEntries(_ releases: [WhatsNewRelease] = releases) -> [WhatsNewEntry] {
        distinct(releases.flatMap(\.entries).filter { $0.available() })
    }

    /// The cards for `releases`, newest first, each feature once, at most `maxNew`.
    static func newEntries(_ releases: [WhatsNewRelease]) -> [WhatsNewEntry] {
        Array(distinct(releases.flatMap(\.entries).filter { $0.available() }).prefix(maxNew))
    }

    /// What Settings › What's new shows: the newest release that is not newer than the running
    /// app and has something for this build, whatever was seen before.
    static func latestUpTo(_ version: String, releases: [WhatsNewRelease] = releases) -> [WhatsNewRelease] {
        guard let release = releases.first(where: { release in
            compareVersions(release.version, version) <= 0 && release.entries.contains { $0.available() }
        }) else { return [] }
        return [release]
    }

    /// Whether `a` comes before (-1), with (0) or after (1) `b`, number by number. A test build
    /// ("0.6.0-beta.1") comes before the version it leads to.
    static func compareVersions(_ a: String, _ b: String) -> Int {
        let aParts = a.split(separator: "-", maxSplits: 1)
        let bParts = b.split(separator: "-", maxSplits: 1)
        let x = (aParts.first ?? "").split(separator: ".").map { Int($0) ?? 0 }
        let y = (bParts.first ?? "").split(separator: ".").map { Int($0) ?? 0 }
        for i in 0 ..< max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        let aTest = aParts.count > 1, bTest = bParts.count > 1
        if aTest == bTest { return 0 }
        return aTest ? -1 : 1
    }

    private static func distinct(_ entries: [WhatsNewEntry]) -> [WhatsNewEntry] {
        var seen = Set<String>()
        return entries.filter { seen.insert($0.id).inserted }
    }
}

/// Decides whether the What's new page opens after an update, and for which versions.
enum WhatsNewGate {
    /// `show` is empty when the page stays closed. `store` is the version to remember as seen,
    /// or nil to leave what is stored as it is.
    struct Decision {
        let show: [WhatsNewRelease]
        let store: String?
    }

    /// The version the What's new page was last shown for, or skipped for on purpose.
    static let seenKey = "whatsNewSeenVersion"

    /// - Parameters:
    ///   - stored: the version the page was last shown or skipped for, nil when never.
    ///   - freshInstall: the app has never been opened before this launch.
    static func decide(stored: String?, current: String, freshInstall: Bool,
                       onboardingDone: Bool, releases: [WhatsNewRelease]) -> Decision {
        // Someone new to the app gets the introduction, not a list of changes.
        if !onboardingDone || (stored == nil && freshInstall) { return Decision(show: [], store: current) }

        // Same version, or an older one installed over a newer one: nothing new to tell.
        if let stored, WhatsNewCatalog.compareVersions(stored, current) >= 0 {
            return Decision(show: [], store: nil)
        }

        let due = releases
            .filter { release in
                let notNewerThanApp = WhatsNewCatalog.compareVersions(release.version, current) <= 0
                // Updated from a build that did not have this page: only this version's news.
                let unseen: Bool
                if let stored {
                    unseen = WhatsNewCatalog.compareVersions(release.version, stored) > 0
                } else {
                    unseen = WhatsNewCatalog.compareVersions(release.version, current) == 0
                }
                return notNewerThanApp && unseen
            }
            .map { $0.with(entries: $0.entries.filter { $0.available() }) }
            .filter { !$0.entries.isEmpty }

        // Either way this version now counts as seen, so a bug-fix release with nothing to show
        // still moves the stored version forward.
        return Decision(show: due, store: current)
    }

    /// Reads what `decide` needs, stores the version at once (so a crash or a killed app cannot
    /// bring the page back forever) and returns what to show. Call it before anything else on
    /// launch writes to the defaults it reads.
    static func check(defaults: UserDefaults = .standard) -> [WhatsNewRelease] {
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let decision = decide(stored: defaults.string(forKey: seenKey),
                              current: current,
                              freshInstall: isFreshInstall(defaults),
                              // The iPhone app has no introduction to finish first.
                              onboardingDone: true,
                              releases: WhatsNewCatalog.releases)
        if let version = decision.store { defaults.set(version, forKey: seenKey) }
        return decision.show
    }

    /// iOS keeps no install date, so a launch is the first when nothing an earlier launch always
    /// leaves behind is there: the star prompt's version clock, or any listening history.
    static func isFreshInstall(_ defaults: UserDefaults) -> Bool {
        defaults.object(forKey: "starPromptVersion") == nil && defaults.object(forKey: "playEvents") == nil
    }
}
