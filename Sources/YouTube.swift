import Foundation

/// Fully on-device YouTube access — no server of our own.
///
/// - Playback: the **VISIONOS** client — no PoToken, no signature cipher, and its
///   CDN URLs have no range/throttle cap, so AVPlayer streams them directly.
/// - Search: the **WEB_REMIX** (YouTube Music) client → real song results.
enum YouTube {

    static let visionUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private static let visionVersion = "0.1"
    private static let remixVersion = "1.20260213.01.00"
    private static let webUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"
    private static let musicPlayer = "https://music.youtube.com/youtubei/v1/player?prettyPrint=false"
    private static let musicSearch = "https://music.youtube.com/youtubei/v1/search?prettyPrint=false"
    private static let musicBrowse = "https://music.youtube.com/youtubei/v1/browse?prettyPrint=false"
    private static let musicSuggest = "https://music.youtube.com/youtubei/v1/music/get_search_suggestions?prettyPrint=false"
    private static let musicAccount = "https://music.youtube.com/youtubei/v1/account/account_menu?prettyPrint=false"
    /// YouTube Music "Songs" search filter.
    private static let songsFilter = "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"

    /// Every way the catalogue will let a search be narrowed.
    ///
    /// `everything` sends no filter at all, which is a different request rather
    /// than a filter meaning all — the catalogue answers an unfiltered query
    /// with its own mixture, ranked together, and no single filter reproduces
    /// that.
    ///
    /// The rest each return `musicResponsiveListItemRenderer` rows. Songs,
    /// videos and episodes carry a videoId and play; the others carry a
    /// browseId and open a page.
    enum SearchScope: String, CaseIterable, Identifiable {
        case everything, songs, videos, albums, artists
        case communityPlaylists, featuredPlaylists
        case podcasts, episodes, profiles

        var id: String { rawValue }

        var title: String {
            switch self {
            case .everything: return String(localized: "All")
            case .songs: return String(localized: "Songs")
            case .videos: return String(localized: "Videos")
            case .albums: return String(localized: "Albums")
            case .artists: return String(localized: "Artists")
            case .communityPlaylists: return String(localized: "Community playlists")
            case .featuredPlaylists: return String(localized: "Featured playlists")
            case .podcasts: return String(localized: "Podcasts")
            case .episodes: return String(localized: "Episodes")
            case .profiles: return String(localized: "Profiles")
            }
        }

        /// Nil means ask without a filter.
        var params: String? {
            switch self {
            case .everything: return nil
            case .songs: return "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
            case .videos: return "EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D"
            case .albums: return "EgWKAQIYAWoKEAkQChAFEAMQBA%3D%3D"
            case .artists: return "EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D"
            case .communityPlaylists: return "EgeKAQQoAEABagoQAxAEEAoQCRAF"
            case .featuredPlaylists: return "EgeKAQQoADgBagwQDhAKEAMQBRAJEAQ%3D"
            case .podcasts: return "EgWKAQJQAWoKEAkQChAFEAMQBA%3D%3D"
            case .episodes: return "EgWKAQJYAWoKEAkQChAFEAMQBA%3D%3D"
            case .profiles: return "EgWKAQJYAWoSEAUQCRADEAQQEBAVEAoQDhAR"
            }
        }

        /// Whether results from this tab are songs to play rather than pages to open.
        var isPlayable: Bool {
            self == .songs || self == .videos || self == .episodes
        }

        /// Artists and profiles are people, and people render as circles.
        var isCircular: Bool { self == .artists || self == .profiles }
    }

    /// Albums, artists and playlists — the tabs that aren't songs. Returns cards
    /// that open a page; use `search(_:)` for playable songs.
    static func searchCards(_ query: String, scope: SearchScope) async -> [HomeItem] {
        guard !scope.isPlayable else { return [] }
        let visitor = await visitorData()
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        var body: [String: Any] = [
            "context": ["client": client],
            "query": query,
        ]
        // Left out entirely for "All" — an empty params string is not the same
        // request as no params at all.
        if let params = scope.params { body["params"] = params }

        guard let json = await post(musicSearch, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body)
        else { return [] }

        var out: [HomeItem] = []
        var seen = Set<String>()
        collectSearchCards(json, circular: scope.isCircular, into: &out, seen: &seen)
        return out
    }

