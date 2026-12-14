import Foundation
import Combine

/// Songs you've played, kept on disk automatically — the equivalent of
/// ExoPlayer's SimpleCache.
///
/// AVPlayer doesn't persist progressive streams itself, so we fetch the same
/// resolved URL in the background while it plays and keep the file under an
/// LRU size cap. Playback then prefers disk over the network, and it costs the
/// user nothing to manage: downloads are deliberate, this is automatic.
final class AudioCache: ObservableObject {
    static let shared = AudioCache()

 /// Whether songs are cached at all (the EnableSongCacheKey).
    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "enableSongCache") as? Bool ?? true
    }

 /// Cap in MB, matching the MaxSongCacheSize: -1 is unlimited,
    /// 0 disables, anything else is a megabyte figure. Default 1024, as on
    /// Android: 512 kept only about 120 songs with their covers, so a few days
    /// of listening pushed out the oldest. A size the listener chose is kept.
    var limitMB: Int {
        guard UserDefaults.standard.object(forKey: "songCacheLimitMB") != nil else { return 1024 }
        return UserDefaults.standard.integer(forKey: "songCacheLimitMB")
    }

    /// Byte cap, or nil when unlimited.
    var limitBytes: Int64? {
        limitMB < 0 ? nil : Int64(limitMB) * 1024 * 1024
    }

    @Published private(set) var tracks: [Track] = []
    /// Published so Settings can show it without walking the directory on every
    /// render — `sizeBytes` stats every file, which is far too slow for a body.
    @Published private(set) var sizeBytes: Int64 = 0

    private let dir: URL
    private let metaURL: URL
    private var lastUsed: [String: Date] = [:]
    /// Each kept song's real length, as the stream said when it was fetched.
    /// The file can't be asked: this audio format makes the player read about
    /// twice the true length, and a song played to that figure ran on in
    /// silence for as long again.
    private var lengths: [String: Double] = [:]
    private var inFlight: Set<String> = []

    private init() {
        dir = Self.home()
        metaURL = dir.appendingPathComponent("cache.json")
        load()
        refreshSize()
    }

    /// Where the songs live: Application Support, kept out of backups.
    ///
    /// They used to be in Library/Caches, which iOS empties on its own whenever
    /// the phone runs low on space — every song and the list of them at once,
    /// which is how a whole cache vanished overnight. Application Support is
    /// only ever emptied by the app itself, so the size cap is the one thing
    /// that lets a song go. It is still a cache, and can be large, so it stays
    /// out of iCloud and computer backups.
    private static func home() -> URL {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var home = support.appendingPathComponent("AudioCache", isDirectory: true)
        try? fm.createDirectory(at: home, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? home.setResourceValues(values)
        moveOldCache(into: home)
        return home
    }

    /// Once, after the update: the songs already kept in Library/Caches move
    /// across instead of being fetched again. A move on the same disk is only
    /// a rename. A file that will not move is left where it was, and the old
    /// folder goes only once it is empty.
    private static func moveOldCache(into home: URL) {
        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let old = caches.appendingPathComponent("AudioCache", isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(at: old, includingPropertiesForKeys: nil) else { return }
        for file in files {
            let dest = home.appendingPathComponent(file.lastPathComponent)
            if fm.fileExists(atPath: dest.path) {
                // Already moved by an earlier launch that was cut short.
                try? fm.removeItem(at: file)
            } else {
                try? fm.moveItem(at: file, to: dest)
            }
        }
        if (try? fm.contentsOfDirectory(atPath: old.path))?.isEmpty ?? false {
            try? fm.removeItem(at: old)
        }
    }

    // MARK: Lookup

    private func fileURL(for id: String) -> URL { dir.appendingPathComponent("\(id).m4a") }
    private func artFileURL(for id: String) -> URL { dir.appendingPathComponent("\(id).jpg") }
    private func lrcURL(for id: String) -> URL { dir.appendingPathComponent("\(id).lrc") }
    private func txtURL(for id: String) -> URL { dir.appendingPathComponent("\(id).txt") }

    /// Artwork for a song we know we've cached. The membership test is a
    /// dictionary lookup, so this is safe to ask from a row body — `isCached`
    /// stats the audio file, which is not.
    func cachedArtURL(for id: String) -> URL? {
        guard lastUsed[id] != nil else { return nil }
        return localArtURL(for: id)
    }

    /// Artwork kept beside a cached song, so a cached track still has a cover
    /// with no network. Downloads do the same; this is the automatic half.
    func localArtURL(for id: String) -> URL? {
        let u = artFileURL(for: id)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// Lyrics kept beside a cached song.
    func cachedLyrics(for id: String) -> LyricsResult? {
        if let lrc = try? String(contentsOf: lrcURL(for: id), encoding: .utf8), !lrc.isEmpty {
            return LyricsResult(lines: Lyrics.parseLRC(lrc), plain: nil, synced: true, raw: lrc)
        }
        if let plain = try? String(contentsOf: txtURL(for: id), encoding: .utf8), !plain.isEmpty {
            return LyricsResult(lines: [], plain: plain, synced: false, raw: nil)
        }
        return nil
    }

    /// Fetch the cover and lyrics for a song we've just cached. Best effort and
    /// detached — it must never hold up playback.
    private func enrich(_ track: Track) {
        let id = track.videoId
        Task.detached(priority: .background) { [weak self] in
            guard let self else { return }
            if self.localArtURL(for: id) == nil,
               let remote = track.artURL(size: 1080),
               let data = await ArtFetch.data(from: remote) {
                try? data.write(to: self.artFileURL(for: id))
            }
            guard self.cachedLyrics(for: id) == nil else { return }
            let candidates = await LyricsCache.shared.warm(
                videoId: id, title: track.title, artist: track.artist,
                duration: track.duration)
            guard let lyrics = Lyrics.best(candidates) else { return }
            if let lrc = lyrics.raw {
                try? lrc.write(to: self.lrcURL(for: id), atomically: true, encoding: .utf8)
            } else if let plain = lyrics.plain {
                try? plain.write(to: self.txtURL(for: id), atomically: true, encoding: .utf8)
            }
        }
    }

    /// A cached copy, if we have one. Touches its LRU stamp.
    func cachedURL(for id: String) -> URL? {
        let url = fileURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        lastUsed[id] = Date()
        save()
        return url
    }

    /// The real length of a kept song, when it was recorded.
    func duration(for id: String) -> Double? {
        guard let seconds = lengths[id], seconds > 0 else { return nil }
        return seconds
    }

    /// Records a kept song's real length, learned while it played from the network.
    func noteLength(_ seconds: Double, for id: String) {
        guard seconds > 0, seconds.isFinite, isCached(id), lengths[id] != seconds else { return }
        lengths[id] = seconds
        save()
    }

    func isCached(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: id).path)
    }

    // MARK: Filling

    /// Keep a copy of a song for next time.
    ///
    /// It fetches its own link rather than reusing the one being played. A
    /// stream link serves one connection and refuses every later one, so
    /// downloading from the link the player is using means two requests for a
    /// link that allows one — and the loser is usually the player, which is how
    /// a long recording ended up never starting at all.
    func cache(_ track: Track) {
        let id = track.videoId
        guard isEnabled, limitMB != 0 else { return }
        guard !id.isEmpty, !isCached(id), !inFlight.contains(id) else { return }
        // There is nothing to keep of a broadcast: no file, no end, and it will
        // never be the same twice.
        guard !YouTube.isLive(id) else { return }
        // Downloads already keep a permanent copy; don't duplicate it.
        guard Downloads.shared.localAudioURL(for: id) == nil else { return }
        inFlight.insert(id)
        let dest = fileURL(for: id)

        Task.detached(priority: .background) { [weak self] in
            // A moment first. A background download starting in the same breath
            // as playback is competition the listener can hear.
            try? await Task.sleep(nanoseconds: 5_000_000_000)

            guard let fresh = await YouTube.streamURL(for: id) else {
                _ = await MainActor.run { [weak self] in self?.inFlight.remove(id) }
                return
            }

            var req = URLRequest(url: fresh.url)
            req.setValue(YouTube.visionUA, forHTTPHeaderField: "User-Agent")

            var didStore = false
            if let (tmp, response) = try? await URLSession.shared.download(for: req),
               (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 {
                try? FileManager.default.removeItem(at: dest)
                didStore = (try? FileManager.default.moveItem(at: tmp, to: dest)) != nil
            }
            // Capture immutably: a `var` crossing into the main-actor closure is
            // an error under the Swift 6 language mode.
            let stored = didStore

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.inFlight.remove(id)
                guard stored else { return }
                self.lastUsed[id] = Date()
                if fresh.duration > 0 { self.lengths[id] = fresh.duration }
                self.tracks.removeAll { $0.videoId == id }
                self.tracks.insert(track, at: 0)
                self.enrich(track)
                self.save()
                self.evictIfNeeded()
                self.refreshSize()
            }
        }
    }

    // MARK: Housekeeping

    /// Walks the directory — call it off the main thread, then publish.
    private func measure() -> Int64 {
        (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]))?
            .reduce(Int64(0)) { total, url in
                total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            } ?? 0
    }

    /// Refresh the published size in the background.
    func refreshSize() {
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            let size = self.measure()
            await MainActor.run { self.sizeBytes = size }
        }
    }

    /// Drop the least-recently-played files until we're back under the cap.
    private func evictIfNeeded() {
        guard let cap = limitBytes, measure() > cap else { return }
        let order = tracks.sorted {
            (lastUsed[$0.videoId] ?? .distantPast) < (lastUsed[$1.videoId] ?? .distantPast)
        }
        for track in order {
            guard measure() > cap else { break }
            remove(track.videoId)
        }
    }

    func remove(_ id: String) {
        try? FileManager.default.removeItem(at: artFileURL(for: id))
        try? FileManager.default.removeItem(at: lrcURL(for: id))
        try? FileManager.default.removeItem(at: txtURL(for: id))
        try? FileManager.default.removeItem(at: fileURL(for: id))
        tracks.removeAll { $0.videoId == id }
        lastUsed[id] = nil
        lengths[id] = nil
        save()
    }

    func clear() {
        for track in tracks { try? FileManager.default.removeItem(at: fileURL(for: track.videoId)) }
        tracks = []
        lastUsed = [:]
        lengths = [:]
        save()
        sizeBytes = 0
    }

    // MARK: Persistence

    private struct Meta: Codable {
        let tracks: [Track]
        let lastUsed: [String: Date]
        /// Missing in caches written before lengths were kept.
        var lengths: [String: Double]?
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(Meta(tracks: tracks, lastUsed: lastUsed, lengths: lengths)) else { return }
        try? data.write(to: metaURL)
    }

    private func load() {
        guard let data = try? Data(contentsOf: metaURL),
              let meta = try? JSONDecoder().decode(Meta.self, from: data) else { return }
        lastUsed = meta.lastUsed
        lengths = meta.lengths ?? [:]
        // Only keep entries whose file is still there.
        tracks = meta.tracks.filter { isCached($0.videoId) }
    }
}
