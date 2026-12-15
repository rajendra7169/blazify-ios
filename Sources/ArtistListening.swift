import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// You and one artist, as this phone's own play history sees it: how often and
/// for how long they have been played, their place among the artists played
/// this year, and the song of theirs played most. Read from `PlayHistory`,
/// never stored, and nothing leaves the phone. The same card as Android's.
struct YouAndArtist: Equatable {
    /// Every play of a song by them.
    let plays: Int
    /// Time listened, in seconds. The history keeps when a song was played and
    /// not how far, so each play counts as the song's length.
    let seconds: Double
    /// Their place among every artist played since 1 January, by time listened
    /// (1 = most); nil when they were not played this year.
    let yearRank: Int?
    /// Their song played most here.
    let topSong: Track?
}

enum ArtistListening {
    /// The names in a song's artist line: "A, B & C" is three artists.
    static func names(in artist: String) -> [String] {
        artist.lowercased()
            .components(separatedBy: CharacterSet(charactersIn: ",&•"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Whether a song is by this artist: their channel on the song, or their
    /// name among its artists.
    static func isBy(_ track: Track, ids: Set<String>, name: String) -> Bool {
        if let id = track.artistId, ids.contains(id) { return true }
        let wanted = name.lowercased().trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return false }
        return names(in: track.artist).contains(wanted)
    }

    /// What a play counts for in time: the song's length, never more than
    /// twenty minutes (a long mix played for a moment would otherwise count
    /// as an evening of listening).
    private static func seconds(of track: Track) -> Double {
        track.duration > 0 ? min(track.duration, 1200) : 0
    }

    /// The card's numbers, or nil when the artist has never been played here,
    /// so the card shows only for artists somebody actually listens to.
    static func you(ids: Set<String>, name: String, now: Date = Date()) -> YouAndArtist? {
        let lookup = Dictionary(PlayHistory.tracks.map { ($0.videoId, $0) }, uniquingKeysWith: { a, _ in a })
        let wanted = name.lowercased().trimmingCharacters(in: .whitespaces)
        let yearStart = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: now)) ?? now

        var plays = 0
        var seconds = 0.0
        var songPlays: [String: (plays: Int, seconds: Double)] = [:]
        var yearTime: [String: Double] = [:]
        var mineThisYear = 0.0

        for event in PlayHistory.events {
            guard let track = lookup[event.videoId] else { continue }
            let time = self.seconds(of: track)
            let mine = isBy(track, ids: ids, name: name)
            if mine {
                plays += 1
                seconds += time
                let before = songPlays[track.videoId] ?? (0, 0)
                songPlays[track.videoId] = (before.plays + 1, before.seconds + time)
            }
            guard event.at >= yearStart else { continue }
            if mine { mineThisYear += time }
            for other in names(in: track.artist) where other != wanted {
                yearTime[other, default: 0] += time
            }
        }
        guard plays > 0 else { return nil }

        let rank = mineThisYear > 0 ? 1 + yearTime.values.filter { $0 > mineThisYear }.count : nil
        let top = songPlays.max { a, b in
            a.value.plays != b.value.plays ? a.value.plays < b.value.plays : a.value.seconds < b.value.seconds
        }
        return YouAndArtist(plays: plays, seconds: seconds, yearRank: rank,
                            topSong: top.flatMap { lookup[$0.key] })
    }

    /// Their songs played here, the most played first: what Play your
    /// favourites plays.
    static func favourites(ids: Set<String>, name: String, limit: Int = 100) -> [Track] {
        let lookup = Dictionary(PlayHistory.tracks.map { ($0.videoId, $0) }, uniquingKeysWith: { a, _ in a })
        var counts: [String: (plays: Int, seconds: Double)] = [:]
        for event in PlayHistory.events {
            guard let track = lookup[event.videoId], isBy(track, ids: ids, name: name) else { continue }
            let before = counts[track.videoId] ?? (0, 0)
            counts[track.videoId] = (before.plays + 1, before.seconds + seconds(of: track))
        }
        let filtered = counts.sorted { a, b in
            a.value.plays != b.value.plays ? a.value.plays > b.value.plays : a.value.seconds > b.value.seconds
        }
        return Array(filtered.prefix(limit).compactMap { lookup[$0.key] }.filter(ContentPrefs.allowsExceptVideo))
    }

    /// The listener's own songs by them: played most first, then liked, then
    /// downloaded. What the search inside the artist finds on the phone itself.
    static func ownSongs(ids: Set<String>, name: String, player: Player) -> [Track] {
        var seen = Set<String>()
        let mine = favourites(ids: ids, name: name, limit: 500)
            + player.favoriteTracks.filter { isBy($0, ids: ids, name: name) }
            + Downloads.shared.tracks.filter { isBy($0, ids: ids, name: name) }
        return mine.filter { !$0.videoId.isEmpty && seen.insert($0.videoId).inserted }
    }

    /// "7h 12m", "45m": at least a minute, as Android writes it, in the phone's language.
    static func listened(_ seconds: Double) -> String {
        let minutes = max(1, Int(seconds / 60))
        var parts = DateComponents()
        parts.hour = minutes / 60
        parts.minute = minutes % 60
        let format = DateComponentsFormatter()
        format.unitsStyle = .abbreviated
        format.allowedUnits = minutes < 60 ? [.minute] : (minutes % 60 == 0 ? [.hour] : [.hour, .minute])
        return format.string(from: parts) ?? (minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m")
    }
}
