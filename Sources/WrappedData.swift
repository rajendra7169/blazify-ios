import Foundation
import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Which year Wrapped looks back on, and when it is offered. The same rules as the Android app:
/// December looks back on the year that is ending, every other month on the last full year,
/// and the Home card is offered in December and January, the way a yearly recap is.
enum WrappedYear {
    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    static func year(_ today: Date = Date()) -> Int {
        let parts = calendar.dateComponents(in: .current, from: today)
        let year = parts.year ?? 2026
        return parts.month == 12 ? year : year - 1
    }

    static func isSeason(_ today: Date = Date()) -> Bool {
        let month = calendar.dateComponents(in: .current, from: today).month ?? 0
        return month == 12 || month == 1
    }

    static func playlistName(_ year: Int) -> String { "Blazify \(year)" }

    /// The first instant of the year and the first instant of the next, on the phone's clock.
    static func span(_ year: Int) -> (start: Date, end: Date) {
        var cal = calendar
        cal.timeZone = .current
        let start = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? .distantPast
        let end = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? .distantFuture
        return (start, end)
    }
}

/// The line before the minutes are counted and the one after them, picked for how much was played.
/// Both are looked up in the app's strings, so they follow the app language; the reveal takes the
/// minutes as its %lld and shows the part between ** in bold amber.
struct WrappedMessage: Equatable {
    let range: ClosedRange<Int>
    let teaseKey: String
    let revealKey: String

    var tease: String { Bundle.main.localizedString(forKey: teaseKey, value: nil, table: nil) }

    func reveal(minutes: Int) -> String {
        String(format: Bundle.main.localizedString(forKey: revealKey, value: nil, table: nil), minutes)
    }

    static let all: [WrappedMessage] = [
        WrappedMessage(range: 0...999, teaseKey: "I really hope you are not disappointed...", revealKey: "That's **%lld minutes**. Just warming up?"),
        WrappedMessage(range: 0...999, teaseKey: "Testing the waters, are we?", revealKey: "**%lld minutes** is a quick dip in the musical ocean."),
        WrappedMessage(range: 0...999, teaseKey: "Busy schedule this year?", revealKey: "**%lld minutes** is short, sweet, and to the point."),
        WrappedMessage(range: 0...999, teaseKey: "Silence is golden, they say...", revealKey: "But you preferred **%lld minutes** of noise."),

        WrappedMessage(range: 1000...4999, teaseKey: "It seems like you found Blazify recently...", revealKey: "And you dedicated **%lld minutes** to the tunes."),
        WrappedMessage(range: 1000...4999, teaseKey: "You have a life outside of music.", revealKey: "**%lld minutes** is a healthy balance. We respect that."),
        WrappedMessage(range: 1000...4999, teaseKey: "Not too quiet, not too loud.", revealKey: "Just the right amount of vibes for **%lld minutes**."),
        WrappedMessage(range: 1000...4999, teaseKey: "A casual stop on your journey.", revealKey: "Thanks for dropping by for **%lld minutes**."),

        WrappedMessage(range: 5000...14999, teaseKey: "Music is definitely your thing.", revealKey: "**%lld minutes** is a solid soundtrack for your year."),
        WrappedMessage(range: 5000...14999, teaseKey: "We saw you here quite a bit.", revealKey: "Always setting the mood for **%lld minutes**."),
        WrappedMessage(range: 5000...14999, teaseKey: "Your commute must be fun.", revealKey: "**%lld minutes** of melodies."),
        WrappedMessage(range: 5000...14999, teaseKey: "Consistent. Reliable. Rhythmic.", revealKey: "You know what you like, for **%lld minutes**."),

        WrappedMessage(range: 15000...39999, teaseKey: "Do you ever take your headphones off?", revealKey: "**%lld minutes** suggests music is your oxygen."),
        WrappedMessage(range: 15000...39999, teaseKey: "Your battery is begging for mercy.", revealKey: "But your ears absolutely love those **%lld minutes**."),
        WrappedMessage(range: 15000...39999, teaseKey: "Main Character Energy detected.", revealKey: "Your life was a movie for **%lld minutes**."),
        WrappedMessage(range: 15000...39999, teaseKey: "Walking, working, sleeping...", revealKey: "There was always a song playing during those **%lld minutes**."),

        WrappedMessage(range: 40000...Int.max, teaseKey: "Are you... okay?", revealKey: "You literally lived here for **%lld minutes**."),
        WrappedMessage(range: 40000...Int.max, teaseKey: "We are worried about your eardrums.", revealKey: "Top 1%% behavior. **%lld minutes** is legendary."),
        WrappedMessage(range: 40000...Int.max, teaseKey: "Silence scares you, doesn't it?", revealKey: "A wall of sound, all year long, for **%lld minutes**."),
        WrappedMessage(range: 40000...Int.max, teaseKey: "Certified Stress Tester.", revealKey: "You made those extractors work overtime for **%lld minutes**."),
    ]