    /// Rows whose navigation is a browse endpoint — an album, artist or playlist.
    private static func collectSearchCards(_ node: Any, circular: Bool,
                                           into out: inout [HomeItem], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let r = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                let nav = r["navigationEndpoint"] as? [String: Any]
                let browse = nav?["browseEndpoint"] as? [String: Any]
                if let id = browse?["browseId"] as? String, !id.isEmpty, seen.insert(id).inserted {
                    let cols = r["flexColumns"] as? [[String: Any]] ?? []
                    out.append(HomeItem(title: flexText(cols, 0),
                                        subtitle: flexText(cols, 1),
                                        thumbnail: musicThumb(r["thumbnail"]),
                                        videoId: nil, browseId: id,
                                        isCircular: circular))
                }
                return
            }
            for (_, v) in dict {
                collectSearchCards(v, circular: circular, into: &out, seen: &seen)
            }
        } else if let arr = node as? [Any] {
            for v in arr { collectSearchCards(v, circular: circular, into: &out, seen: &seen) }
        }
    }

    private static var cachedVisitor: String?
    /// When the visitor id was fetched. One kept from the moment the app was
    /// opened lived as long as the app did — days, for one left in the
    /// background — so it is fetched again once it is a few hours old.
    private static var visitorFetchedAt: Date?
    private static let visitorMaxAge: TimeInterval = 6 * 60 * 60
    private static let visitorLock = NSLock()

    /// The connection every request to YouTube goes through, replaceable.
    ///
    /// The shared one cannot be replaced, and after hours in the background
    /// it was still holding connections the system had long since closed.
    private static var session = URLSession(configuration: .default)
    private static let sessionLock = NSLock()
    private static var currentSession: URLSession { sessionLock.withLock { session } }

    /// What opening the app afresh gives the network side, without closing it.
    ///
    /// Left in the background for a few hours, the app came back holding a
    /// visitor id and connections from when it was opened, and every song's
    /// lookup failed: the setting that skips a song that won't play then ran
    /// through the whole queue, and only closing the app and opening it again
    /// made the same songs play. This is that reopening, for the parts that go
    /// stale: a new visitor id, new connections, and every source back in its
    /// place in the order.
    static func freshStart() {
        visitorLock.withLock {
            cachedVisitor = nil
            visitorFetchedAt = nil
        }
        urlCacheLock.withLock { urlCache.removeAll() }
        sourceLock.withLock {
            lastWorked = nil
            benchedUntil.removeAll()
            sourceOf.removeAll()
        }
        let old = sessionLock.withLock { () -> URLSession in
            let old = session
            session = URLSession(configuration: .default)
            return old
        }
        // Let go of the old one later, not now: a request that picked it up a
        // moment ago would start on a session already let go, and iOS stops
        // the whole app for that rather than failing the one request.
        DispatchQueue.global().asyncAfter(deadline: .now() + 120) {
            old.finishTasksAndInvalidate()
        }
        VideoArtLog.note("fresh start: new visitor id, new connections, sources reset")
    }

    /// Resolved streams cached until near their expiry (lets us prefetch).
    private static var urlCache: [String: (url: URL, duration: Double, expires: Date)] = [:]
    /// Concurrent downloads and the player's prefetch all touch the cache —
    /// unlocked access was a data race that silently killed download tasks.
    private static let urlCacheLock = NSLock()

    // MARK: - Stream (VISIONOS, uncapped → direct streaming)

    /// Returns the playable URL and the REAL duration (seconds) from the format —
    /// AVPlayer misreads this fragmented MP4's own duration (~2×), so we carry the
    /// true value from `approxDurationMs`/`lengthSeconds`.
    /// Per-song loudness from `playerConfig.audioConfig.loudnessDb`, kept beside
    /// the URL cache so volume normalisation needs no extra request.
    private static var loudnessCache: [String: Double] = [:]
    private static let loudnessLock = NSLock()

    static func loudnessDb(for videoId: String) -> Double? {
        loudnessLock.withLock { loudnessCache[videoId] }
    }

    /// Broadcasts that are on air.
    ///
    /// Nothing about such an item says what it is until its address is asked
    /// for, and then everything is different: a playlist of segments instead of
    /// a file, no length, no end, and nothing worth keeping on disk. So the
    /// answer is remembered here for whoever needs to know.
    private static var liveIds = Set<String>()
    private static let liveLock = NSLock()

    static func isLive(_ videoId: String) -> Bool {
        liveLock.withLock { liveIds.contains(videoId) }
    }

    private static func mark(live videoId: String, _ live: Bool) {
        liveLock.withLock {
            if live { liveIds.insert(videoId) } else { liveIds.remove(videoId) }
        }
    }

    // Which stream source to ask first, learnt as songs play.
    //
    // The order in Settings is where it starts, but YouTube turns sources away
    // without warning — for days one would answer nothing but "confirm you're
    // not a bot" — and asking a refused source first for every song, then
    // giving up on the song when the next one's address would not play on the
    // phone, skipped five or six songs for every one that played. So the
    // source that last worked is asked first, and one that was refused, or
    // whose address the phone could not play, waits at the back for a while.
    private static let sourceLock = NSLock()
    private static var lastWorked: StreamClient?
    private static var benchedUntil: [StreamClient: Date] = [:]
    private static var sourceOf: [String: StreamClient] = [:]
    private static let benchFor: TimeInterval = 10 * 60

    private static func ordered(_ chosen: [StreamClient]) -> [StreamClient] {
        sourceLock.withLock {
            let now = Date()
            let benched = chosen.filter { (benchedUntil[$0] ?? .distantPast) > now }
            var fresh = chosen.filter { !benched.contains($0) }
            if let lastWorked, let at = fresh.firstIndex(of: lastWorked) {
                fresh.insert(fresh.remove(at: at), at: 0)
            }
            return fresh + benched
        }
    }

    private static func bench(_ client: StreamClient) {
        sourceLock.withLock {
            benchedUntil[client] = Date().addingTimeInterval(benchFor)
            if lastWorked == client { lastWorked = nil }
        }
    }

    /// The phone could not play this address: the source that gave it goes to the back.
    static func streamFailed(_ url: URL) {
        let client = sourceLock.withLock { sourceOf[url.absoluteString] }
        if let client { bench(client) }
    }

    /// `lastResort`: when every source fails, ask for the 360p file as well
    /// (LastResortStream.swift). Only the song being played asks for it.
    static func streamURL(for videoId: String, lastResort: Bool = false) async -> (url: URL, duration: Double)? {
        // A stream link is good for one connection and one only — the first
        // request is served and every later one is refused outright. Handing
        // the same link out twice therefore hands out a link that cannot work,
        // which is why a song played once would sit at 0:00 the second time.
        //
        // So the cache is single use and short lived: it exists to let a
        // prefetch a few seconds ago be used now, and for nothing else.
        let hit = urlCacheLock.withLock { () -> (url: URL, duration: Double, expires: Date)? in
            guard let found = urlCache[videoId], found.expires > Date() else { return nil }
            urlCache.removeValue(forKey: videoId)
            return found
        }
        if let hit { return (hit.url, hit.duration) }

        let visitor = await visitorData()
        // Settings → Stream sources: walk the chosen order until one client
        // answers. Any single client can start being refused; the chain is what
        // keeps playback working when that happens.
        let clients = ordered(await MainActor.run { StreamPrefs.shared.order })
            + (lastResort ? [StreamClient.iosProducer] : [])
        // Highest bitrate, lowest, or whatever the connection can carry.
        let wantsLowest = await MainActor.run {
            let quality = PlaybackPrefs.shared.quality
            return quality == .low
                || (quality == .auto && !Reachability.shared.isUnmetered)
        }

        for client in clients {
            guard let picked = await resolve(videoId, with: client, visitor: visitor,
                                             wantsLowest: wantsLowest) else {
                bench(client)
                continue
            }
            VideoArtLog.note("audio: \(client.rawValue) gave \(videoId)")
            // Never remembered as the source that worked, and never kept for a
            // later lookup: next time the better sources may answer.
            if client.isLastResort { return (picked.url, picked.duration) }
            sourceLock.withLock {
                lastWorked = client
                sourceOf[picked.url.absoluteString] = client
                if sourceOf.count > 200 { sourceOf.removeAll() }
            }
            if isLive(videoId) { return (picked.url, picked.duration) }
            urlCacheLock.withLock {
                // Two minutes. Long enough to cover a prefetch followed by the
                // song actually starting; short enough that a link is never
                // still sitting here when it has already been spent.
                urlCache[videoId] = (picked.url, picked.duration,
                                     Date().addingTimeInterval(120))
            }
            return (picked.url, picked.duration)
        }
        return nil
    }

    /// One client's attempt at a playable audio URL.
    /// A picture-only stream for the Video Art player: the same answer the song
    /// comes from, read for its video rather than its sound. Adaptive video has
    /// no audio in it at all, which is exactly right — the song is the sound and
    /// this only has to be looked at.
    static func videoStreamURL(for videoId: String, maxHeight: Int) async -> URL? {
        await videoStream(for: videoId, maxHeight: maxHeight)?.url
    }

    /// The picture's address, and a second one to fall back on.
    ///
    /// The first is a plain H.264 file, which is what played before and is
    /// known to on every phone this has been tried on. The second, when
    /// YouTube offers one, is its HLS stream — the format this phone's player
    /// was built for, but one whose playlists also carry VP9 sizes not every
    /// phone decodes and whose addresses are tied to the network the lookup
    /// was made from. It is taken only once the file has refused to play.
    static func videoStream(for videoId: String, maxHeight: Int) async -> (url: URL, alternate: URL?)? {
        let visitor = await visitorData()
        let preferred = await MainActor.run { StreamPrefs.shared.order }
        let clients = preferred.filter { $0 != .ios } + [StreamClient.ios]

        // All three clients are asked at once and the answers taken in the
        // order of preference. Asked one after another, a label's video — the
        // common music video — cost two refusals, each a round trip and each
        // retried with the account, before the client that says yes was
        // reached: several seconds of a fourteen-second wait for a picture
        // that Android shows in two.
        let answers = await withTaskGroup(of: (Int, [String: Any]?).self) { group -> [Int: [String: Any]?] in
            for (at, client) in clients.enumerated() {
                group.addTask {
                    var context = client.context
                    if let visitor { context["visitorData"] = visitor }
                    let body: [String: Any] = [
                        "context": ["client": context],
                        "videoId": videoId,
                        "contentCheckOk": true, "racyCheckOk": true,
                    ]
                    var answer = await post(musicPlayer, name: client.number, version: client.version,
                                            userAgent: client.userAgent, visitor: visitor, body: body)
                    if refusedWithoutSignIn(answer), Auth.shared.isLoggedIn {
                        answer = await post(musicPlayer, name: client.number, version: client.version,
                                            userAgent: client.userAgent, visitor: visitor,
                                            body: body, login: true)
                    }
                    return (at, answer)
                }
            }
            var out: [Int: [String: Any]?] = [:]
            for await (at, answer) in group { out[at] = answer }
            return out
        }

        for (at, client) in clients.enumerated() {
            let answer = answers[at] ?? nil
            let status = (answer?["playabilityStatus"] as? [String: Any])
            VideoArtLog.note("stream: \(client.rawValue) for \(videoId) → "
                + "\(answer == nil ? "no answer" : (status?["status"] as? String ?? "?"))"
                + ((status?["reason"] as? String).map { " (\($0.prefix(40)))" } ?? ""))
            guard let json = answer,
                  status?["status"] as? String == "OK",
                  let streaming = json["streamingData"] as? [String: Any]
            else { continue }

            let hls = (streaming["hlsManifestUrl"] as? String).flatMap(URL.init(string:))
            guard let formats = streaming["adaptiveFormats"] as? [[String: Any]] else {
                if let hls { return (hls, nil) }
                continue
            }

            // The biggest picture that still fits the cap — anything taller is
            // data spent on detail this screen cannot show. H.264 only: an mp4
            // can also carry AV1, which most iPhones cannot decode.
            var best: [String: Any]?
            var bestHeight = -1
            for f in formats {
                let mime = f["mimeType"] as? String ?? ""
                guard mime.hasPrefix("video/mp4"), mime.contains("avc1"),
                      let u = f["url"] as? String, !u.isEmpty,
                      let height = f["height"] as? Int, height <= maxHeight
                else { continue }
                if height > bestHeight { bestHeight = height; best = f }
            }
            if let best, let u = best["url"] as? String, let url = URL(string: u) {
                // The HLS stream goes first whenever there is one, and the file is
                // the fallback. The file is a fragmented video-only mp4 made for
                // another kind of player: the phone's own played it for a couple of
                // minutes, then — reopened or moved along — kept its clock running
                // and drew nothing, a black picture over a song still playing. HLS
                // is the phone's own format, held to the same height as the file.
                if let hls {
                    VideoArtLog.note("stream: hls from \(client.rawValue), file \(bestHeight)p itag \(best["itag"] ?? "?") as alternate")
                    return (hls, url)
                }
                VideoArtLog.note("stream: file \(bestHeight)p itag \(best["itag"] ?? "?") from \(client.rawValue)\(hls == nil ? "" : ", hls alternate")")
                return (url, hls)
            }
            VideoArtLog.note("stream: no H.264 file ≤\(maxHeight)p in \(formats.count) formats\(hls == nil ? "" : ", using hls")")
            if let hls { return (hls, nil) }
        }
        return nil
    }

    /// Whether YouTube refused this because nobody was signed in.
    ///
    /// Its own words are "Sign in to confirm you're not a bot". The status that
    /// carries them differs by client — LOGIN_REQUIRED on one, UNPLAYABLE on the
    /// next — so the reason is what is read.
    private static func refusedWithoutSignIn(_ json: [String: Any]?) -> Bool {
        guard let status = json?["playabilityStatus"] as? [String: Any] else { return false }
        let name = status["status"] as? String ?? ""
        guard name == "LOGIN_REQUIRED" || name == "UNPLAYABLE" else { return false }
        let reason = ((status["reason"] as? String) ?? "").lowercased()
        return reason.contains("sign in") || reason.contains("log in") || reason.contains("bot")
    }

    private static func resolve(_ videoId: String, with client: StreamClient,
                                visitor: String?,
                                wantsLowest: Bool) async -> (url: URL, duration: Double)? {
        var context = client.context
        if let visitor { context["visitorData"] = visitor }
        let body: [String: Any] = [
            "context": ["client": context],
            "videoId": videoId,
            "contentCheckOk": true, "racyCheckOk": true,
        ]
        var answer = await post(musicPlayer, name: client.number, version: client.version,
                                userAgent: client.userAgent, visitor: visitor, body: body)
        // "Sign in to confirm you're not a bot" is YouTube asking for an account,
        // not a statement about the song — and when somebody is signed in, we
        // have one. The first ask stays anonymous, because most songs need no
        // account and not every request should carry one; only a refusal of this
        // kind brings it out. Without this, a signed-in listener was refused
        // songs their own account can play.
        if refusedWithoutSignIn(answer), Auth.shared.isLoggedIn {
            answer = await post(musicPlayer, name: client.number, version: client.version,
                                userAgent: client.userAgent, visitor: visitor,
                                body: body, login: true)
        }
        // Why a source said no is written down: "it skips every song" can only
        // be fixed from the reason, and the reason is gone once the song is.
        let status = answer?["playabilityStatus"] as? [String: Any]
        guard let json = answer,
              status?["status"] as? String == "OK",
              let streaming = json["streamingData"] as? [String: Any]
        else {
            VideoArtLog.note("audio: \(client.rawValue) for \(videoId) → "
                + (answer == nil ? "no answer" : (status?["status"] as? String ?? "?"))
                + ((status?["reason"] as? String).map { " (\($0.prefix(40)))" } ?? ""))
            return nil
        }

        // A broadcast that is on air has no formats to choose between: YouTube
        // serves it as a playlist of segments instead, which is what a 24/7
        // station is. AVPlayer plays such a playlist natively, so it is handed
        // over as it comes — with no length, because it has no end. Without
        // this, a station resolved to nothing and sat at 0:00.
        let details = json["videoDetails"] as? [String: Any]
        if details?["isLive"] as? Bool == true,
           let manifest = streaming["hlsManifestUrl"] as? String,
           let url = URL(string: manifest) {
            mark(live: videoId, true)
            return (url, 0)
        }
        mark(live: videoId, false)

        // The last resort answers with a progressive file only.
        if client.isLastResort {
            return await LastResortStream.resolve(streaming, details: details, videoId: videoId)
        }

        guard let formats = streaming["adaptiveFormats"] as? [[String: Any]] else { return nil }

        // Track loudness for volume normalisation, when the source reports it
        // (ANDROID_VR did; it is gone, refused as a bot). Otherwise it quietly
        // stays empty.
        if let config = json["playerConfig"] as? [String: Any],
           let audio = config["audioConfig"] as? [String: Any],
           let db = audio["loudnessDb"] as? Double {
            loudnessLock.withLock { loudnessCache[videoId] = db }
        }

        // Audio/mp4 (AAC) with a direct url — iOS can't play Opus/WebM.
        var best: [String: Any]?
        var bestRate = wantsLowest ? Int.max : -1
        for f in formats {
            let mime = f["mimeType"] as? String ?? ""
            guard mime.hasPrefix("audio/mp4"), let u = f["url"] as? String, !u.isEmpty else { continue }
            let rate = (f["bitrate"] as? Int) ?? (f["averageBitrate"] as? Int) ?? 0
            if wantsLowest ? (rate < bestRate) : (rate > bestRate) { bestRate = rate; best = f }
        }
        guard let best, let u = best["url"] as? String, let url = URL(string: u) else {
            VideoArtLog.note("audio: \(client.rawValue) for \(videoId) → no audio/mp4 in \(formats.count) formats")
            return nil
        }

        var dur = (Double(best["approxDurationMs"] as? String ?? "") ?? 0) / 1000
        if dur <= 0, let ls = details?["lengthSeconds"] as? String {
            dur = Double(ls) ?? 0
        }
        return (url, dur)
    }

    // MARK: - Search (WEB_REMIX music, on-device)

    /// Playable results — songs by default, or whichever playable tab is asked for.
    static func search(_ query: String, scope: SearchScope = .songs) async -> [Track] {
        let visitor = await visitorData()
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        var body: [String: Any] = [
            "context": ["client": client],
            "query": query,
        ]
        // Videos and episodes are their own tabs; asking for them with the songs
        // filter would quietly hand back songs instead. "All" asks with none.
        if let params = scope.params {
            body["params"] = params
        }
        guard let json = await post(musicSearch, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body)
        else { return [] }
        return parseMusicSearch(json)
    }

 /// Live search suggestions as you type.
    /// Section 0 is the completed query strings, section 1 is real songs — so
    /// we can put playable results above text suggestions while you type.
    static func searchSuggestions(_ query: String) async -> (queries: [String], songs: [Track]) {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return ([], []) }

        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client], "input": q]

        guard let json = await post(musicSuggest, name: "67",
                                    version: remixVersion, userAgent: webUA,
                                    visitor: visitor, body: body),
              let sections = json["contents"] as? [[String: Any]]
        else { return ([], []) }

        var queries: [String] = []
        var songs: [Track] = []
        var seen = Set<String>()

        for section in sections {
            guard let contents = (section["searchSuggestionsSectionRenderer"] as? [String: Any])?["contents"]
                    as? [[String: Any]] else { continue }
            for item in contents {
                if let renderer = item["searchSuggestionRenderer"] as? [String: Any] {
                    let text = runsJoined(renderer["suggestion"])
                    if !text.isEmpty { queries.append(text) }
                } else if item["musicResponsiveListItemRenderer"] != nil {
                    collectTracks(item, into: &songs, seen: &seen)
                }
            }
        }
        return (queries, songs)
    }

    private static func parseMusicSearch(_ json: [String: Any]) -> [Track] {
        guard
            let contents = json["contents"] as? [String: Any],
            let tabbed = contents["tabbedSearchResultsRenderer"] as? [String: Any],
            let tabs = tabbed["tabs"] as? [[String: Any]],
            let tabRenderer = tabs.first?["tabRenderer"] as? [String: Any],
            let content = tabRenderer["content"] as? [String: Any],
            let sectionList = content["sectionListRenderer"] as? [String: Any],
            let sections = sectionList["contents"] as? [[String: Any]]
        else { return [] }

        var out: [Track] = []
        for section in sections {
            guard
                let shelf = section["musicShelfRenderer"] as? [String: Any],
                let items = shelf["contents"] as? [[String: Any]]
            else { continue }
            for item in items {
                guard let r = item["musicResponsiveListItemRenderer"] as? [String: Any] else { continue }
                let videoId = (r["playlistItemData"] as? [String: Any])?["videoId"] as? String
                    ?? overlayVideoId(r["overlay"])
                guard let vid = videoId, !vid.isEmpty else { continue }
                let cols = r["flexColumns"] as? [[String: Any]] ?? []
                let videoType = deepString(r, key: "musicVideoType")
                out.append(Track(
                    videoId: vid,
                    title: flexText(cols, 0),
                    artist: flexArtist(cols),
                    thumbnail: musicThumb(r["thumbnail"]),
                    duration: flexDuration(cols),   // 0 when the row carries none
                    artistId: flexArtistId(cols),
                    video: videoType.map { $0 != "MUSIC_VIDEO_TYPE_ATV" },
                    videoType: videoType
                ))
                if out.count >= 25 { return out }
            }
        }
        return out
    }

    // MARK: - Finding a song's video (Video Art)

    /// The everyday site's own client, for the one question YouTube Music
    /// cannot answer: a great many songs have a video that was never marked as
    /// the artist's there, and only a search of youtube.com finds it. It uses
    /// the same web client version as the account list further down.
    private static let webSearch = "https://www.youtube.com/youtubei/v1/search?prettyPrint=false"

    /// YouTube Music's video search, row by row, with what the Video Art
    /// finder weighs: the official mark, the artist line, views and length.
    ///
    /// Asked in English whatever the app's language, as the view counts are
    /// read from text — "2.1B views" — and another language writes them
    /// differently. Titles are the uploaders' own either way.
    static func musicVideoRows(_ query: String) async -> [VideoArtFinder.MusicRow] {
        let visitor = await visitorData()
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": "en", "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        var body: [String: Any] = [
            "context": ["client": client],
            "query": query,
        ]
        if let params = SearchScope.videos.params { body["params"] = params }
        guard let json = await post(musicSearch, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body),
              let contents = json["contents"] as? [String: Any],
              let tabbed = contents["tabbedSearchResultsRenderer"] as? [String: Any],
              let tabs = tabbed["tabs"] as? [[String: Any]],
              let tabRenderer = tabs.first?["tabRenderer"] as? [String: Any],
              let content = tabRenderer["content"] as? [String: Any],
              let sectionList = content["sectionListRenderer"] as? [String: Any],
              let sections = sectionList["contents"] as? [[String: Any]]
        else { return [] }

        var out: [VideoArtFinder.MusicRow] = []
        for section in sections {
            guard let shelf = section["musicShelfRenderer"] as? [String: Any],
                  let items = shelf["contents"] as? [[String: Any]] else { continue }
            for item in items {
                guard let r = item["musicResponsiveListItemRenderer"] as? [String: Any] else { continue }
                let videoId = (r["playlistItemData"] as? [String: Any])?["videoId"] as? String
                    ?? overlayVideoId(r["overlay"])
                guard let vid = videoId, !vid.isEmpty else { continue }
                let cols = r["flexColumns"] as? [[String: Any]] ?? []
                // "Artist • 2.1B views • 3:44", or the uploading channel in the artist's place.
                let parts = flexLine(cols, 1).components(separatedBy: "•")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                out.append(VideoArtFinder.MusicRow(
                    videoId: vid,
                    title: flexLine(cols, 0),
                    artist: parts.first ?? "",
                    views: VideoArtFinder.views(parts.first(where: { $0.contains("view") }) ?? ""),
                    length: VideoArtFinder.seconds(parts.last ?? ""),
                    isOfficial: deepString(r, key: "musicVideoType") == "MUSIC_VIDEO_TYPE_OMV"
                ))
            }
        }
        return out
    }

    /// Everyday YouTube's search, as its own website asks it: each video's
    /// title, channel, the channel's badges, views and length, in the order
    /// the site ranks them.
    static func everydayVideoRows(_ query: String) async -> [VideoArtFinder.WebRow] {
        let client: [String: Any] = ["clientName": "WEB", "clientVersion": webVersion,
                                     "hl": "en", "gl": ContentPrefs.locale.gl]
        let body: [String: Any] = ["context": ["client": client], "query": query]
        guard let json = await post(webSearch, name: "1", version: webVersion, userAgent: webUA,
                                    visitor: nil, body: body, site: "https://www.youtube.com")
        else { return [] }
        var renderers: [[String: Any]] = []
        collectVideoRenderers(json, into: &renderers)
        return renderers.map { r in
            let badges = (r["ownerBadges"] as? [[String: Any]] ?? []).compactMap {
                ($0["metadataBadgeRenderer"] as? [String: Any])?["style"] as? String
            }
            let views = (r["viewCountText"] as? [String: Any])?["simpleText"] as? String ?? ""
            let length = (r["lengthText"] as? [String: Any])?["simpleText"] as? String ?? ""
            return VideoArtFinder.WebRow(
                videoId: r["videoId"] as? String ?? "",
                title: runsJoined(r["title"]),
                channel: runsJoined(r["ownerText"]),
                artistBadge: badges.contains { $0.contains("ARTIST") },
                verified: badges.contains { $0.contains("VERIFIED") },
                views: VideoArtFinder.views(views),
                length: VideoArtFinder.seconds(length)
            )
        }
    }

    /// Every `videoRenderer` below `node`, in page order. Arrays keep the
    /// site's order; a dictionary has none, so its keys are visited sorted,
    /// which at least gives the same answer every time.
    private static func collectVideoRenderers(_ node: Any, into out: inout [[String: Any]]) {
        if let dict = node as? [String: Any] {
            if let r = dict["videoRenderer"] as? [String: Any] { out.append(r) }
            for key in dict.keys.sorted() {
                if let value = dict[key] { collectVideoRenderers(value, into: &out) }
            }
        } else if let arr = node as? [Any] {
            for v in arr { collectVideoRenderers(v, into: &out) }
        }
    }

    /// A flex column's whole text, every run joined.
    private static func flexLine(_ cols: [[String: Any]], _ i: Int) -> String {
        guard cols.indices.contains(i),
              let r = cols[i]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
        else { return "" }
        return runsJoined(r["text"])
    }

    // MARK: - Home feed (WEB_REMIX browse FEmusic_home)

    /// The YouTube Music home: filter chips + carousels (personalized when signed in).
    /// `params` re-browses filtered to a chip's mood.
    /// The home feed. Pass `continuation` to fetch the next page of shelves —
    /// that token is session-bound, so the cached `visitorData` must be sent
    /// with it or YouTube answers with an empty page.
    static func home(params: String? = nil, continuation: String? = nil) async -> HomeFeed {
        let visitor = await visitorData()
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }

        var body: [String: Any] = ["context": ["client": client]]
        if let continuation {
            body["continuation"] = continuation
        } else {
            body["browseId"] = "FEmusic_home"
            if let params { body["params"] = params }
        }

        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return .empty }
        let feed = continuation == nil ? parseHome(json) : parseHomeContinuation(json)
        if !feed.chips.isEmpty { knownChips = feed.chips }
        return feed
    }

    /// Continuation pages arrive under `continuationContents.sectionListContinuation`
    /// rather than the tabbed browse shape.
    private static func parseHomeContinuation(_ json: [String: Any]) -> HomeFeed {
        guard let cc = json["continuationContents"] as? [String: Any],
              let list = cc["sectionListContinuation"] as? [String: Any]
        else { return .empty }
        let sections = parseShelves(list["contents"] as? [[String: Any]] ?? [])
        return HomeFeed(chips: [], sections: sections,
                        continuation: nextContinuation(list))
    }

    /// The `continuations[].nextContinuationData.continuation` token, if present.
    private static func nextContinuation(_ node: [String: Any]) -> String? {
        guard let list = node["continuations"] as? [[String: Any]] else { return nil }
        for entry in list {
            if let next = (entry["nextContinuationData"] as? [String: Any])?["continuation"] as? String {
                return next
            }
        }
        return nil
    }

    private static func parseShelves(_ sections: [[String: Any]]) -> [HomeSection] {
        var out: [HomeSection] = []
        for section in sections {
            guard let shelf = section["musicCarouselShelfRenderer"] as? [String: Any] else { continue }
            let header = (shelf["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
            let title = runsFirst(header?["title"])
            let contentsArr = shelf["contents"] as? [[String: Any]] ?? []
            let isSongs = contentsArr.first?["musicResponsiveListItemRenderer"] != nil
            let items = contentsArr.compactMap(parseHomeItem)
            // YouTube's own "see all" for this shelf, when it offers one.
            let more = ((header?["moreContentButton"] as? [String: Any])?["buttonRenderer"]
                as? [String: Any])?["navigationEndpoint"] as? [String: Any]
            let browse = more?["browseEndpoint"] as? [String: Any]
            if !items.isEmpty {
                out.append(HomeSection(title: title, items: items, isSongs: isSongs,
                                       browseId: browse?["browseId"] as? String,
                                       params: browse?["params"] as? String))
            }
        }
        return out
    }

    private static func parseHome(_ json: [String: Any]) -> HomeFeed {
        guard
            let contents = json["contents"] as? [String: Any],
            let browse = contents["singleColumnBrowseResultsRenderer"] as? [String: Any],
            let tabs = browse["tabs"] as? [[String: Any]],
            let tab = tabs.first?["tabRenderer"] as? [String: Any],
            let tabContent = tab["content"] as? [String: Any],
            let sectionList = tabContent["sectionListRenderer"] as? [String: Any],
            let sections = sectionList["contents"] as? [[String: Any]]
        else { return .empty }

        return HomeFeed(chips: parseChips(sectionList),
                        sections: parseShelves(sections),
                        continuation: nextContinuation(sectionList))
    }

    private static func parseChips(_ sectionList: [String: Any]) -> [HomeChip] {
        guard let header = sectionList["header"] as? [String: Any],
              let cloud = header["chipCloudRenderer"] as? [String: Any],
              let chips = cloud["chips"] as? [[String: Any]] else { return [] }
        var out: [HomeChip] = [HomeChip(title: "All", params: nil)]
        for c in chips {
            guard let cr = c["chipCloudChipRenderer"] as? [String: Any] else { continue }
            let title = runsFirst(cr["text"])
            let params = ((cr["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["params"] as? String
            if !title.isEmpty { out.append(HomeChip(title: title, params: params)) }
        }
        return out
    }

    // MARK: - Lyrics (YouTube's own, via next -> MPLY browse)

    /// Plain lyrics YouTube Music carries for a track, plus the upstream source
    /// name it credits in the footer (usually Musixmatch). No login needed.
    static func lyrics(videoId: String) async -> (text: String, source: String)? {
        guard !videoId.isEmpty else { return nil }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }

        // The lyrics tab hangs off `next` as a browseId beginning MPLY.
        let nextURL = "https://music.youtube.com/youtubei/v1/next?prettyPrint=false"
        guard let nextJSON = await post(nextURL, name: "67", version: remixVersion,
                                        userAgent: webUA, visitor: visitor,
                                        body: ["context": ["client": client], "videoId": videoId])
        else { return nil }
        guard let browseId = findLyricsBrowseId(nextJSON) else { return nil }

        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor,
                                    body: ["context": ["client": client], "browseId": browseId]),
              let contents = json["contents"] as? [String: Any],
              let list = contents["sectionListRenderer"] as? [String: Any],
              let sections = list["contents"] as? [[String: Any]],
              let shelf = sections.first?["musicDescriptionShelfRenderer"] as? [String: Any]
        else { return nil }

        let text = runsJoined(shelf["description"])
        guard !text.isEmpty else { return nil }
        // Footer reads "Source: Musixmatch".
        let footer = runsJoined(shelf["footer"])
        let source = footer.replacingOccurrences(of: "Source: ", with: "")
        return (text, source.isEmpty ? "YouTube Music" : source)
    }

    private static func findLyricsBrowseId(_ node: Any) -> String? {
        findBrowseId(node, prefix: "MPLY")
    }

    /// First `browseId` under this node with the given prefix — the tabs hanging
    /// off `next` are identified that way (MPLY = lyrics, MPTR = related).
    private static func findBrowseId(_ node: Any, prefix: String) -> String? {
        if let dict = node as? [String: Any] {
            if let id = dict["browseId"] as? String, id.hasPrefix(prefix) { return id }
            for (_, v) in dict {
                if let found = findBrowseId(v, prefix: prefix) { return found }
            }
        } else if let arr = node as? [Any] {
            for v in arr {
                if let found = findBrowseId(v, prefix: prefix) { return found }
            }
        }
        return nil
    }

    // MARK: - Related (what powers the ever-changing home rails)

    /// The "Related" tab for a song: "You might also like", other performances,
 /// similar artists and so on. We seed Daily Discover and "Similar to X"
    /// from this, which is why its home feed differs on every refresh.
    static func related(videoId: String) async -> [HomeSection] {
        guard !videoId.isEmpty else { return [] }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }

        let nextURL = "https://music.youtube.com/youtubei/v1/next?prettyPrint=false"
        guard let nextJSON = await post(nextURL, name: "67", version: remixVersion,
                                        userAgent: webUA, visitor: visitor,
                                        body: ["context": ["client": client], "videoId": videoId]),
              let browseId = findBrowseId(nextJSON, prefix: "MPTR")
        else { return [] }

        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor,
                                    body: ["context": ["client": client], "browseId": browseId])
        else { return [] }

        var out: [HomeSection] = []
        collectShelves(json, into: &out)
        return out
    }

    /// YouTube Music's "My Supermix": the one mix drawn from all of a person's
    /// listening at once, so Hindi, English and Nepali favourites play side by
    /// side instead of one corner of their taste.
    ///
    /// The id is not the person's own — YouTube fills it from whoever is signed
    /// in. Signed out it plays a general mix, which is why the caller falls back
    /// to what has actually been played here.
    static let supermixPlaylistId = "RDTMAK5uy_kset8DisdE7LSD4TNjEVvrKRTmG7a56sY"

    /// The songs of a watch mix, in the order YouTube queued them.
    static func mix(playlistId: String) async -> [Track] {
        await radioPage(playlistId: playlistId).tracks
    }

    /// One page of a watch mix, and the key to the page after it.
    struct RadioPage {
        var tracks: [Track] = []
        /// Asks for the same radio's next page. A song's radio runs on for
        /// hundreds of songs this way, all of them like the song it began with.
        var continuation: String?
        /// The song the radio was asked for, when the request named it.
        var seed: Track?
    }

    /// A page of a watch mix: the first one, or the page after `continuation`.
    ///
    /// Paging the same radio is what keeps a long queue on the song it began
    /// with. Each page holds about fifty songs, some of them already on an
    /// earlier page, so the caller drops what it already has.
    ///
    /// With `videoId` the request also names the song, which then comes back
    /// at the head of the list with its title and art; it is handed back as
    /// `seed`, not in `tracks`.
    static func radioPage(playlistId: String, videoId: String? = nil,
                          continuation: String? = nil) async -> RadioPage {
        guard !playlistId.isEmpty else { return RadioPage() }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let nextURL = "https://music.youtube.com/youtubei/v1/next?prettyPrint=false"
        var body: [String: Any] = ["context": ["client": client], "playlistId": playlistId]
        if let videoId, !videoId.isEmpty { body["videoId"] = videoId }
        if let continuation, !continuation.isEmpty { body["continuation"] = continuation }
        // Signed in is the whole point of this mix, so the request carries the
        // account: the same id answers a stranger with a general mix.
        guard let json = await post(nextURL, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor,
                                    body: body,
                                    login: true)
        else { return RadioPage() }

        var out: [Track] = []
        var seen = Set<String>()
        collectPanelTracks(json, into: &out, seen: &seen)
        var page = RadioPage()
        if let videoId, let at = out.firstIndex(where: { $0.videoId == videoId }) {
            page.seed = out.remove(at: at)
        }
        page.tracks = ContentPrefs.withoutVideosUnlessOnly(out)
        page.continuation = radioContinuation(json)
        return page
    }

    /// The key to a watch queue's next page: `nextRadioContinuationData` (or
    /// `nextContinuationData`) on the queue's own panel, on the first page and
    /// on every page after.
    private static func radioContinuation(_ node: Any) -> String? {
        if let dict = node as? [String: Any] {
            for key in ["playlistPanelRenderer", "playlistPanelContinuation"] {
                guard let panel = dict[key] as? [String: Any],
                      let list = panel["continuations"] as? [[String: Any]] else { continue }
                for entry in list {
                    for name in ["nextRadioContinuationData", "nextContinuationData"] {
                        if let token = (entry[name] as? [String: Any])?["continuation"] as? String,
                           !token.isEmpty { return token }
                    }
                }
            }
            for value in dict.values {
                if let found = radioContinuation(value) { return found }
            }
        } else if let list = node as? [Any] {
            for value in list {
                if let found = radioContinuation(value) { return found }
            }
        }
        return nil
    }

    /// The songs of a watch queue (`playlistPanelVideoRenderer`), which is how a
    /// mix answers — not the list rows every other screen here is built from.
    private static func collectPanelTracks(_ node: Any, into out: inout [Track],
                                           seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let r = dict["playlistPanelVideoRenderer"] as? [String: Any] {
                if let vid = r["videoId"] as? String, !vid.isEmpty, seen.insert(vid).inserted {
                    let byline = runsJoined(r["longBylineText"])
                    let track = Track(videoId: vid,
                                      title: runsFirst(r["title"]),
                                      // "Artist • Album • 1.2M plays": the name is
                                      // the first segment of it.
                                      artist: byline.components(separatedBy: " • ").first?
                                          .trimmingCharacters(in: .whitespaces) ?? byline,
                                      thumbnail: panelThumb(r["thumbnail"]),
                                      duration: seconds(runsFirst(r["lengthText"])),
                                      artistId: panelArtistId(r["longBylineText"]),
                                      explicit: deepContains(r["badges"], "MUSIC_EXPLICIT_BADGE"),
                                      video: deepString(r, key: "musicVideoType")
                                          .map { $0 != "MUSIC_VIDEO_TYPE_ATV" })
                    // Videos are hidden over the whole mix (VideoOnlyMix.swift).
                    if ContentPrefs.allowsExceptVideo(track) { out.append(track) }
                }
                return
            }
            for (_, v) in dict { collectPanelTracks(v, into: &out, seen: &seen) }
        } else if let arr = node as? [Any] {
            for v in arr { collectPanelTracks(v, into: &out, seen: &seen) }
        }
    }

    /// A watch queue's thumbnails sit one level shallower than a shelf's.
    private static func panelThumb(_ obj: Any?) -> String {
        guard let thumbs = (obj as? [String: Any])?["thumbnails"] as? [[String: Any]]
        else { return musicThumb(obj) }
        let raw = thumbs.last?["url"] as? String ?? ""
        if let r = raw.range(of: "=w[0-9]+-h[0-9]+", options: .regularExpression) {
            return raw.replacingCharacters(in: r, with: "=w544-h544")
        }
        return raw
    }

    private static func panelArtistId(_ obj: Any?) -> String? {
        guard let runs = (obj as? [String: Any])?["runs"] as? [[String: Any]] else { return nil }
        for run in runs {
            if let nav = run["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let id = browse["browseId"] as? String, id.hasPrefix("UC") {
                return id
            }
        }
        return nil
    }

    /// "3:47" as seconds; 0 when there is no length to read.
    private static func seconds(_ text: String) -> Double {
        let parts = text.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty else { return 0 }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    /// Every carousel shelf anywhere under this node, in order.
    private static func collectShelves(_ node: Any, into out: inout [HomeSection]) {
        if let dict = node as? [String: Any] {
            if let shelf = dict["musicCarouselShelfRenderer"] as? [String: Any] {
                let header = (shelf["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
                let contentsArr = shelf["contents"] as? [[String: Any]] ?? []
                let isSongs = contentsArr.first?["musicResponsiveListItemRenderer"] != nil
                let items = contentsArr.compactMap(parseHomeItem)
                if !items.isEmpty {
                    out.append(HomeSection(title: runsFirst(header?["title"]),
                                           items: items, isSongs: isSongs))
                }
                return
            }
            for (_, v) in dict { collectShelves(v, into: &out) }
        } else if let arr = node as? [Any] {
            for v in arr { collectShelves(v, into: &out) }
        }
    }

    // MARK: - Artist

    /// Artists-only search filter.
    private static let artistsFilter = "EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D"
    private static var artistIdCache: [String: String] = [:]

    /// Resolve an artist's channel id from their name — the fallback for rows
 /// that carry no browseId (mirrors the resolveArtistIdMap).
    static func resolveArtistId(name: String) async -> String? {
        let key = name.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        if let hit = artistIdCache[key] { return hit }

        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = [
            "context": ["client": client],
            "query": key,
            "params": artistsFilter,
        ]
        guard let json = await post(musicSearch, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body)
        else { return nil }

        var found: String?
        collectFirstArtist(json, name: key, into: &found)
        if let found { artistIdCache[key] = found }
        return found
    }

    private static func collectFirstArtist(_ node: Any, name: String, into found: inout String?) {
        guard found == nil else { return }
        if let dict = node as? [String: Any] {
            if let r = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                let nav = r["navigationEndpoint"] as? [String: Any]
                if let id = (nav?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
                   id.hasPrefix("UC") {
                    let cols = r["flexColumns"] as? [[String: Any]] ?? []
                    let title = flexText(cols, 0)
 // Prefer an exact name match.
                    if title.compare(name, options: .caseInsensitive) == .orderedSame {
                        found = id
                    } else if found == nil {
                        found = id
                    }
                }
                return
            }
            for (_, v) in dict { collectFirstArtist(v, name: name, into: &found) }
        } else if let arr = node as? [Any] {
            for v in arr { collectFirstArtist(v, name: name, into: &found) }
        }
    }

    /// An artist channel page: header + the shelves below it.
    static func artist(browseId: String) async -> ArtistPage? {
        guard browseId.hasPrefix("UC") else { return nil }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client], "browseId": browseId]
        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return nil }

        let header = json["header"] as? [String: Any]
        let immersive = header?["musicImmersiveHeaderRenderer"] as? [String: Any]
        let visual = header?["musicVisualHeaderRenderer"] as? [String: Any]
        let plain = header?["musicHeaderRenderer"] as? [String: Any]

        let name = [immersive, visual, plain].compactMap { $0 }
            .map { runsFirst($0["title"]) }.first(where: { !$0.isEmpty }) ?? ""
        guard !name.isEmpty else { return nil }

        var thumb = musicThumb(immersive?["thumbnail"])
        if thumb.isEmpty { thumb = musicThumb(visual?["foregroundThumbnail"]) }

        // Subscriber count lives in one of three renderers depending on the variant.
        var subscribers = ""
        if let btn = (immersive?["subscriptionButton2"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any] {
            subscribers = runsFirst(btn["subscriberCountWithSubscribeText"])
        }
        if subscribers.isEmpty,
           let btn = (immersive?["subscriptionButton"] as? [String: Any])?["subscribeButtonRenderer"] as? [String: Any] {
            subscribers = runsFirst(btn["longSubscriberCountText"])
            if subscribers.isEmpty { subscribers = runsFirst(btn["shortSubscriberCountText"]) }
        }

        // Whether we already follow, and the channel the subscribe call needs.
        var following = false
        var channelId: String?
        for key in ["subscriptionButton2", "subscriptionButton"] {
            guard let btn = (immersive?[key] as? [String: Any])?["subscribeButtonRenderer"]
                    as? [String: Any] else { continue }
            if let subscribed = btn["subscribed"] as? Bool { following = subscribed }
            if channelId == nil {
                channelId = (btn["channelId"] as? String)
                    ?? ((btn["serviceEndpoints"] as? [[String: Any]])?
                        .compactMap { ($0["subscribeEndpoint"] as? [String: Any])?["channelIds"] as? [String] }
                        .first?.first)
            }
            if channelId != nil { break }
        }

        // The header's Shuffle and Radio buttons: each starts a mix of the artist.
        func headerMix(_ key: String) -> String? {
            let nav = ((immersive?[key] as? [String: Any])?["buttonRenderer"] as? [String: Any])?["navigationEndpoint"]
                as? [String: Any]
            return ((nav?["watchEndpoint"] ?? nav?["watchPlaylistEndpoint"]) as? [String: Any])?["playlistId"] as? String
        }

        // Shelves: musicShelfRenderer = song list, musicCarouselShelfRenderer = cards.
        var sections: [ArtistSection] = []
        var about = ""
        if let contents = json["contents"] as? [String: Any],
           let browse = contents["singleColumnBrowseResultsRenderer"] as? [String: Any],
           let tabs = browse["tabs"] as? [[String: Any]],
           let tab = tabs.first?["tabRenderer"] as? [String: Any],
           let tabContent = tab["content"] as? [String: Any],
           let list = tabContent["sectionListRenderer"] as? [String: Any],
           let items = list["contents"] as? [[String: Any]] {
            for section in items {
                if let shelf = section["musicShelfRenderer"] as? [String: Any] {
                    var tracks: [Track] = []
                    var seen = Set<String>()
                    collectTracks(shelf, into: &tracks, seen: &seen)
                    if !tracks.isEmpty {
                        // All of them: the title's link, else the button under the list.
                        let titleLink = ((shelf["title"] as? [String: Any])?["runs"] as? [[String: Any]])?
                            .first?["navigationEndpoint"] as? [String: Any]
                        let bottom = shelf["bottomEndpoint"] as? [String: Any]
                        let more = (titleLink?["browseEndpoint"] ?? bottom?["browseEndpoint"]) as? [String: Any]
                        sections.append(ArtistSection(title: runsFirst(shelf["title"]), songs: tracks, cards: [],
                                                      moreBrowseId: more?["browseId"] as? String,
                                                      moreParams: more?["params"] as? String))
                    }
                } else if let shelf = section["musicCarouselShelfRenderer"] as? [String: Any] {
                    let head = (shelf["header"] as? [String: Any])?["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any]
                    let cards = (shelf["contents"] as? [[String: Any]] ?? []).compactMap { raw in
                        artistVideoCard(raw, pageName: name) ?? parseHomeItem(raw)
                    }
                    let button = (head?["moreContentButton"] as? [String: Any])?["buttonRenderer"] as? [String: Any]
                    let more = (button?["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
                    if !cards.isEmpty {
                        sections.append(ArtistSection(title: runsFirst(head?["title"]), songs: [], cards: cards,
                                                      moreBrowseId: more?["browseId"] as? String,
                                                      moreParams: more?["params"] as? String))
                    }
                } else if let shelf = section["musicDescriptionShelfRenderer"] as? [String: Any], about.isEmpty {
                    about = runsJoined(shelf["description"])
                }
            }
        }
        if about.isEmpty { about = runsJoined(immersive?["description"]) }

        // Signed in, a music video's row on the artist's own page can carry its
        // length or "Played" where the artist goes, or nothing: those are the
        // page's artist, not "Played".
        let ownId = channelId ?? browseId
        sections = sections.map { section in
            guard !section.songs.isEmpty else { return section }
            let songs = section.songs.map { song -> Track in
                let artist = song.artist.trimmingCharacters(in: .whitespaces)
                guard artist.isEmpty || ArtistNames.isRowLabel(artist) else { return song }
                return Track(videoId: song.videoId, title: song.title, artist: name, thumbnail: song.thumbnail,
                             duration: song.duration, artistId: song.artistId ?? ownId, explicit: song.explicit,
                             video: song.video, videoType: song.videoType, setVideoId: song.setVideoId)
            }
            return ArtistSection(title: section.title, songs: songs, cards: section.cards,
                                 moreBrowseId: section.moreBrowseId, moreParams: section.moreParams)
        }

        return ArtistPage(name: name, thumbnail: thumb, subscribers: subscribers,
                          sections: sections, following: following,
                          channelId: channelId ?? browseId,
                          monthly: runsFirst(immersive?["monthlyListenerCount"]),
                          about: about,
                          shufflePlaylistId: headerMix("playButton"),
                          radioPlaylistId: headerMix("startRadioButton"))
    }

    /// A music video on an artist's page, with who made it and its length.
    ///
    /// Signed in, YouTube sends an artist's Videos row as episode cards: they
    /// open an episode page and play from the button on the picture, and their
    /// line reads "Played • Arijit Singh" or "4 min 53 sec • Ankit Tiwari", so
    /// the first piece is not who made it. The maker is the name linking to a
    /// channel (ArtistNames.cardMaker), else the page's own artist. Nil for any
    /// card that is not a video.
    private static func artistVideoCard(_ raw: [String: Any], pageName: String) -> HomeItem? {
        guard let r = raw["musicTwoRowItemRenderer"] as? [String: Any] else { return nil }
        let nav = r["navigationEndpoint"] as? [String: Any]
        let watched = (nav?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
        let browse = nav?["browseEndpoint"] as? [String: Any]
        let isEpisode = (browse?["browseId"] as? String)?.hasPrefix("MPED") == true
            || deepString(browse as Any, key: "pageType") == "MUSIC_PAGE_TYPE_NON_MUSIC_AUDIO_TRACK_PAGE"
        guard let videoId = watched ?? (isEpisode ? overlayVideoId(r["thumbnailOverlay"]) : nil),
              !videoId.isEmpty else { return nil }
        let title = runsFirst(r["title"])
        guard !title.isEmpty else { return nil }
        let runs = ((r["subtitle"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []).map { run in
            let id = ((run["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
            return ArtistNames.Run(text: run["text"] as? String ?? "", isChannel: id?.hasPrefix("UC") == true)
        }
        let seconds = runs.lazy.compactMap { ArtistNames.spelledLengthSeconds($0.text) }.first ?? 0
        return HomeItem(title: title, subtitle: ArtistNames.cardMaker(runs) ?? pageName,
                        thumbnail: musicThumb(r["thumbnailRenderer"]), videoId: videoId,
                        browseId: nil, isCircular: false, duration: Double(seconds))
    }

    // MARK: - Moods & genres

    /// Whether browsing carries the account — the "More content" switch on the
    /// account panel, on unless turned off. Android sends the account on every
    /// browse while it is on; here Home did and the mood pages and shelves did
    /// not, which is why those came back for the country and not the person.
    static var browseLogin: Bool {
        UserDefaults.standard.object(forKey: "useLoginForBrowse") as? Bool ?? true
    }

    /// The Home feed's mood chips, kept from the last Home answer so a mood
    /// page can ask for its own without loading Home again.
    static var knownChips: [HomeChip] = []

    /// The shelves YouTube Music puts together for a mood for this account —
    /// "Your Relax mix", songs liked in that mood, the lot. These are the Home
    /// feed filtered by its chip, which is the one place YouTube's own
    /// personalisation reaches a mood; the mood page's grid is editorial, the
    /// same for everybody in the country.
    static func moodShelves(for moodTitle: String) async -> [HomeSection] {
        if knownChips.isEmpty { _ = await home() }
        let wanted = chipName(for: moodTitle)
        guard let chip = knownChips.first(where: { $0.title.lowercased() == wanted }),
              let params = chip.params
        else { return [] }
        return await home(params: params).sections.filter { !$0.items.isEmpty }
    }

    /// The Home chip a mood tile answers to. Most share a name; two do not.
    private static func chipName(for moodTitle: String) -> String {
        switch moodTitle.lowercased() {
        case "chill": "relax"
        case "energy boosters": "energize"
        default: moodTitle.lowercased()
        }
    }

    /// The "Moods & moments" / "Genres" tiles from FEmusic_moods_and_genres.
    static func moods() async -> [MoodItem] {
        let visitor = await visitorData()
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client], "browseId": "FEmusic_moods_and_genres"]
        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: browseLogin)
        else { return [] }
        guard
            let contents = json["contents"] as? [String: Any],
            let browse = contents["singleColumnBrowseResultsRenderer"] as? [String: Any],
            let tabs = browse["tabs"] as? [[String: Any]],
            let tab = tabs.first?["tabRenderer"] as? [String: Any],
            let tabContent = tab["content"] as? [String: Any],
            let sectionList = tabContent["sectionListRenderer"] as? [String: Any],
            let sections = sectionList["contents"] as? [[String: Any]]
        else { return [] }

        var out: [MoodItem] = []
        for (at, section) in sections.enumerated() {
            let grid = section["gridRenderer"] as? [String: Any]
            let items = grid?["items"] as? [[String: Any]] ?? []
            // The page is two grids: moods and moments first, genres second.
            // The heading says which, and the order is the fallback when the
            // heading is in a language this does not read.
            let heading = runsFirst((grid?["header"] as? [String: Any])?["gridHeaderRenderer"]
                .flatMap { ($0 as? [String: Any])?["title"] }).lowercased()
            let isGenre = heading.contains("genre") || (heading.isEmpty && at > 0)
            for item in items {
                guard let b = item["musicNavigationButtonRenderer"] as? [String: Any] else { continue }
                let title = runsFirst(b["buttonText"])
                guard !title.isEmpty else { continue }
                let color = ((b["solid"] as? [String: Any])?["leftStripeColor"] as? NSNumber)?.uintValue ?? 0xFF29_2929
                let click = (b["clickCommand"] as? [String: Any])?["browseEndpoint"] as? [String: Any]
                out.append(MoodItem(title: title, colorARGB: color,
                                    browseId: click?["browseId"] as? String,
                                    params: click?["params"] as? String,
                                    isGenre: isGenre))
            }
        }
        return out
    }

    /// Playlists inside a mood/genre category.
    static func moodPlaylists(browseId: String, params: String?) async -> [HomeItem] {
        await shelfPage(browseId: browseId, params: params).items
    }

    /// One page of a shelf, and the token for the next one.
    ///
    /// A shelf opened from Home can be hundreds of items long and arrives a page
    /// at a time. Asking once and showing what came back is how a list of three
    /// hundred songs silently becomes a list of twenty.
    static func shelfPage(
        browseId: String,
        params: String?,
        continuation: String? = nil,
    ) async -> (items: [HomeItem], next: String?) {
        guard !browseId.isEmpty else { return ([], nil) }
        let visitor = await visitorData()
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        var body: [String: Any] = ["context": ["client": client], "browseId": browseId]
        if let params { body["params"] = params }
        if let continuation { body["continuation"] = continuation }
        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: browseLogin)
        else { return ([], nil) }
        var out: [HomeItem] = []
        var seen = Set<String>()
        collectCards(json, into: &out, seen: &seen)
        return (out, anyContinuation(json))
    }

    /// The first continuation token anywhere in a response.
    ///
    /// Which renderer carries it depends on what the shelf holds — a grid, a
    /// list of songs, a carousel — so this looks for the token rather than for
    /// the renderer that should have it.
    private static func anyContinuation(_ node: Any) -> String? {
        if let dict = node as? [String: Any] {
            if let found = nextContinuation(dict) { return found }
            for value in dict.values {
                if let found = anyContinuation(value) { return found }
            }
        } else if let list = node as? [Any] {
            for value in list {
                if let found = anyContinuation(value) { return found }
            }
        }
        return nil
    }

    private static func parseHomeItem(_ item: [String: Any]) -> HomeItem? {
        // Playlist / album / artist card.
        if let r = item["musicTwoRowItemRenderer"] as? [String: Any] {
            let title = runsFirst(r["title"])
            guard !title.isEmpty else { return nil }
            let nav = r["navigationEndpoint"] as? [String: Any]
            let videoId = (nav?["watchEndpoint"] as? [String: Any])?["videoId"] as? String
            var browseId = (nav?["browseEndpoint"] as? [String: Any])?["browseId"] as? String
            if browseId == nil, let pid = (nav?["watchPlaylistEndpoint"] as? [String: Any])?["playlistId"] as? String {
                browseId = "VL" + pid
            }
            return HomeItem(
                title: title,
                subtitle: runsJoined(r["subtitle"]),
                thumbnail: musicThumb(r["thumbnailRenderer"]),
                videoId: videoId,
                browseId: browseId,
                isCircular: browseId?.hasPrefix("UC") ?? false,
            )
        }
        // A direct song (quick picks).
        if let r = item["musicResponsiveListItemRenderer"] as? [String: Any] {
            let vid = (r["playlistItemData"] as? [String: Any])?["videoId"] as? String
                ?? overlayVideoId(r["overlay"])
            guard let v = vid, !v.isEmpty else { return nil }
            let cols = r["flexColumns"] as? [[String: Any]] ?? []
            return HomeItem(title: flexText(cols, 0), subtitle: flexArtist(cols),
                            thumbnail: musicThumb(r["thumbnail"]), videoId: v,
                            browseId: nil, isCircular: false,
                            duration: flexDuration(cols))
        }
        return nil
    }

    // MARK: - Playlist / album tracks

    /// All songs inside a playlist or album (`browseId` from a home card).
    static func playlist(browseId: String) async -> [Track] {
        guard !browseId.isEmpty else { return [] }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client], "browseId": browseId]
        // Signed in: the user's own playlists are private, so an unauthenticated
        // browse comes back as an empty shell ("Nothing to play here").
        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return [] }

        var out: [Track] = []
        var seen = Set<String>()
        collectTracks(json, into: &out, seen: &seen, keepVideos: true)
        // The service sends a playlist 100 songs at a time: each page ends with the key to the
        // next, until the last. Pages are followed to the end (up to 5,000 songs).
        var next = playlistNext(json)
        var pages = 1
        while let key = next, pages < 50, !Task.isCancelled {
            let page: [String: Any] = ["context": ["client": client], "continuation": key]
            guard let more = await post(musicBrowse, name: "67", version: remixVersion,
                                        userAgent: webUA, visitor: visitor, body: page, login: true)
            else { break }
            let before = out.count
            collectTracks(more, into: &out, seen: &seen, keepVideos: true)
            next = playlistNext(more)
            pages += 1
            if out.count == before && next == nil { break }
        }
        return out
    }

    /// The key to the next page of a playlist's own songs: it sits in the last row of the
    /// playlist's list (`continuationItemRenderer`), on the first page and on every page after.
    /// The page's section list carries a second key, which leads to suggested songs, not to
    /// more of the playlist, so it is left alone.
    private static func playlistNext(_ json: [String: Any]) -> String? {
        var rows: [Any]?
        if let shelf = firstNode(json, key: "musicPlaylistShelfRenderer") as? [String: Any] {
            rows = shelf["contents"] as? [Any]
        } else if let actions = json["onResponseReceivedActions"] as? [[String: Any]] {
            rows = actions.lazy.compactMap { ($0["appendContinuationItemsAction"] as? [String: Any])?["continuationItems"] as? [Any] }.first
        }
        guard let rows else { return nil }
        for row in rows.reversed() {
            guard let item = (row as? [String: Any])?["continuationItemRenderer"] as? [String: Any] else { continue }
            let endpoint = item["continuationEndpoint"] as? [String: Any]
            if let token = (endpoint?["continuationCommand"] as? [String: Any])?["token"] as? String { return token }
        }
        return nil
    }

    /// The first value stored under `key` anywhere below `node`.
    private static func firstNode(_ node: Any, key: String) -> Any? {
        if let dict = node as? [String: Any] {
            if let hit = dict[key] { return hit }
            for (_, v) in dict { if let hit = firstNode(v, key: key) { return hit } }
        } else if let arr = node as? [Any] {
            for v in arr { if let hit = firstNode(v, key: key) { return hit } }
        }
        return nil
    }

    /// Playlist/album responses vary in shape (single vs two column), so walk the
    /// whole tree and pull every song row, de-duping by videoId.
    /// First value found for `key` anywhere below `node`.
    private static func deepString(_ node: Any, key: String) -> String? {
        if let dict = node as? [String: Any] {
            if let hit = dict[key] as? String { return hit }
            for (_, v) in dict {
                if let hit = deepString(v, key: key) { return hit }
            }
        } else if let arr = node as? [Any] {
            for v in arr {
                if let hit = deepString(v, key: key) { return hit }
            }
        }
        return nil
    }

    /// Whether `needle` appears as any string value below `node`.
    private static func deepContains(_ node: Any?, _ needle: String) -> Bool {
        guard let node else { return false }
        if let text = node as? String { return text == needle }
        if let dict = node as? [String: Any] {
            return dict.values.contains { deepContains($0, needle) }
        }
        if let arr = node as? [Any] {
            return arr.contains { deepContains($0, needle) }
        }
        return false
    }

    /// `keepVideos`: a list the listener opens to see all of it (a playlist,
    /// their Liked songs) keeps its music videos with Hide video songs on. That
    /// setting is for search results and radio: a playlist of music videos said
    /// it had 14 songs and showed none. Hide explicit applies everywhere.
    private static func collectTracks(_ node: Any, into out: inout [Track], seen: inout Set<String>,
                                      keepVideos: Bool = false) {
        if let dict = node as? [String: Any] {
            if let r = dict["musicResponsiveListItemRenderer"] as? [String: Any] {
                let itemData = r["playlistItemData"] as? [String: Any]
                let vid = itemData?["videoId"] as? String ?? overlayVideoId(r["overlay"])
                if let v = vid, !v.isEmpty, seen.insert(v).inserted {
                    let cols = r["flexColumns"] as? [[String: Any]] ?? []
                    // Content filters need these: the explicit badge sits on the
                    // row, and musicVideoType is buried in the watch endpoint —
                    // ATV means the audio track, anything else a music video.
                    let explicit = deepContains(r["badges"], "MUSIC_EXPLICIT_BADGE")
                    let videoType = deepString(r, key: "musicVideoType")
                    let track = Track(videoId: v, title: flexText(cols, 0),
                                      artist: flexArtist(cols),
                                      thumbnail: musicThumb(r["thumbnail"]),
                                      duration: flexDuration(cols),
                                      artistId: flexArtistId(cols),
                                      explicit: explicit,
                                      video: videoType.map { $0 != "MUSIC_VIDEO_TYPE_ATV" },
                                      videoType: videoType,
                                      setVideoId: itemData?["playlistSetVideoId"] as? String)
                    // Every song list in the app is built here, so the Content
                    // filters only need applying at this one point.
                    if keepVideos ? ContentPrefs.allowsExceptVideo(track) : ContentPrefs.allows(track) {
                        out.append(track)
                    }
                }
                return
            }
            for (_, v) in dict { collectTracks(v, into: &out, seen: &seen, keepVideos: keepVideos) }
        } else if let arr = node as? [Any] {
            for v in arr { collectTracks(v, into: &out, seen: &seen, keepVideos: keepVideos) }
        }
    }

    // MARK: - Listening history (server side)

    /// One dated group of the account's YouTube Music history.
    struct HistorySection: Identifiable {
        var id: String { title }
        let title: String    // "Today", "Yesterday", "This week", … — YouTube's own labels
        let tracks: [Track]
    }

    /// The account's own play history, already grouped by date by YouTube.
 /// Browses `FEmusic_history`.
    static func musicHistory() async -> [HistorySection] {
        guard Auth.shared.isLoggedIn else { return [] }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client], "browseId": "FEmusic_history"]
        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return [] }

        var out: [HistorySection] = []
        var seen = Set<String>()
        collectHistory(json, into: &out, seen: &seen)
        return out.filter { !$0.tracks.isEmpty }
    }

    /// Each dated group arrives as its own `musicShelfRenderer` with a title.
    private static func collectHistory(_ node: Any, into out: inout [HistorySection],
                                       seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let shelf = dict["musicShelfRenderer"] as? [String: Any] {
                let title = runsJoined(shelf["title"])
                var tracks: [Track] = []
                // Deduping is per shelf, so the same song can legitimately show
                // up under both Today and Yesterday. Music videos stay with Hide
                // video songs on: this is the listener's own listening.
                var shelfSeen = Set<String>()
                collectTracks(shelf["contents"] as Any, into: &tracks, seen: &shelfSeen, keepVideos: true)
                if !title.isEmpty, !tracks.isEmpty, seen.insert(title).inserted {
                    out.append(HistorySection(title: title, tracks: tracks))
                }
                return
            }
            for (_, v) in dict { collectHistory(v, into: &out, seen: &seen) }
        } else if let arr = node as? [Any] {
            for v in arr { collectHistory(v, into: &out, seen: &seen) }
        }
    }

    // MARK: - Account (login validation)

    struct AccountInfo {
        let name: String
        let email: String?
        /// The channel's own picture, so the app can show who is signed in
        /// rather than a grey silhouette.
        let photo: String?
    }

    /// Signed-in account details via account_menu — also the login-validity check.
    static func accountInfo() async -> AccountInfo? {
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client]]
        guard let json = await post(musicAccount, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return nil }

        guard
            let actions = json["actions"] as? [[String: Any]],
            let popup = (actions.first?["openPopupAction"] as? [String: Any])?["popup"] as? [String: Any],
            let menu = popup["multiPageMenuRenderer"] as? [String: Any],
            let header = menu["header"] as? [String: Any],
            let account = header["activeAccountHeaderRenderer"] as? [String: Any]
        else { return nil }

        let name = runsFirst(account["accountName"])
        guard !name.isEmpty else { return nil }
        let email = runsFirst(account["email"])
        let photo = (
            (account["accountPhoto"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        )?.last?["url"] as? String
        return AccountInfo(name: name, email: email.isEmpty ? nil : email,
                           photo: (photo ?? "").isEmpty ? nil : photo)
    }

    /// One channel a Google account can act as. `id` is what signed-in
    /// requests are then made on behalf of.
    struct AccountChannel: Identifiable, Hashable {
        let id: String
        let name: String
        let handle: String?
        let photo: String?
        let isSelected: Bool
    }

    private static let webVersion = "2.20260213.00.00"
    private static let musicAccountsList = "https://music.youtube.com/youtubei/v1/account/accounts_list?prettyPrint=false"

    /// The channels of the signed-in Google account (InnerTube
    /// `account/accounts_list`, the list behind the web app's "Switch
    /// account"). Asked as the music site first, as it is the one the rest of
    /// the app talks to; some accounts are only answered in full by the main
    /// site, so an empty answer gets a second try as that.
    static func accountChannels() async -> [AccountChannel] {
        let music = await accountsList(clientName: "WEB_REMIX", number: "67", version: remixVersion)
        if !music.isEmpty { return music }
        return await accountsList(clientName: "WEB", number: "1", version: webVersion)
    }

    private static func accountsList(clientName: String, number: String, version: String) async -> [AccountChannel] {
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": clientName, "clientVersion": version,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = [
            "context": ["client": client],
            "requestType": "ACCOUNTS_LIST_REQUEST_TYPE_CHANNEL_SWITCHER",
            "callCircumstance": "SWITCHING_USERS_FULL",
        ]
        // Asked as the Google account itself: asked as one of its channels,
        // the answer can be only that channel.
        guard let json = await post(musicAccountsList, name: number, version: version,
                                    userAgent: webUA, visitor: visitor, body: body,
                                    login: true, asChannel: false)
        else { return [] }
        var found: [AccountChannel] = []
        collectChannels(json, into: &found)
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }
    }

    /// The answer nests its account rows at different depths depending on the
    /// client, so every `accountItem` anywhere in it is taken.
    private static func collectChannels(_ node: Any, into found: inout [AccountChannel]) {
        if let array = node as? [Any] {
            for element in array { collectChannels(element, into: &found) }
        } else if let object = node as? [String: Any] {
            let row = object["accountItem"] ?? object["accountItemRenderer"]
            if let item = row as? [String: Any] {
                if let channel = accountChannel(item) { found.append(channel) }
            } else {
                for value in object.values { collectChannels(value, into: &found) }
            }
        }
    }

    private static func accountChannel(_ item: [String: Any]) -> AccountChannel? {
        let name = runsJoined(item["accountName"])
        guard !name.isEmpty else { return nil }
        let endpoint = (item["serviceEndpoint"] as? [String: Any])?["selectActiveIdentityEndpoint"] as? [String: Any]
        let tokens = endpoint?["supportedTokens"] as? [[String: Any]] ?? []
        let syncToken = tokens.compactMap {
            ($0["datasyncIdToken"] as? [String: Any])?["datasyncIdToken"] as? String
        }.first
        let pageId = tokens.compactMap {
            ($0["pageIdToken"] as? [String: Any])?["pageId"] as? String
        }.first
        let syncId = syncToken?.components(separatedBy: "||").first ?? ""
        let id = syncId.isEmpty ? (pageId ?? "") : syncId
        guard !id.isEmpty else { return nil }
        var handle = runsJoined(item["channelHandle"])
        if handle.isEmpty { handle = runsJoined(item["accountByline"]) }
        let photo = (
            (item["accountPhoto"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        )?.last?["url"] as? String
        return AccountChannel(id: id, name: name,
                              handle: handle.isEmpty ? nil : handle,
                              photo: (photo ?? "").isEmpty ? nil : photo,
                              isSelected: item["isSelected"] as? Bool ?? false)
    }

    // MARK: - Like / library writes (signed-in)

    /// Like or un-like a song in the user's YouTube Music library.
    /// (InnerTube `like/like` + `like/removelike`, the same calls the web app makes.)
    @discardableResult
    static func rateSong(videoId: String, like: Bool) async -> Bool {
        guard Auth.shared.isLoggedIn, !videoId.isEmpty else { return false }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = [
            "context": ["client": client],
            "target": ["videoId": videoId],
        ]
        let endpoint = "https://music.youtube.com/youtubei/v1/like/"
            + (like ? "like" : "removelike") + "?prettyPrint=false"
        let json = await post(endpoint, name: "67", version: remixVersion,
                              userAgent: webUA, visitor: visitor, body: body, login: true)
        // A successful call echoes a responseContext; errors carry an "error" object.
        guard let json else { return false }
        return json["error"] == nil
    }

    /// Save a playlist or album to the user's YouTube Music library, or take it
    /// out — the heart beside Play. The same `like` call as a song's, aimed at the
    /// playlist; a browse id's "VL" is not part of the playlist's own id.
    @discardableResult
    static func ratePlaylist(browseId: String, like: Bool) async -> Bool {
        guard Auth.shared.isLoggedIn, !browseId.isEmpty else { return false }
        let playlistId = browseId.hasPrefix("VL") ? String(browseId.dropFirst(2)) : browseId
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = [
            "context": ["client": client],
            "target": ["playlistId": playlistId],
        ]
        let endpoint = "https://music.youtube.com/youtubei/v1/like/"
            + (like ? "like" : "removelike") + "?prettyPrint=false"
        let json = await post(endpoint, name: "67", version: remixVersion,
                              userAgent: webUA, visitor: visitor, body: body, login: true)
        guard let json else { return false }
        return json["error"] == nil
    }

    /// The user's Liked songs (the "LM" auto-playlist).
    static func likedSongs() async -> [Track] {
        guard Auth.shared.isLoggedIn else { return [] }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client], "browseId": "FEmusic_liked_videos"]
        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return [] }
        var out: [Track] = []
        var seen = Set<String>()
        collectTracks(json, into: &out, seen: &seen, keepVideos: true)
        return out
    }

    // MARK: - Playlist writes (signed-in)

    /// The user's own editable playlists (the ones an EDIT menu item marks).
    static func editablePlaylists() async -> [UserPlaylist] {
        guard Auth.shared.isLoggedIn else { return [] }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client], "browseId": "FEmusic_liked_playlists"]
        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return [] }

        var out: [UserPlaylist] = []
        var seen = Set<String>()
        collectEditablePlaylists(json, into: &out, seen: &seen)
        return out
    }

    private static func collectEditablePlaylists(_ node: Any, into out: inout [UserPlaylist],
                                                 seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let r = dict["musicTwoRowItemRenderer"] as? [String: Any] {
                let nav = r["navigationEndpoint"] as? [String: Any]
                let raw = (nav?["browseEndpoint"] as? [String: Any])?["browseId"] as? String ?? ""
                let id = raw.hasPrefix("VL") ? String(raw.dropFirst(2)) : raw
                // Only playlists the user can edit carry an EDIT menu entry.
                let editable = menuHasIcon(r["menu"], "EDIT")
                if editable, !id.isEmpty, id != "LM", id != "SE", seen.insert(id).inserted {
                    out.append(UserPlaylist(id: id, title: runsFirst(r["title"]),
                                            thumbnail: musicThumb(r["thumbnailRenderer"])))
                }
                return
            }
            for (_, v) in dict { collectEditablePlaylists(v, into: &out, seen: &seen) }
        } else if let arr = node as? [Any] {
            for v in arr { collectEditablePlaylists(v, into: &out, seen: &seen) }
        }
    }

    private static func menuHasIcon(_ menu: Any?, _ iconType: String) -> Bool {
        guard let m = (menu as? [String: Any])?["menuRenderer"] as? [String: Any],
              let items = m["items"] as? [[String: Any]] else { return false }
        for item in items {
            guard let nav = item["menuNavigationItemRenderer"] as? [String: Any],
                  let icon = nav["icon"] as? [String: Any] else { continue }
            if icon["iconType"] as? String == iconType { return true }
        }
        return false
    }

    /// Create a private playlist; returns its new playlistId.
    static func createPlaylist(title: String) async -> String? {
        guard Auth.shared.isLoggedIn, !title.isEmpty else { return nil }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = [
            "context": ["client": client],
            "title": title,
            "privacyStatus": "PRIVATE",
        ]
        let endpoint = "https://music.youtube.com/youtubei/v1/playlist/create?prettyPrint=false"
        guard let json = await post(endpoint, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return nil }
        return json["playlistId"] as? String
    }

    /// Add a song to a playlist (browse/edit_playlist, ACTION_ADD_VIDEO).
    @discardableResult
    static func addToPlaylist(playlistId: String, videoId: String) async -> Bool {
        guard Auth.shared.isLoggedIn, !playlistId.isEmpty, !videoId.isEmpty else { return false }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let id = barePlaylistId(playlistId)
        let body: [String: Any] = [
            "context": ["client": client],
            "playlistId": id,
            "actions": [["action": "ACTION_ADD_VIDEO", "addedVideoId": videoId]],
        ]
        let endpoint = "https://music.youtube.com/youtubei/v1/browse/edit_playlist?prettyPrint=false"
        guard let json = await post(endpoint, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return false }
        if let status = json["status"] as? String { return status == "STATUS_SUCCEEDED" }
        return json["error"] == nil
    }

    /// Add many songs in ONE request. `edit_playlist` takes an array of actions,
    /// so a 40-song queue is a single round trip instead of 40 — and the
    /// per-song version also re-fetched visitorData each time when it wasn't
    /// already cached, which is what left the Save button spinning for minutes.
    /// Returns how many were accepted.
    @discardableResult
    static func addToPlaylist(playlistId: String, videoIds: [String]) async -> Int {
        guard Auth.shared.isLoggedIn, !playlistId.isEmpty else { return 0 }
        let ids = videoIds.filter { !$0.isEmpty }
        guard !ids.isEmpty else { return 0 }

        var done = 0
        // Chunked: a very long queue in one body gets refused outright, and a
        // partial save beats an all-or-nothing failure.
        for start in stride(from: 0, to: ids.count, by: 50) {
            let chunk = Array(ids[start..<min(start + 50, ids.count)])
            let actions: [[String: Any]] = chunk.map {
                ["action": "ACTION_ADD_VIDEO", "addedVideoId": $0]
            }
            if await editPlaylist(playlistId: playlistId, actions: actions) {
                done += chunk.count
            }
        }
        return done
    }

    /// Remove a track. YouTube identifies a row inside a playlist by BOTH the
    /// video id and the row's own `setVideoId` — the same song can appear twice,
    /// so the video id alone is ambiguous.
    static func removeFromPlaylist(playlistId: String, videoId: String,
                                   setVideoId: String) async -> Bool {
        await editPlaylist(playlistId: playlistId, actions: [[
            "action": "ACTION_REMOVE_VIDEO",
            "removedVideoId": videoId,
            "setVideoId": setVideoId,
        ]])
    }

    /// Move a track. `movedSetVideoIdPredecessor` is the row it should land
    /// after; omitting it moves the track to the top.
    static func moveInPlaylist(playlistId: String, setVideoId: String,
                               afterSetVideoId: String?) async -> Bool {
        var action: [String: Any] = [
            "action": "ACTION_MOVE_VIDEO_BEFORE",
            "setVideoId": setVideoId,
        ]
        if let afterSetVideoId {
            action["movedSetVideoIdPredecessor"] = afterSetVideoId
        }
        return await editPlaylist(playlistId: playlistId, actions: [action])
    }

    static func renamePlaylist(playlistId: String, title: String) async -> Bool {
        await editPlaylist(playlistId: playlistId, actions: [[
            "action": "ACTION_SET_PLAYLIST_NAME",
            "playlistName": title,
        ]])
    }

    static func deletePlaylist(playlistId: String) async -> Bool {
        guard Auth.shared.isLoggedIn else { return false }
        let id = barePlaylistId(playlistId)
        guard !id.isEmpty else { return false }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client], "playlistId": id]
        let endpoint = "https://music.youtube.com/youtubei/v1/playlist/delete?prettyPrint=false"
        guard let json = await post(endpoint, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return false }
        if let status = json["status"] as? String { return status == "STATUS_SUCCEEDED" }
        return json["error"] == nil
    }

    /// A playlist id as the edit endpoint wants it — without the "VL" browse
    /// prefix that library rows carry.
    private static func barePlaylistId(_ id: String) -> String {
        id.hasPrefix("VL") ? String(id.dropFirst(2)) : id
    }

    /// One edit_playlist call. Every mutation above is the same request with a
    /// different action, so they share this.
    private static func editPlaylist(playlistId: String,
                                     actions: [[String: Any]]) async -> Bool {
        guard Auth.shared.isLoggedIn else { return false }
        let id = barePlaylistId(playlistId)
        guard !id.isEmpty, !actions.isEmpty else { return false }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = [
            "context": ["client": client],
            "playlistId": id,
            "actions": actions,
        ]
        let endpoint = "https://music.youtube.com/youtubei/v1/browse/edit_playlist?prettyPrint=false"
        guard let json = await post(endpoint, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return false }
        if let status = json["status"] as? String { return status == "STATUS_SUCCEEDED" }
        return json["error"] == nil
    }

    /// Follow or unfollow an artist on the signed-in account.
    static func setFollowing(_ following: Bool, channelId: String) async -> Bool {
        guard Auth.shared.isLoggedIn, !channelId.isEmpty else { return false }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = [
            "context": ["client": client],
            "channelIds": [channelId],
        ]
        let path = following ? "subscription/subscribe" : "subscription/unsubscribe"
        let endpoint = "https://music.youtube.com/youtubei/v1/\(path)?prettyPrint=false"
        guard let json = await post(endpoint, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return false }
        return json["error"] == nil
    }

    // MARK: - Library (signed-in)

    /// The user's saved/created playlists (FEmusic_liked_playlists grid).
    static func libraryPlaylists() async -> [HomeItem] {
        await library("FEmusic_liked_playlists")
    }

    /// Any library shelf: liked playlists / albums / subscribed artists.
    static func library(_ browseId: String) async -> [HomeItem] {
        guard Auth.shared.isLoggedIn else { return [] }
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        let body: [String: Any] = ["context": ["client": client], "browseId": browseId]
        guard let json = await post(musicBrowse, name: "67", version: remixVersion,
                                    userAgent: webUA, visitor: visitor, body: body, login: true)
        else { return [] }

        var out: [HomeItem] = []
        var seen = Set<String>()
        collectCards(json, into: &out, seen: &seen)
        return out
    }

    /// Walk the tree for playlist/album/artist cards (used by the library grids).
    private static func collectCards(_ node: Any, into out: inout [HomeItem], seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if dict["musicTwoRowItemRenderer"] != nil, let item = parseHomeItem(dict),
               let bid = item.browseId, seen.insert(bid).inserted {
                out.append(item)
                return
            }
            // Artists (and chart rows) come back as list items, not two-row
            // cards — without this the library artist pages parse as empty.
            if let r = dict["musicResponsiveListItemRenderer"] as? [String: Any],
               let item = parseListCard(r), let bid = item.browseId,
               seen.insert(bid).inserted {
                out.append(item)
                return
            }
            for (_, v) in dict { collectCards(v, into: &out, seen: &seen) }
        } else if let arr = node as? [Any] {
            for v in arr { collectCards(v, into: &out, seen: &seen) }
        }
    }

    /// A list-shaped card: name in the first column, "N subscribers" in the
    /// second, and the destination on the row's own navigation endpoint.
    private static func parseListCard(_ r: [String: Any]) -> HomeItem? {
        let nav = r["navigationEndpoint"] as? [String: Any]
        guard let browseId = (nav?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
              !browseId.isEmpty else { return nil }
        let cols = r["flexColumns"] as? [[String: Any]] ?? []
        let title = flexText(cols, 0)
        guard !title.isEmpty else { return nil }
        return HomeItem(title: title, subtitle: flexText(cols, 1),
                        thumbnail: musicThumb(r["thumbnail"]), videoId: nil,
                        browseId: browseId,
                        isCircular: browseId.hasPrefix("UC"))
    }

    // MARK: - Charts (what's trending on YouTube Music)

    /// The charts page for `country`: without one YouTube sends the Global
    /// charts whatever the region, so the country goes in the page's own
    /// choices (`formData`). A country without charts of its own (Nepal, for
    /// one) gets the Global ones. Browses `FEmusic_charts`.
    private static func chartsPage(country: String?) async -> [String: Any]? {
        var visitor = Auth.shared.visitorData
        if visitor == nil { visitor = await visitorData() }
        var client: [String: Any] = ["clientName": "WEB_REMIX", "clientVersion": remixVersion,
                                     "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        if let visitor { client["visitorData"] = visitor }
        var body: [String: Any] = ["context": ["client": client],
                                   "browseId": "FEmusic_charts",
                                   "params": "ggMGCgQIgAQ%3D"]
        if let code = country?.trimmingCharacters(in: .whitespaces), code.count == 2 {
            body["formData"] = ["selectedValues": [code.uppercased()]]
        }
        return await post(musicBrowse, name: "67", version: remixVersion,
                          userAgent: webUA, visitor: visitor, body: body,
                          login: Auth.shared.isLoggedIn)
    }

    /// The charts page: trending videos plus the top artists, for the person's
    /// country (the one chosen in Settings › Content, else the phone's region)
    /// instead of always the Global charts.
    static func charts() async -> (songs: [Track], artists: [HomeItem]) {
        guard let json = await chartsPage(country: festivalCountry()) else { return ([], []) }

        // Top-songs shelves are list rows; the video charts are two-row cards.
        var songs: [Track] = []
        var songSeen = Set<String>()
        collectTracks(json, into: &songs, seen: &songSeen)
        collectChartVideos(json, into: &songs, seen: &songSeen)

        var cards: [HomeItem] = []
        var cardSeen = Set<String>()
        collectCards(json, into: &cards, seen: &cardSeen)
        let artists = cards.filter { $0.browseId?.hasPrefix("UC") == true }

        // Signed out, the charts page returns ~40 artists but only a couple of
        // songs, which left the Trending rail looking artist-only. Top up from
        // the home feed's own trending shelves (Today's hits, Fresh tunes…).
        if songs.count < 6 {
            let feed = await home()
            for item in feed.sections.flatMap(\.items) {
                guard let vid = item.videoId, !vid.isEmpty, songSeen.insert(vid).inserted else { continue }
                songs.append(item.asTrack)
                if songs.count >= 12 { break }
            }
        }

        return (songs, artists)
    }

    /// "Trending 20 <country>" for Home, from that country's charts: the list
    /// YouTube Music builds itself (its id starts OLAK5uy_; the others are
    /// music-video charts), as a shelf whose arrow opens the playlist. YouTube's
    /// own shelves go by where the connection comes from, and many phones are
    /// set to English (United States) wherever they are; this one follows the
    /// country chosen in Settings, else the phone's region. Nil where there is
    /// no such list, or too little of it is left after the filters.
    static func trendingHere() async -> HomeSection? {
        guard let country = festivalCountry(),
              let json = await chartsPage(country: country) else { return nil }
        var cards: [HomeItem] = []
        var seen = Set<String>()
        collectCards(json, into: &cards, seen: &seen)
        func playlistId(_ item: HomeItem) -> String? {
            guard let bid = item.browseId else { return nil }
            let id = bid.hasPrefix("VL") ? String(bid.dropFirst(2)) : bid
            return id.hasPrefix("OLAK5uy_") ? id : nil
        }
        let lists = cards.filter { playlistId($0) != nil }
        // The page is read in no fixed order, so the one called Trending wins
        // when there is more than one.
        guard let chart = lists.first(where: { $0.title.localizedCaseInsensitiveContains("trending") }) ?? lists.first,
              let id = playlistId(chart) else { return nil }
        let fetched = ContentPrefs.filtered(await playlist(browseId: "VL" + id))
        // The blocked list lives on the main actor.
        let allowed = await MainActor.run { fetched.withoutBlockedArtists() }
        var unique = Set<String>()
        let songs = allowed.filter { !$0.videoId.isEmpty && unique.insert($0.videoId).inserted }
        guard songs.count >= 4 else { return nil }
        return HomeSection(title: chart.title, items: songs.map(\.asHomeItem), isSongs: true,
                           browseId: "VL" + id)
    }

    /// Two-row chart cards that point at a video rather than a browse page.
    private static func collectChartVideos(_ node: Any, into out: inout [Track],
                                           seen: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if dict["musicTwoRowItemRenderer"] != nil, let item = parseHomeItem(dict),
               let vid = item.videoId, !vid.isEmpty, seen.insert(vid).inserted {
                out.append(item.asTrack)
                return
            }
            for (_, v) in dict { collectChartVideos(v, into: &out, seen: &seen) }
        } else if let arr = node as? [Any] {
            for v in arr { collectChartVideos(v, into: &out, seen: &seen) }
        }
    }

    // MARK: - Parsing helpers

    /// First run's text (or simpleText) of a `{runs:[…]}` / `{simpleText:…}` node.
    private static func runsFirst(_ obj: Any?) -> String {
        guard let o = obj as? [String: Any] else { return "" }
        if let runs = o["runs"] as? [[String: Any]], let f = runs.first?["text"] as? String { return f }
        return o["simpleText"] as? String ?? ""
    }

    /// All runs joined (e.g. "Album • 2024" or "Artist • 1.2M plays").
    private static func runsJoined(_ obj: Any?) -> String {
        guard let o = obj as? [String: Any], let runs = o["runs"] as? [[String: Any]] else {
            return runsFirst(obj)
        }
        return runs.compactMap { $0["text"] as? String }.joined()
    }

    private static func flexText(_ cols: [[String: Any]], _ i: Int) -> String {
        guard cols.indices.contains(i),
              let r = cols[i]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any],
              let text = r["text"] as? [String: Any] else { return "" }
        if let runs = text["runs"] as? [[String: Any]], let f = runs.first?["text"] as? String { return f }
        return text["simpleText"] as? String ?? ""
    }

    /// The artist from the secondary line.
    ///
    /// That line is usually "Artist • Album • m:ss", but a row that YouTube marks
    /// with its kind reads "Song • Artist • Album" — and taking the first segment
    /// then made the artist of half the catalogue "Song". It showed on the player,
    /// went out in scrobbles, and went into the search that looks for the song's
    /// video, which is why so few videos were ever found.
    ///
    /// So the artist is taken from the run that links to an artist's channel,
    /// which is the one thing only an artist has. The first real segment is kept
    /// as the fallback, for rows whose artist carries no link.
    private static func flexArtist(_ cols: [[String: Any]]) -> String {
        guard cols.indices.contains(1),
              let r = cols[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any],
              let text = r["text"] as? [String: Any],
              let runs = text["runs"] as? [[String: Any]] else { return "" }
        for run in runs {
            guard let nav = run["navigationEndpoint"] as? [String: Any],
                  let browse = nav["browseEndpoint"] as? [String: Any],
                  let id = browse["browseId"] as? String, id.hasPrefix("UC"),
                  let name = run["text"] as? String,
                  !name.trimmingCharacters(in: .whitespaces).isEmpty
            else { continue }
            return name.trimmingCharacters(in: .whitespaces)
        }
        // Never a length or "Played", which a signed-in video row can start with:
        // an artist's See all list read those as the artist (ArtistNames.swift).
        for run in runs {
            let t = (run["text"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            if !t.isEmpty && t != "•" && !ArtistNames.isRowLabel(t) { return t }
        }
        return ""
    }

    /// The length on a row's secondary line, when it carries one: "4:32" at the
    /// end of "Artist • Album • 4:32". Search rows used to arrive with no length
    /// at all, which left the Video design unable to tell the song's own video
    /// from a different cut of it.
    private static func flexDuration(_ cols: [[String: Any]]) -> Double {
        guard cols.indices.contains(1),
              let r = cols[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any],
              let text = r["text"] as? [String: Any],
              let runs = text["runs"] as? [[String: Any]] else { return 0 }
        for run in runs.reversed() {
            let t = (run["text"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            let parts = t.split(separator: ":")
            guard parts.count == 2 || parts.count == 3,
                  parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
                  let seconds = parts.compactMap({ Double($0) }).reduce(0, { $0 * 60 + $1 }) as Double?
            else { continue }
            return seconds
        }
        return 0
    }

    /// The artist's channel id from the secondary line's runs (UC…).
    private static func flexArtistId(_ cols: [[String: Any]]) -> String? {
        guard cols.indices.contains(1),
              let r = cols[1]["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any],
              let text = r["text"] as? [String: Any],
              let runs = text["runs"] as? [[String: Any]] else { return nil }
        for run in runs {
            if let nav = run["navigationEndpoint"] as? [String: Any],
               let browse = nav["browseEndpoint"] as? [String: Any],
               let id = browse["browseId"] as? String, id.hasPrefix("UC") {
                return id
            }
        }
        return nil
    }

    private static func overlayVideoId(_ overlay: Any?) -> String? {
        guard
            let o = overlay as? [String: Any],
            let mo = o["musicItemThumbnailOverlayRenderer"] as? [String: Any],
            let c = mo["content"] as? [String: Any],
            let btn = c["musicPlayButtonRenderer"] as? [String: Any],
            let nav = btn["playNavigationEndpoint"] as? [String: Any],
            let watch = nav["watchEndpoint"] as? [String: Any]
        else { return nil }
        return watch["videoId"] as? String
    }

    private static func musicThumb(_ obj: Any?) -> String {
        guard
            let mtr = (obj as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any],
            let t = mtr["thumbnail"] as? [String: Any],
            let thumbs = t["thumbnails"] as? [[String: Any]]
        else { return "" }
        let raw = thumbs.last?["url"] as? String ?? ""
        // A middling canonical size: `RemoteImage` rewrites this per use, and
        // anything that doesn't pass a size gets something sane rather than the
        // 720² we used to request for every 48pt row.
        if let r = raw.range(of: "=w[0-9]+-h[0-9]+", options: .regularExpression) {
            return raw.replacingCharacters(in: r, with: "=w544-h544")
        }
        return raw
    }

    // MARK: - InnerTube POST

    /// `asChannel: false` asks as the Google account itself rather than as the
    /// channel in use — only the channel list wants that. `site` is the page the
    /// request says it comes from: YouTube Music, unless it is everyday YouTube's.
    private static func post(_ endpoint: String, name: String, version: String,
                             userAgent: String, visitor: String?, body: [String: Any],
                             login: Bool = false, asChannel: Bool = true,
                             site: String = "https://music.youtube.com") async -> [String: Any]? {
        var body = body
        // Signed-in requests from the two web clients are made on behalf of
        // the channel in use. A Google account with several channels is
        // otherwise always answered as its default one, whichever was picked.
        if login, asChannel, name == "67" || name == "1", let channel = Auth.shared.channelId,
           var context = body["context"] as? [String: Any] {
            var user = context["user"] as? [String: Any] ?? [:]
            user["onBehalfOfUser"] = channel
            context["user"] = user
            body["context"] = context
        }
        guard let url = URL(string: endpoint),
              let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = payload
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(name, forHTTPHeaderField: "X-Youtube-Client-Name")
        req.setValue(version, forHTTPHeaderField: "X-Youtube-Client-Version")
        req.setValue(site, forHTTPHeaderField: "Origin")
        req.setValue(site + "/", forHTTPHeaderField: "Referer")
        if let visitor { req.setValue(visitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        // Signed-in requests (library, personalized home) carry the cookie + SAPISIDHASH.
        if login {
            for (key, value) in Auth.shared.headers() { req.setValue(value, forHTTPHeaderField: key) }
        }
        let data: Data
        do {
            data = try await currentSession.data(for: req).0
        } catch {
            let e = error as NSError
            VideoArtLog.note("request \(url.lastPathComponent) as \(name) failed: \(e.domain) \(e.code)")
            return nil
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json
    }

    // MARK: - visitorData (music.youtube.com/sw.js_data)

    private static func visitorData() async -> String? {
        let kept = visitorLock.withLock { () -> String? in
            guard let cachedVisitor, let at = visitorFetchedAt,
                  Date().timeIntervalSince(at) < visitorMaxAge else { return nil }
            return cachedVisitor
        }
        if let kept { return kept }
        guard let url = URL(string: "https://music.youtube.com/sw.js_data") else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie")
        guard let (data, _) = try? await currentSession.data(for: req), data.count > 5 else {
            // Not to be left without one: the old id is better than none.
            return visitorLock.withLock { cachedVisitor }
        }
        let jsonData = data.subdata(in: 5..<data.count)   // strip ")]}'\n"
        guard
            let arr = try? JSONSerialization.jsonObject(with: jsonData) as? [Any],
            let a0 = arr.first as? [Any], a0.count > 2,
            let a2 = a0[2] as? [Any]
        else { return nil }
        for item in a2 {
            if let s = item as? String, s.count >= 3, s.hasPrefix("Cg") {
                let third = s[s.index(s.startIndex, offsetBy: 2)]
                if third == "t" || third == "s" {
                    visitorLock.withLock {
                        cachedVisitor = s
                        visitorFetchedAt = Date()
                    }
                    return s
                }
            }
        }
        return nil
    }
}
