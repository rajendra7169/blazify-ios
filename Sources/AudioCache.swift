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

    /// The songs kept, newest first — what the Cached list shows. A copy of the
    /// index for the screens; the index itself is `entries`, on `state`.
    @Published private(set) var tracks: [Track] = []
    /// Published so Settings can show it without walking the directory on every
    /// render — `sizeBytes` stats every file, which is far too slow for a body.
    @Published private(set) var sizeBytes: Int64 = 0

    private let dir: URL
    private let metaURL: URL

    /// The index and everything about it is read and changed only on this one
    /// queue, and cache.json is written only from it. The player asks for a
    /// kept copy from the main thread and from background work at the same
    /// time; two of those changing the index at once, each writing the file,
    /// could leave it torn, and a torn index used to empty the Cached list and
    /// strand every file it had named.
    private let state = DispatchQueue(label: "com.blazify.audiocache", qos: .utility)
    private var entries: [Track] = []
    private var lastUsed: [String: Date] = [:]
    /// Each kept song's real length, as the stream said when it was fetched.
    /// The file can't be asked: this audio format makes the player read about
    /// twice the true length, and a song played to that figure ran on in
    /// silence for as long again.
    private var lengths: [String: Double] = [:]
    private var inFlight: Set<String> = []
    /// A last-played stamp changed and the file has not been written since.
    private var savePending = false

    /// What a kept song is made of on disk: the audio, its cover, its words.
    private static let partExtensions: Set<String> = ["m4a", "jpg", "lrc", "txt"]

    private init() {
        dir = Self.home()
        metaURL = dir.appendingPathComponent("cache.json")
        // Nothing else can reach the index before init returns, so it is read
        // here without the queue, and the list is filled in at once.
        load()
        tracks = entries
        state.async { [weak self] in self?.tidy() }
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
        let known = state.sync { lastUsed[id] != nil }
        guard known else { return nil }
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
        state.async { [weak self] in
            guard let self, self.lastUsed[id] != nil else { return }
            self.lastUsed[id] = Date()
            self.scheduleSave()
        }
        return url
    }

    /// The real length of a kept song, when it was recorded.
    func duration(for id: String) -> Double? {
        let seconds = state.sync { lengths[id] }
        guard let seconds, seconds > 0 else { return nil }
        return seconds
    }

    /// Records a kept song's real length, learned while it played from the network.
    func noteLength(_ seconds: Double, for id: String) {
        guard seconds > 0, seconds.isFinite, isCached(id) else { return }
        state.async { [weak self] in
            guard let self, self.lastUsed[id] != nil, self.lengths[id] != seconds else { return }
            self.lengths[id] = seconds
            self.scheduleSave()
        }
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
        guard !id.isEmpty, !isCached(id) else { return }
        // There is nothing to keep of a broadcast: no file, no end, and it will
        // never be the same twice.
        guard !YouTube.isLive(id) else { return }
        // Downloads already keep a permanent copy; don't duplicate it.
        guard Downloads.shared.localAudioURL(for: id) == nil else { return }
        let claimed = state.sync { inFlight.insert(id).inserted }
        guard claimed else { return }
        let dest = fileURL(for: id)

        Task.detached(priority: .background) { [weak self] in
            // A moment first. A background download starting in the same breath
            // as playback is competition the listener can hear.
            try? await Task.sleep(nanoseconds: 5_000_000_000)

            guard let fresh = await YouTube.streamURL(for: id) else {
                self?.state.async { [weak self] in _ = self?.inFlight.remove(id) }
                return
            }

            var req = URLRequest(url: fresh.url)
            req.setValue(YouTube.visionUA, forHTTPHeaderField: "User-Agent")

            var fetched: URL?
            if let (tmp, response) = try? await URLSession.shared.download(for: req),
               (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 {
                fetched = tmp
            }
            // Capture immutably: a `var` crossing into another closure is an
            // error under the Swift 6 language mode.
            let downloaded = fetched
            let length = fresh.duration

            // The file is moved in and named in the index in one step on the
            // index's queue, so nothing ever sees a kept song the index does
            // not know — which the clean-up would take for a stray and delete.
            self?.state.async { [weak self] in
                guard let self else { return }
                self.inFlight.remove(id)
                guard let downloaded else { return }
                let fm = FileManager.default
                try? fm.removeItem(at: dest)
                guard (try? fm.moveItem(at: downloaded, to: dest)) != nil else {
                    try? fm.removeItem(at: downloaded)
                    return
                }
                self.lastUsed[id] = Date()
                if length > 0 { self.lengths[id] = length }
                self.entries.removeAll { $0.videoId == id }
                self.entries.insert(track, at: 0)
                self.saveNow()
                self.evictIfNeeded(keeping: id)
                self.publish()
                self.enrich(track)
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

    /// The size cap was changed in Settings: a lower one applies now, not on
    /// the next song kept.
    func enforceLimit() {
        state.async { [weak self] in
            guard let self else { return }
            self.evictIfNeeded(keeping: nil)
            self.refreshSize()
        }
    }

    /// One kept song's files on disk, grouped by its id.
    private struct Group {
        var files: [URL] = []
        var bytes: Int64 = 0
        var modified = Date.distantPast
    }

    /// Every song's files as they are on disk, whatever the index says. Only
    /// the parts a kept song is made of; the index file and anything else is
    /// left out. On `state`.
    private func groupsOnDisk() -> [String: Group] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: keys) else { return [:] }
        var groups: [String: Group] = [:]
        for file in files where Self.partExtensions.contains(file.pathExtension.lowercased()) {
            let id = file.deletingPathExtension().lastPathComponent
            guard !id.isEmpty else { continue }
            let values = try? file.resourceValues(forKeys: Set(keys))
            var group = groups[id] ?? Group()
            group.files.append(file)
            group.bytes += Int64(values?.fileSize ?? 0)
            if let date = values?.contentModificationDate, date > group.modified { group.modified = date }
            groups[id] = group
        }
        return groups
    }

    /// Drop the least recently played songs until the cache is back under the
    /// cap. On `state`.
    ///
    /// It goes by what is on disk, not by the index: a file the index had lost
    /// track of used to count towards the cap while nothing could ever remove
    /// it, and once such files filled the cap every song kept afterwards
    /// cleared out the whole cache, itself included. Files the index does not
    /// know go first, then songs by when they were last played. The song just
    /// kept is never the one to go.
    private func evictIfNeeded(keeping keep: String?) {
        guard let cap = limitBytes else { return }
        let groups = groupsOnDisk()
        var total = groups.values.reduce(Int64(0)) { $0 + $1.bytes }
        guard total > cap else { return }
        func rank(_ id: String) -> (Int, Date) {
            guard let used = lastUsed[id] else { return (0, groups[id]?.modified ?? .distantPast) }
            return (1, used)
        }
        let order = groups.keys.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            return ra.0 != rb.0 ? ra.0 < rb.0 : ra.1 < rb.1
        }
        var dropped = 0
        for id in order {
            guard total > cap else { break }
            guard id != keep, let group = groups[id] else { continue }
            for file in group.files { try? FileManager.default.removeItem(at: file) }
            total -= group.bytes
            forget(id)
            dropped += 1
        }
        guard dropped > 0 else { return }
        saveNow()
        publish()
    }

    /// At launch: the index and the folder are made to agree. A file no entry
    /// names is deleted, and an entry whose song is gone is dropped, so neither
    /// can take up room or show in the Cached list. On `state`.
    private func tidy() {
        let groups = groupsOnDisk()
        let named = Set(entries.map(\.videoId))
        var changed = false
        for (id, group) in groups where !named.contains(id) {
            for file in group.files { try? FileManager.default.removeItem(at: file) }
        }
        for track in entries where !isCached(track.videoId) {
            removeFiles(track.videoId)
            forget(track.videoId)
            changed = true
        }
        if changed { saveNow() }
        evictIfNeeded(keeping: nil)
        publish()
        refreshSize()
    }

    func remove(_ id: String) {
        state.sync {
            removeFiles(id)
            forget(id)
            saveNow()
            publish()
        }
    }

    /// Empties the cache: every kept file goes, and the index with it, in one
    /// step — it used to remove only the audio, and the covers and words left
    /// behind were never cleared again.
    func clear() {
        state.sync {
            let fm = FileManager.default
            if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for file in files where file.lastPathComponent != metaURL.lastPathComponent {
                    try? fm.removeItem(at: file)
                }
            }
            entries = []
            lastUsed = [:]
            lengths = [:]
            saveNow()
            publish()
        }
        sizeBytes = 0
        refreshSize()
    }

    /// On `state`.
    private func removeFiles(_ id: String) {
        let fm = FileManager.default
        try? fm.removeItem(at: artFileURL(for: id))
        try? fm.removeItem(at: lrcURL(for: id))
        try? fm.removeItem(at: txtURL(for: id))
        try? fm.removeItem(at: fileURL(for: id))
    }

    /// On `state`.
    private func forget(_ id: String) {
        entries.removeAll { $0.videoId == id }
        lastUsed[id] = nil
        lengths[id] = nil
    }

    /// Hands the screens a copy of the list. On `state`.
    private func publish() {
        let snapshot = entries
        DispatchQueue.main.async { [weak self] in self?.tracks = snapshot }
    }

    // MARK: Persistence

    private struct Meta: Codable {
        let tracks: [Track]
        let lastUsed: [String: Date]
        /// Missing in caches written before lengths were kept.
        var lengths: [String: Double]?
    }

    /// Writes the index now, whole or not at all: `.atomic` writes a new file
    /// and swaps it in, so a kill mid-write leaves the old index, never half a
    /// one. On `state`.
    private func saveNow() {
        savePending = false
        guard let data = try? JSONEncoder().encode(Meta(tracks: entries, lastUsed: lastUsed, lengths: lengths))
        else { return }
        try? data.write(to: metaURL, options: .atomic)
    }

    /// A last-played stamp changes on every play; the index is written once
    /// for a burst of them instead of once each. On `state`.
    private func scheduleSave() {
        guard !savePending else { return }
        savePending = true
        state.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.savePending else { return }
            self.saveNow()
        }
    }

    /// Reads the index. Only from init.
    ///
    /// When it cannot be read — missing or damaged — it is built again from
    /// the songs on disk rather than starting empty, which left every file a
    /// stray that counted towards the cap.
    private func load() {
        if let data = try? Data(contentsOf: metaURL),
           let meta = try? JSONDecoder().decode(Meta.self, from: data) {
            var seen = Set<String>()
            entries = meta.tracks.filter { !$0.videoId.isEmpty && seen.insert($0.videoId).inserted }
            lastUsed = meta.lastUsed
            lengths = meta.lengths ?? [:]
            // Every entry needs a stamp: it is how the art lookup knows a song is kept.
            for track in entries where lastUsed[track.videoId] == nil {
                lastUsed[track.videoId] = .distantPast
            }
            return
        }
        rebuild()
    }

    /// The index again from the audio files on disk. Names and covers come from
    /// the listening history and Favourites when the song is there; the length
    /// is learned again the next time the song plays. Only from init.
    private func rebuild() {
        let groups = groupsOnDisk()
        let audio = groups.filter { id, group in
            group.files.contains { $0.pathExtension.lowercased() == "m4a" } && !id.isEmpty
        }
        guard !audio.isEmpty else { return }
        let known = Self.savedTracks()
        let order = audio.sorted { $0.value.modified > $1.value.modified }
        entries = order.map { id, _ in
            known[id] ?? Track(videoId: id, title: "Cached song", artist: "", thumbnail: "", duration: 0)
        }
        lastUsed = Dictionary(uniqueKeysWithValues: order.map { ($0.key, $0.value.modified) })
        lengths = [:]
        saveNow()
    }

    /// Songs the app already knows by id, read straight from where the history
    /// and Favourites keep them (not through their in-memory copies, which are
    /// not made to be read from here).
    private static func savedTracks() -> [String: Track] {
        var known: [String: Track] = [:]
        for key in ["favoriteTracks", "playedTracks"] {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let list = try? JSONDecoder().decode([Track].self, from: data) else { continue }
            for track in list where known[track.videoId] == nil { known[track.videoId] = track }
        }
        return known
    }
}