    static let fallback = WrappedMessage(range: 0...Int.max, teaseKey: "Looks like we lost count!",
                                         revealKey: "But you definitely listened to **%lld minutes** of music.")

    static func pick(minutes: Int) -> WrappedMessage {
        all.filter { $0.range.contains(minutes) }.randomElement() ?? fallback
    }
}

/// One of the year's songs, with how often and how long it played.
struct WrappedSong: Identifiable, Hashable {
    let track: Track
    let plays: Int
    let seconds: Double
    var id: String { track.videoId }
    var minutes: Int { Int(seconds / 60) }
}

struct WrappedArtist: Identifiable, Hashable {
    let name: String
    /// The channel (UC…) when one of the songs carried it.
    let browseId: String?
    var picture: String?
    let seconds: Double
    var id: String { name }
    var minutes: Int { Int(seconds / 60) }
}

struct WrappedAlbum: Identifiable, Hashable {
    let title: String
    let artists: String
    let thumbnail: String
    let seconds: Double
    var id: String { title + "|" + artists }
    var minutes: Int { Int(seconds / 60) }
}

/// The pages of Wrapped, in order.
enum WrappedPageKind: Int, CaseIterable, Identifiable, Hashable {
    case welcome, minutesTease, minutesReveal
    case totalSongs, topSong, top5Songs
    case totalAlbums, topAlbum, top5Albums
    case totalArtists, topArtist, top5Artists
    case playlist, conclusion

    var id: Int { rawValue }
}

/// Everything Wrapped shows about the year.
struct WrappedStats: Equatable {
    var totalMinutes = 0
    var topSongs: [WrappedSong] = []
    var topArtists: [WrappedArtist] = []
    var topAlbums: [WrappedAlbum] = []
    var uniqueSongs = 0
    var uniqueArtists = 0
    var totalAlbums = 0

    var topAlbum: WrappedAlbum? { topAlbums.first }
}

/// Counts the year from the play history on the phone and keeps what Wrapped and its Home card
/// show. The phone keeps when each song played, not for how long, so a play counts for the
/// song's length (three and a half minutes when its length is unknown).
@MainActor
final class WrappedStore: ObservableObject {
    static let shared = WrappedStore()

    enum PlaylistState: Equatable { case idle, creating, success, signInNeeded }

    @Published private(set) var stats = WrappedStats()
    @Published private(set) var isDataReady = false
    @Published private(set) var trackMap: [WrappedPageKind: String] = [:]
    @Published private(set) var playlistState: PlaylistState = .idle

    /// Settings › Content › Show Wrapped card.
    @Published var showCardPref: Bool {
        didSet { UserDefaults.standard.set(showCardPref, forKey: "showWrappedCard") }
    }
    /// The year whose Wrapped was last closed, so last year's doesn't hide this year's.
    @Published private(set) var seenYear: Int

    /// The count running now, so only one runs at a time: Home's refresh and Wrapped can both ask.
    private var counting: Task<Void, Never>?
    private var countingToken: UUID?
    /// The newest play the last count saw, and the one a recount is already waiting on.
    private var countedStamp: Date?
    private var pendingStamp: Date?
    private var settleJob: Task<Void, Never>?

