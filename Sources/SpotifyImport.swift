import Foundation

/// How far a result's length may differ from Spotify's before it is somebody
/// else's song. At file scope because the matching runs off the main actor.

/// Searches in flight at once: enough to be quick, few enough to stay polite.
private let atOnce = 4

/// Rebuilds a playlist from Spotify, Apple Music, YouTube Music, JioSaavn, Deezer or Gaana here.
///
/// The other apps' tracks are names, not addresses: nothing in one library points at
/// anything in the other. So each one is searched for by title and artist and
/// accepted only when the length agrees too — the wrong song under the right
/// name is worse than an honest gap, and a gap is reported rather than hidden.
@MainActor
enum SpotifyImport {
    struct Outcome {
        let name: String
        /// The new playlist on the account, or nil when it could not be created.
        let playlistId: String?
        /// The songs that were found, in the order Spotify lists them.
        let songs: [Track]
        let total: Int
        /// Titles nothing was found for, in the order they appear on Spotify.
        let missing: [String]
        let mayHaveMore: Bool

        var matched: Int { songs.count }
    }

    /// How far along an import is, and the song this update is about, so the screen can list
    /// them as they come in.
    struct Progress {
        let done: Int
        let total: Int
        var song: Song? = nil
    }

    /// One song of the list: being looked for, found (with its cover here) or not found.
    struct Song: Identifiable, Equatable {
        let index: Int
        let title: String
        let artists: String
        let state: SongState
        var thumbnail: URL? = nil

        var id: Int { index }
    }

    enum SongState { case searching, found, missing }

    enum Failure: LocalizedError {
        case notSignedIn
        case playlistNotCreated

        var errorDescription: String? {
            switch self {
            case .notSignedIn: String(localized: "Sign in to import a playlist.")
            case .playlistNotCreated: String(localized: "Could not create the playlist.")
            }
        }
    }

    /// Reads the link, finds each song here, and keeps them as a new playlist on
    /// the account. `onProgress` is called as each search starts and as it finishes.
    static func run(
        source: ImportSource,
        link: String,
        onProgress: (Progress) -> Void = { _ in }
    ) async throws -> Outcome {
        guard Auth.shared.isLoggedIn else { throw Failure.notSignedIn }

        let playlist = try await PlaylistSources.read(source, link: link)
        // A YouTube Music list needs no search: its songs are added as they are.
        var found: [Track?] = playlist.ready.map { Optional($0) }
        for (index, item) in playlist.ready.enumerated() {
            let song = Song(index: index, title: item.title, artists: item.artist, state: .found,
                            thumbnail: item.thumbnailURL)
            onProgress(Progress(done: index + 1, total: playlist.ready.count, song: song))
        }
        if playlist.ready.isEmpty {
            found = try await search(playlist.tracks, onProgress: onProgress)
        }

        // A cancelled import is not a finished one: it stops here, before anything is made on
        // the account. A YouTube Music list read while cancelling comes back cut short, and
        // saving it would leave a half playlist behind.
        try Task.checkCancellation()
        guard let playlistId = await YouTube.createPlaylist(title: playlist.name) else {
            throw Failure.playlistNotCreated
        }
        let songs = found.compactMap { $0 }
        _ = await YouTube.addToPlaylist(playlistId: playlistId, videoIds: songs.map(\.videoId))

        let missing = zip(playlist.tracks, found).compactMap { track, match in
            match == nil ? track.title : nil
        }
        return Outcome(
            name: playlist.name,
            playlistId: playlistId,
            songs: songs,
            total: found.count,
            missing: missing,
            mayHaveMore: playlist.mayHaveMore)
    }

    /// One slot per Spotify track, holding what was found for it or nil.
    ///
    /// Only `atOnce` searches run at a time: a hundred at once is a hundred
    /// requests in one breath, which is how a client starts being refused.
    private static func search(
        _ tracks: [SpotifyPlaylist.Track],
        onProgress: (Progress) -> Void
    ) async throws -> [Track?] {
        var found = [Track?](repeating: nil, count: tracks.count)
        // Counted here only, on the main actor, as each search hands back its answer: the
        // four running at once never touch it themselves.
        var done = 0
        let total = tracks.count
        onProgress(Progress(done: 0, total: total))
        func started(_ index: Int) {
            let track = tracks[index]
            onProgress(Progress(done: done, total: total, song: Song(
                index: index, title: track.title, artists: track.artists, state: .searching)))
        }

        await withTaskGroup(of: (Int, Track?).self) { group in
            var next = 0
            while next < min(atOnce, tracks.count) {
                let index = next, track = tracks[next]
                started(index)
                group.addTask {
                    let song = await Self.match(track)
                    return (index, song)
                }
                next += 1
            }
            while let (index, match) = await group.next() {
                found[index] = match
                done += 1
                let track = tracks[index]
                onProgress(Progress(done: done, total: total, song: Song(
                    index: index, title: track.title, artists: track.artists,
                    state: match == nil ? .missing : .found, thumbnail: match?.thumbnailURL)))
                // One in, one out: the next search starts only as a slot frees up.
                if next < tracks.count {
                    let index = next, track = tracks[next]
                    started(index)
                    group.addTask {
                        let song = await Self.match(track)
                        return (index, song)
                    }
                    next += 1
                }
            }
        }
        try Task.checkCancellation()
        return found
    }

    nonisolated private static func match(_ track: SpotifyPlaylist.Track) async -> Track? {
        // The plain title with the first artist first, then everything as given: a version tail
        // like "- 2022 Remaster" sends a search somewhere else.
        for query in SongMatch.queries(title: track.title, artists: track.artists) {
            let results = await YouTube.search(query, scope: .songs)
            if let found = pick(from: results, for: track) { return found }
        }
        return nil
    }

    /// The same song among the results, or nothing: see `SongMatch`.
    nonisolated static func pick(from results: [Track], for track: SpotifyPlaylist.Track) -> Track? {
        SongMatch.pick(results, title: track.title, artists: track.artists, seconds: Double(track.durationSeconds))
    }
}
