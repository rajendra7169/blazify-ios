import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The apps a playlist can be brought over from, each read from the page or open API behind
/// its share link: no key, no sign-in, nothing but the song names (the sound always comes
/// from YouTube Music). Tidal, Amazon Music and the like hand a page without the list to
/// anyone not signed in, so those cannot come in from a link. The same six as on Android.
enum ImportSource: String, CaseIterable, Identifiable {
    case spotify
    case appleMusic
    case youtubeMusic
    case jioSaavn
    case deezer
    case gaana

    var id: String { rawValue }

    /// The app's own name: never translated.
    var label: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        case .youtubeMusic: "YouTube Music"
        case .jioSaavn: "JioSaavn"
        case .deezer: "Deezer"
        case .gaana: "Gaana"
        }
    }

    /// The app's own round mark, a picture in Resources.
    var logo: String {
        switch self {
        case .spotify: "import_logo_spotify"
        case .appleMusic: "import_logo_applemusic"
        case .youtubeMusic: "import_logo_ytmusic"
        case .jioSaavn: "import_logo_jiosaavn"
        case .deezer: "import_logo_deezer"
        case .gaana: "import_logo_gaana"
        }
    }

    /// The app's own colour, used only for the glow and the songs leaving its mark.
    var colourHex: UInt {
        switch self {
        case .spotify: 0x1ED760
        case .appleMusic: 0xFA2D48
        case .youtubeMusic: 0xFF0033
        case .jioSaavn: 0x2BC5B4
        case .deezer: 0xA238FF
        case .gaana: 0xE72C30
        }
    }

    /// Whether `link` looks like one of this app's playlists or albums.
    func accepts(_ link: String) -> Bool {
        PlaylistSources.parse(self, link.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    /// The app a pasted link belongs to, whichever was picked.
    static func of(_ link: String) -> ImportSource? {
        allCases.first { $0.accepts(link) }
    }
}

enum PlaylistSources {
    /// A list read from another app: names to search for, or YouTube songs that need no search.
    struct Read {
        let name: String
        let tracks: [SpotifyPlaylist.Track]
        let mayHaveMore: Bool
        var ready: [Track] = []
    }

    enum Failure: LocalizedError {
        case notALink
        case noTrackList
        case noSongs

        var errorDescription: String? {
            String(localized: "Could not read that playlist. Check the link, and that the playlist is public.")
        }
    }

    private static let browser =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private static let spotifyShort = #"https?://(spotify\.link|spoti\.fi)/\S+"#
    private static let apple = #"music\.apple\.com/([a-z]{2})/(playlist|album)/[^/?#]+/((?:pl\.)?[A-Za-z0-9.\-]+)"#
    private static let youtube = #"(?:youtube\.com|youtu\.be)\S*[?&]list=([A-Za-z0-9_\-]+)"#
    private static let saavn = #"jiosaavn\.com/(featured|s/playlist|album)/[^?#]*?/([A-Za-z0-9_,\-]+)(?:[/?#]|$)"#
    private static let deezer = #"deezer\.com/(?:[a-z]{2}/)?(playlist|album)/(\d+)"#
    private static let deezerShort = #"https?://(link\.deezer\.com|deezer\.page\.link|dzr\.page\.link)/\S+"#
    private static let gaana = #"gaana\.com/(playlist|album)/([A-Za-z0-9_\-]+)"#

    /// The whole match and its groups, or nil when `pattern` is not in `text`.
    static func groups(_ pattern: String, in text: String,
                       options: NSRegularExpression.Options = []) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }

    /// The parts of `link` that matter to `source` (a kind and an id), or nil when it is not theirs.
    static func parse(_ source: ImportSource, _ link: String) -> (kind: String, id: String)? {
        switch source {
        case .spotify:
            if let parsed = SpotifyPlaylist.parseLink(link) { return parsed }
            return groups(spotifyShort, in: link).map { ("short", $0[0]) }
        case .appleMusic:
            return groups(apple, in: link).map { ($0[2], $0[0]) }
        case .youtubeMusic:
            return groups(youtube, in: link).map { ("playlist", $0[1]) }
        case .jioSaavn:
            return groups(saavn, in: link).map { ($0[1] == "album" ? "album" : "playlist", $0[2]) }
        case .deezer:
            if let found = groups(deezer, in: link) { return (found[1], found[2]) }
            return groups(deezerShort, in: link).map { ("short", $0[0]) }
        case .gaana:
            return groups(gaana, in: link).map { ($0[1], $0[2]) }
        }
    }

    static func read(_ source: ImportSource, link: String) async throws -> Read {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let (kind, id) = parse(source, link) else { throw Failure.notALink }
        let list: Read
        switch source {
        case .spotify:
            var full = link
            if kind == "short" { full = try await finalURL(id) }
            let playlist = try await SpotifyPlaylist.read(full)
            list = Read(name: playlist.name, tracks: playlist.tracks, mayHaveMore: playlist.mayHaveMore)
        case .appleMusic:
            let text = try await page("https://\(id)")
            list = try appleList(text, fallbackName: "Apple Music playlist")
        case .youtubeMusic:
            list = await youtubeList(id)
        case .jioSaavn:
            list = try await saavnList(kind: kind, token: id)
        case .deezer:
            if kind == "short" {
                let target = try await finalURL(id)
                guard let found = groups(deezer, in: target) else { throw Failure.notALink }
                list = try await deezerList(kind: found[1], id: found[2])
            } else {
                list = try await deezerList(kind: kind, id: id)
            }
        case .gaana:
            let text = try await page("https://gaana.com/\(kind)/\(id)")
            list = try gaanaList(text)
        }
        if list.tracks.isEmpty && list.ready.isEmpty { throw Failure.noSongs }
        return list
    }

    private static func request(_ url: String) throws -> URLRequest {
        guard let address = URL(string: url) else { throw Failure.notALink }
        var request = URLRequest(url: address)
        request.setValue(browser, forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }

    private static func page(_ url: String) async throws -> String {
        let (data, _) = try await URLSession.shared.data(for: try request(url))
        guard let text = String(data: data, encoding: .utf8) else { throw Failure.noTrackList }
        return text
    }

    private static func jsonObject(_ url: String) async throws -> [String: Any] {
        let (data, _) = try await URLSession.shared.data(for: try request(url))
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.noTrackList
        }
        return root
    }

    /// Where a short share link really goes (the session follows the redirects).
    private static func finalURL(_ url: String) async throws -> String {
        let (_, response) = try await URLSession.shared.data(for: try request(url))
        return response.url?.absoluteString ?? url
    }

    /// A text field of a JSON object, whether it came as a string or a number.
    private static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func number(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    /// Apple Music: the page carries the list it draws as JSON. Every song row has a title, an
    /// artist name and a length; the playlist's own name is the page's MusicPlaylist entry.
    static func appleList(_ page: String, fallbackName: String) throws -> Read {
        guard let data = groups(#"id="serialized-server-data">(.*?)</script>"#, in: page,
                                options: [.dotMatchesLineSeparators])?[1],
              let root = try? JSONSerialization.jsonObject(with: Data(data.utf8))
        else { throw Failure.noTrackList }

        var tracks: [SpotifyPlaylist.Track] = []
        func walk(_ node: Any) {
            if let object = node as? [String: Any] {
                if let title = object["title"] as? String,
                   let artist = object["artistName"] as? String,
                   let duration = number(object["duration"]) {
                    tracks.append(SpotifyPlaylist.Track(
                        title: title.trimmingCharacters(in: .whitespaces),
                        artists: artist.trimmingCharacters(in: .whitespaces),
                        durationSeconds: duration / 1000))
                } else {
                    for value in object.values { walk(value) }
                }
            } else if let array = node as? [Any] {
                for value in array { walk(value) }
            }
        }
        walk(root)

        var name = fallbackName
        if let raw = groups(#""@type":"Music(?:Playlist|Album)","name":"((?:[^"\\]|\\.)*)""#, in: page)?[1],
           let decoded = try? JSONSerialization.jsonObject(
               with: Data("\"\(raw)\"".utf8), options: .fragmentsAllowed) as? String {
            name = decoded
        }
        // The page lists the first hundred; a longer list is cut there.
        return Read(name: name, tracks: distinct(tracks), mayHaveMore: tracks.count >= 100)
    }

    /// YouTube Music: the songs are already here, so they are added as they are, with no search.
    private static func youtubeList(_ id: String) async -> Read {
        let bare = id.hasPrefix("VL") ? String(id.dropFirst(2)) : id
        let songs = await YouTube.playlist(browseId: "VL" + bare)
        var seen = Set<String>()
        let unique = songs.filter { seen.insert($0.videoId).inserted }
        let name = await youtubeTitle(bare) ?? "YouTube Music playlist"
        return Read(name: name, tracks: [], mayHaveMore: false, ready: unique)
    }

    /// The list's own name, from YouTube's open oEmbed answer.
    private static func youtubeTitle(_ id: String) async -> String? {
        let page = "https://www.youtube.com/playlist?list=\(id)"
        guard let encoded = page.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let root = try? await jsonObject("https://www.youtube.com/oembed?url=\(encoded)&format=json")
        else { return nil }
        return (root["title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// JioSaavn: its own web API answers a page of the list at a time.
    private static func saavnList(kind: String, token: String) async throws -> Read {
        var tracks: [SpotifyPlaylist.Track] = []
        var name = "JioSaavn playlist"
        var total = Int.max
        var pageNumber = 1
        while tracks.count < total && pageNumber <= 20 {
            let root = try await jsonObject(
                "https://www.jiosaavn.com/api.php?__call=webapi.get&token=\(token)&type=\(kind)&p=\(pageNumber)&n=100"
                    + "&includeMetaTags=0&ctx=web6dot0&api_version=4&_format=json&_marker=0")
            if pageNumber == 1 {
                if let title = string(root["title"]) { name = unescape(title) }
                total = number(root["list_count"]) ?? 0
            }
            let list = root["list"] as? [[String: Any]] ?? []
            if list.isEmpty { break }
            for item in list {
                guard let title = string(item["title"]).map(unescape) else { continue }
                let info = item["more_info"] as? [String: Any]
                let primary = ((info?["artistMap"] as? [String: Any])?["primary_artists"] as? [[String: Any]] ?? [])
                    .compactMap { string($0["name"]).map(unescape) }
                let artists = primary.isEmpty
                    ? unescape(string(item["subtitle"])?.components(separatedBy: " - ").first ?? "")
                    : primary.joined(separator: ", ")
                let seconds = number(info?["duration"]) ?? 0
                tracks.append(SpotifyPlaylist.Track(title: title, artists: artists, durationSeconds: seconds))
            }
            pageNumber += 1
        }
        return Read(name: name, tracks: tracks, mayHaveMore: false)
    }

    /// Deezer: an open API, a hundred songs a page.
    private static func deezerList(kind: String, id: String) async throws -> Read {
        let head = try await jsonObject("https://api.deezer.com/\(kind)/\(id)")
        if head["error"] != nil { throw Failure.noTrackList }
        let name = string(head["title"]) ?? "Deezer playlist"
        let albumArtist = string((head["artist"] as? [String: Any])?["name"])
        var tracks: [SpotifyPlaylist.Track] = []
        var next: String? = "https://api.deezer.com/\(kind)/\(id)/tracks?limit=100"
        var rounds = 0
        while let url = next, rounds < 100 {
            rounds += 1
            let body = try await jsonObject(url)
            for item in body["data"] as? [[String: Any]] ?? [] {
                guard let title = string(item["title"]) else { continue }
                let artist = string((item["artist"] as? [String: Any])?["name"]) ?? albumArtist ?? ""
                tracks.append(SpotifyPlaylist.Track(
                    title: title, artists: artist, durationSeconds: number(item["duration"]) ?? 0))
            }
            next = string(body["next"])
        }
        return Read(name: name, tracks: tracks, mayHaveMore: false)
    }

    /// Gaana: the page describes its list for search engines, songs with artist and length.
    static func gaanaList(_ page: String) throws -> Read {
        guard let regex = try? NSRegularExpression(
            pattern: #"<script[^>]*application/ld\+json[^>]*>(.*?)</script>"#,
            options: [.dotMatchesLineSeparators])
        else { throw Failure.noTrackList }
        let blocks = regex.matches(in: page, range: NSRange(page.startIndex..., in: page)).compactMap {
            Range($0.range(at: 1), in: page).map { String(page[$0]) }
        }
        guard let block = blocks.first(where: { $0.contains("MusicRecording") }),
              let root = try? JSONSerialization.jsonObject(with: Data(block.utf8)) as? [String: Any]
        else { throw Failure.noTrackList }

        let list = (root["track"] ?? root["tracks"]) as? [[String: Any]] ?? []
        let tracks: [SpotifyPlaylist.Track] = list.compactMap { item in
            guard let title = string(item["name"]).map(unescape) else { return nil }
            var artist = ""
            if let by = item["byArtist"] as? [String: Any] {
                artist = string(by["name"]) ?? ""
            } else if let by = item["byArtist"] as? [[String: Any]] {
                artist = by.compactMap { string($0["name"]) }.joined(separator: ", ")
            }
            return SpotifyPlaylist.Track(title: title, artists: unescape(artist),
                                         durationSeconds: isoSeconds(string(item["duration"])))
        }
        let total = number(root["numTracks"]) ?? tracks.count
        return Read(name: string(root["name"]).map(unescape) ?? "Gaana playlist",
                    tracks: tracks, mayHaveMore: total > tracks.count)
    }

    /// "PT02M54S" → 174.
    static func isoSeconds(_ text: String?) -> Int {
        guard let text, let parts = groups(#"PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?"#, in: text) else { return 0 }
        return (Int(parts[1]) ?? 0) * 3600 + (Int(parts[2]) ?? 0) * 60 + (Int(parts[3]) ?? 0)
    }

    private static func unescape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Each song once, in the order first seen.
    private static func distinct(_ tracks: [SpotifyPlaylist.Track]) -> [SpotifyPlaylist.Track] {
        var seen = Set<String>()
        return tracks.filter { seen.insert("\($0.title)\u{1}\($0.artists)\u{1}\($0.durationSeconds)").inserted }
    }
}