    private init() {
        showCardPref = UserDefaults.standard.bool(forKey: "showWrappedCard")
        seenYear = UserDefaults.standard.integer(forKey: "wrappedSeenYear")
        // The play history is kept in the app's settings, so every play shows up as a change there.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { _ in
            Task { @MainActor in WrappedStore.shared.playsMayHaveChanged() }
        }
    }

    /// Songs played since the year was counted: count again a few seconds after the plays settle,
    /// so the Home card follows without reopening the app.
    private func playsMayHaveChanged() {
        guard isDataReady else { return }
        let newest = PlayHistory.events.last?.at
        guard newest != countedStamp, newest != pendingStamp else { return }
        pendingStamp = newest
        settleJob?.cancel()
        settleJob = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.pendingStamp = nil
            await self.prepare(again: true)
        }
    }

    /// Offered in December and January for the year Wrapped looks back on.
    var showsCard: Bool {
        WrappedYear.isSeason() && (seenYear != WrappedYear.year() || showCardPref)
    }

    func markSeen() {
        seenYear = WrappedYear.year()
        UserDefaults.standard.set(seenYear, forKey: "wrappedSeenYear")
    }

    /// The card's ✕: the card goes for this year and Settings › Content › Show Wrapped card reads
    /// off, so the switch and the card always agree and the switch brings it back.
    func hideCard() {
        markSeen()
        showCardPref = false
    }

    /// Settings › Content › Show Wrapped card reads what Home shows: on while the card is up (not
    /// hidden this year, or asked for), off once its ✕ was tapped. Turning it off hides the card
    /// for the year, as the ✕ does.
    var cardSwitch: Bool {
        get { showCardPref || seenYear != WrappedYear.year() }
        set {
            showCardPref = newValue
            if !newValue { markSeen() }
        }
    }

    // MARK: Counting the year

    /// Counts the year. Once counted it is kept, unless `again`: then it is counted afresh while
    /// the old numbers stay on show, so Home's card follows the songs played since the app opened.
    func prepare(again: Bool = false) async {
        // One count at a time; a second caller waits for the first and then decides.
        if let running = counting { await running.value }
        if isDataReady && !again { return }
        if let running = counting {
            await running.value
            if !again { return }
        }
        let token = UUID()
        countingToken = token
        let job = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.countYear()
            if self.countingToken == token {
                self.counting = nil
                self.countingToken = nil
            }
        }
        counting = job
        await job.value
    }

    private func countYear() async {
        countedStamp = PlayHistory.events.last?.at
        let year = WrappedYear.year()
        var counted = Self.count(year: year)
        counted.topArtists = await withPictures(counted.topArtists, songs: counted.topSongs)
        stats = counted
        trackMap = Self.trackMap(counted)
        isDataReady = true
    }

    private static let unknownLength: Double = 210

    /// The year's numbers. The year video reads them from here too, so the two always agree.
    static func count(year: Int) -> WrappedStats {
        let span = WrappedYear.span(year)
        let known = Dictionary(PlayHistory.tracks.map { ($0.videoId, $0) }, uniquingKeysWith: { a, _ in a })

        var plays: [String: Int] = [:]
        var seconds: [String: Double] = [:]
        var artistSeconds: [String: Double] = [:]
        var artistIds: [String: String] = [:]
        var total: Double = 0

        for event in PlayHistory.events where event.at >= span.start && event.at < span.end {
            let track = known[event.videoId]
            let length: Double = track.map { $0.duration > 0 ? $0.duration : unknownLength } ?? unknownLength
            plays[event.videoId, default: 0] += 1
            seconds[event.videoId, default: 0] += length
            total += length
            guard let track else { continue }
            for name in artistNames(track.artist) {
                artistSeconds[name, default: 0] += length
                if artistIds[name] == nil, let id = track.artistId, id.hasPrefix("UC") { artistIds[name] = id }
            }
        }

        var out = WrappedStats()
        out.totalMinutes = Int(total / 60)
        out.uniqueSongs = plays.count
        out.uniqueArtists = artistSeconds.count
        out.topSongs = seconds.sorted { $0.value > $1.value }
            .compactMap { pair -> WrappedSong? in
                guard let track = known[pair.key] else { return nil }
                return WrappedSong(track: track, plays: plays[pair.key] ?? 0, seconds: pair.value)
            }
            .prefix(30).map { $0 }
        out.topArtists = artistSeconds.sorted { $0.value > $1.value }.prefix(5).map {
            WrappedArtist(name: $0.key, browseId: artistIds[$0.key], picture: nil, seconds: $0.value)
        }
        // The history on the phone keeps no album for a song, so there are none to count.
        out.topAlbums = []
        out.totalAlbums = 0
        return out
    }

    static func artistNames(_ credit: String) -> [String] {
        credit.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Songs saved with their artist carry no picture of them, so Wrapped showed empty circles.
    /// Each missing one is looked up once and kept; failing that, the artist's most played song
    /// lends its cover.
    private func withPictures(_ artists: [WrappedArtist], songs: [WrappedSong]) async -> [WrappedArtist] {
        var saved = UserDefaults.standard.dictionary(forKey: "wrappedArtistPictures") as? [String: String] ?? [:]
        var out: [WrappedArtist] = []
        for var artist in artists {
            if let known = saved[artist.name], !known.isEmpty {
                artist.picture = known
            } else if let id = artist.browseId, let page = await YouTube.artist(browseId: id), !page.thumbnail.isEmpty {
                artist.picture = page.thumbnail
                saved[artist.name] = page.thumbnail
            } else {
                artist.picture = songs.first { Self.artistNames($0.track.artist).contains(artist.name) }?
                    .track.artURL(size: 544)?.absoluteString
            }
            out.append(artist)
        }
        UserDefaults.standard.set(saved, forKey: "wrappedArtistPictures")
        return out
    }

    /// Which song plays under each page.
    private static func trackMap(_ stats: WrappedStats) -> [WrappedPageKind: String] {
        let songs = stats.topSongs
        guard let top = songs.first else { return [:] }
        var map: [WrappedPageKind: String] = [:]

        // Intro: a random song from the top 6–30. With fewer than six songs in the year there is
        // no such pool, and the last song there is opens instead.
        let intro = songs.dropFirst(5).randomElement()?.id ?? songs.last?.id ?? top.id
        map[.welcome] = intro
        map[.minutesTease] = intro
        map[.minutesReveal] = intro

        // The songs: the top song.
        map[.totalSongs] = top.id
        map[.topSong] = top.id
        map[.top5Songs] = top.id

        // The albums: there are none on the phone, so the top song.
        map[.totalAlbums] = top.id
        map[.topAlbum] = top.id
        map[.top5Albums] = top.id

        // The artists: the top artist's own most played song, or their second when that one is
        // also the year's top song.
        var artistSong = top.id
        if let artist = stats.topArtists.first {
            let theirs = songs.filter { artistNames($0.track.artist).contains(artist.name) }
            if let first = theirs.first {
                if first.id == top.id {
                    artistSong = (theirs.count > 1 ? theirs[1] : first).id
                } else {
                    artistSong = first.id
                }
            }
        }
        map[.totalArtists] = artistSong
        map[.topArtist] = artistSong
        map[.top5Artists] = artistSong

        // The end: one of the top 3–5, and the last page closes on the year's own number one.
        // With fewer than five songs, from the ones there are past the top two, else the last one.
        let end = songs.dropFirst(2).prefix(3).randomElement()?.id ?? songs.last?.id ?? top.id
        map[.playlist] = end
        map[.conclusion] = top.id
        return map
    }

    // MARK: The year's playlist

    /// Saves every song of the year as a playlist in the signed-in account.
    func createPlaylist() {
        guard playlistState == .idle || playlistState == .signInNeeded else { return }
        guard Auth.shared.isLoggedIn else {
            playlistState = .signInNeeded
            return
        }
        playlistState = .creating
        let year = WrappedYear.year()
        let span = WrappedYear.span(year)
        var seen = Set<String>()
        var ids: [String] = []
        // Most played first, then everything else the year held.
        for song in stats.topSongs where seen.insert(song.id).inserted { ids.append(song.id) }
        for event in PlayHistory.events where event.at >= span.start && event.at < span.end {
            if !LocalMusic.isLocal(event.videoId), seen.insert(event.videoId).inserted { ids.append(event.videoId) }
        }
        Task {
            guard let id = await YouTube.createPlaylist(title: WrappedYear.playlistName(year)) else {
                playlistState = .idle
                return
            }
            _ = await YouTube.addToPlaylist(playlistId: id, videoIds: ids)
            playlistState = .success
        }
    }
}
