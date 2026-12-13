import AVFoundation
import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Wrapped's soundtrack: the year's top songs, each from just before its chorus, flowing into one
/// another with no gap.
///
/// Every song is looked up as soon as Wrapped knows them (two at a time, the first pages first),
/// and the song the next page will want waits on a second player, already buffered at its chorus.
/// A swipe then fades from one player to the other at once instead of cutting to silence while the
/// stream is fetched. A page that is lingered on moves on to the next top song after
/// `clipLength`, so the music never stops or loops one bit.
@MainActor
final class WrappedAudio: ObservableObject {
    @Published private(set) var isMuted = false

    /// Where a song plays from and where in it to start.
    struct Clip {
        let url: URL
        let start: Double
        /// A file on the phone can be opened again; a stream address works for one player only.
        let reusable: Bool
    }

    private struct CacheEntry {
        let at: Date
        let token: UUID
        let task: Task<Clip?, Never>
    }

    // Shared by every instance (Home's warm-up and the screen's own), kept for an hour, which is
    // well inside a stream address's life; a lookup that failed is tried again next time.
    private static var cache: [String: CacheEntry] = [:]
    private static var failed: Set<String> = []
    private static var choruses: [String: Double] = [:]
    private static let gate = WrappedLookupGate(limit: 2)

    private static let cacheLife: TimeInterval = 3600
    private static let clipLength: Double = 30
    private static let leadIn: Double = 1.5
    private static let fadeLength: Double = 1.4
    private static let fadeStep: Double = 0.035

    private var order: [String] = []

    private var active: AVPlayer?
    private var standby: AVPlayer?
    private var activeId: String?
    private var standbyId: String?
    private var standbyStart: Double = 0
    private var activeClipEnd: Double = .infinity

    private var switchJob: Task<Void, Never>?
    private var switchToken: UUID?
    private var preloadJob: Task<Void, Never>?
    private var preloadingId: String?
    private var fadeJob: Task<Void, Never>?
    private var fadeToken: UUID?
    private var watchJob: Task<Void, Never>?
    private var paused = false

    // Each player's beat meter, and how much of what is heard comes from it (the fade's share,
    // not the mute: the pages keep moving with the music when the sound is off).
    private var meters: [ObjectIdentifier: WrappedBeatDetector] = [:]
    private var weights: [ObjectIdentifier: Double] = [:]

    /// The beat of what is heard, for the pages to move with.
    let beat = WrappedBeat()

    init() {
        beat.source = { [weak self] in self?.beatNow() ?? WrappedBeatSample() }
    }

    private var master: Float { isMuted ? 0 : 1 }
    private var isSwitching: Bool { switchToken != nil }
    private var isFading: Bool { fadeToken != nil }

    /// The songs Wrapped will play, pages first, then the rest of the year's top songs that fill
    /// in while a page is lingered on. Their streams and chorus points are found in this order.
    func prime(_ ids: [String]) {
        var seen = Set<String>()
        order = ids.filter { seen.insert($0).inserted }
        for id in order { Self.clipTask(id) }
    }

    /// Looks up only the first songs, with no player and no audio: Home calls this while its card
    /// shows, so opening Wrapped starts the music at once.
    static func warm(_ ids: [String]) {
        var seen = Set<String>()
        for id in ids where seen.insert(id).inserted { clipTask(id) }
    }

    // MARK: Looking songs up

    @discardableResult
    private static func clipTask(_ id: String) -> Task<Clip?, Never> {
        if let hit = cache[id], Date().timeIntervalSince(hit.at) < cacheLife, !failed.contains(id) {
            return hit.task
        }
        failed.remove(id)
        let track: Track? = WrappedStore.shared.stats.topSongs.first(where: { $0.id == id })?.track
            ?? PlayHistory.tracks.first(where: { $0.videoId == id })
        let task = Task<Clip?, Never> { @MainActor in
            await Self.gate.enter()
            let clip = await Self.resolve(id, track: track)
            await Self.gate.leave()
            if clip == nil { Self.failed.insert(id) }
            return clip
        }
        cache[id] = CacheEntry(at: Date(), token: UUID(), task: task)
        return task
    }

    /// The clip for a song, taken for one player: a stream address leaves the cache with it.
    private static func take(_ id: String) async -> Clip? {
        let task = clipTask(id)
        let token = cache[id]?.token
        let clip = await task.value
        if let clip, !clip.reusable, let token, cache[id]?.token == token {
            cache[id] = nil
        }
        return clip
    }

    /// A clip taken but never put on a player goes back, so nothing is looked up twice.
    private static func putBack(_ id: String, _ clip: Clip) {
        guard !clip.reusable, cache[id] == nil else { return }
        cache[id] = CacheEntry(at: Date(), token: UUID(), task: Task<Clip?, Never> { clip })
    }

    private static func resolve(_ id: String, track: Track?) async -> Clip? {
        var reusable = true
        let url: URL
        if LocalMusic.isLocal(id), let local = LocalMusic.shared.localAudioURL(for: id) {
            url = local
        } else if let saved = Downloads.shared.localAudioURL(for: id) {
            url = saved
        } else if let cached = AudioCache.shared.cachedURL(for: id) {
            url = cached
        } else if let stream = await YouTube.streamURL(for: id)?.url {
            url = stream
            reusable = false
        } else {
            return nil
        }
        // Start a breath before the chorus line, so the fade-in has finished as it is sung.
        let chorus: Double
        if let known = choruses[id] {
            chorus = known
        } else {
            chorus = await WrappedChorus.start(id: id, track: track) ?? 45
            choruses[id] = chorus
        }
        return Clip(url: url, start: max(chorus - leadIn, 0), reusable: reusable)
    }

    // MARK: Playing

    /// Plays the song a page asked for, fading over from whatever is playing. Nil keeps the music
    /// going.
    func playTrack(_ songId: String?) {
        guard let songId else {
            if activeId == nil, let first = order.first { switchTo(first) }
            return
        }
        if songId == activeId, !isSwitching {
            if !paused { active?.play() }
            return
        }
        switchTo(songId)
    }

    /// Gets the next page's song ready on the spare player, so swiping to it is instant.
    func preload(_ songId: String?) {
        guard let songId, songId != activeId, songId != standbyId else { return }
        if isSwitching || isFading { return }
        preloadJob?.cancel()
        preloadingId = songId
        preloadJob = Task { [weak self] in
            guard let self else { return }
            _ = await self.load(songId, interrupt: false)
            if self.preloadingId == songId { self.preloadingId = nil }
        }
    }

    /// Puts `id` on the spare player at its chorus. A switch may interrupt a fade that is still
    /// using the spare player; a preload that finishes late never does, it just waits for next time.
    private func load(_ id: String, interrupt: Bool) async -> Bool {
        if standbyId == id { return true }
        guard let clip = await Self.take(id) else { return false }
        // Something else may have used the spare player while the lookup ran.
        if standbyId == id || Task.isCancelled {
            Self.putBack(id, clip)
            return standbyId == id
        }
        // (A switch waiting on this very preload is not in its way.)
        if !interrupt, isFading || (isSwitching && preloadingId != id) {
            Self.putBack(id, clip)
            return false
        }
        // The spare player is still fading the last song out: finish that fade now.
        if isFading {
            fadeJob?.cancel()
            fadeToken = nil
            standby?.pause()
            if let standby { weights[ObjectIdentifier(standby)] = 0 }
            active?.volume = master
            if let active { weights[ObjectIdentifier(active)] = 1 }
        }
        let player: AVPlayer = standby ?? AVPlayer()
        standby = player
        standbyId = nil
        player.pause()
        player.volume = 0
        let asset = AVURLAsset(url: clip.url, options: [AVURLAssetHTTPUserAgentKey: YouTube.visionUA])
        let item = AVPlayerItem(asset: asset)
        // The beat is heard from the song's own sound on its way out, no microphone.
        let meter = WrappedBeatDetector()
        item.audioMix = await WrappedBeatTap.audioMix(for: asset, detector: meter)
        guard !Task.isCancelled, standby === player else { return false }
        meters[ObjectIdentifier(player)] = meter
        weights[ObjectIdentifier(player)] = 0
        player.replaceCurrentItem(with: item)
        // A seek before the song is ready is dropped, so wait for it (ten seconds at most).
        var waited = 0
        while item.status == .unknown, waited < 100 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            if Task.isCancelled { return false }
            waited += 1
        }
        guard item.status == .readyToPlay else {
            Self.failed.insert(id)
            return false
        }
        _ = await player.seek(to: CMTime(seconds: clip.start, preferredTimescale: 600))
        guard !Task.isCancelled, player.currentItem === item, standby === player else { return false }
        standbyId = id
        standbyStart = clip.start
        return true
    }

    private func switchTo(_ id: String) {
        // The song may already be on its way to the spare player: let that finish and use it.
        let pending: Task<Void, Never>? = preloadingId == id ? preloadJob : nil
        if pending == nil {
            preloadJob?.cancel()
            preloadJob = nil
            preloadingId = nil
        }
        switchJob?.cancel()
        let token = UUID()
        switchToken = token
        switchJob = Task { [weak self] in
            if let pending { await pending.value }
            guard let self else { return }
            defer { if self.switchToken == token { self.switchToken = nil } }
            guard !Task.isCancelled, self.switchToken == token else { return }
            let loaded = await self.load(id, interrupt: true)
            guard !Task.isCancelled, self.switchToken == token else { return }
            guard loaded else {
                // No stream for this song: keep the music going with the next one instead of silence.
                if self.activeId == nil || (self.active?.rate ?? 0) == 0,
                   let following = self.next(after: id), following != id {
                    self.switchToken = nil
                    self.switchTo(following)
                }
                return
            }
            self.crossfade()
        }
    }

    private func crossfade() {
        guard let incoming = standby else { return }
        let outgoing = active
        active = incoming
        activeId = standbyId
        activeClipEnd = standbyStart + Self.clipLength
        standby = outgoing
        standbyId = nil
        incoming.volume = 0
        if !paused { incoming.play() }
        fadeJob?.cancel()
        let token = UUID()
        fadeToken = token
        fadeJob = Task { [weak self] in
            let steps = Int(Self.fadeLength / Self.fadeStep)
            for i in 1...steps {
                guard let self, !Task.isCancelled, self.fadeToken == token else { return }
                let t = Double(i) / Double(steps)
                // Equal power, so the middle of the fade is not a dip in loudness.
                let rise = sin(t * Double.pi / 2)
                let fall = cos(t * Double.pi / 2)
                incoming.volume = Float(rise) * self.master
                self.weights[ObjectIdentifier(incoming)] = rise
                if let outgoing {
                    outgoing.volume = Float(fall) * self.master
                    self.weights[ObjectIdentifier(outgoing)] = fall
                }
                try? await Task.sleep(nanoseconds: UInt64(Self.fadeStep * 1_000_000_000))
            }
            guard let self, !Task.isCancelled, self.fadeToken == token else { return }
            incoming.volume = self.master
            self.weights[ObjectIdentifier(incoming)] = 1
            outgoing?.pause()
            outgoing?.volume = 0
            if let outgoing { self.weights[ObjectIdentifier(outgoing)] = 0 }
            self.fadeToken = nil
            // Only now is the spare player free for the song after this one.
            self.preloadNext()
        }
        watch()
    }

    /// Moves on to the next top song when the current one has played its share or ended.
    private func watch() {
        watchJob?.cancel()
        watchJob = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, !Task.isCancelled else { return }
                guard !self.isSwitching, !self.paused,
                      let player = self.active, let item = player.currentItem else { continue }
                let now = player.currentTime().seconds
                let length = item.duration.seconds
                let ended = length.isFinite && length > 0 && now >= length - 0.3
                let shareDone = player.rate > 0 && now >= self.activeClipEnd
                if item.status == .failed || ended || shareDone {
                    // Tried once; if the next song can't come, this one plays on to its end.
                    if !ended && item.status != .failed { self.activeClipEnd = .infinity }
                    self.advance()
                }
            }
        }
    }

    private func advance() {
        guard let current = activeId, let following = next(after: current), following != current else { return }
        switchTo(following)
    }

    /// The next song in the soundtrack after `id`, wrapping round; songs that could not be found
    /// are left out.
    private func next(after id: String) -> String? {
        if order.isEmpty { return nil }
        let at = order.firstIndex(of: id) ?? -1
        for step in 1...order.count {
            let index = ((at + step) % order.count + order.count) % order.count
            let candidate = order[index]
            if candidate != id, !Self.failed.contains(candidate) { return candidate }
        }
        return nil
    }

    private func preloadNext() {
        guard let current = activeId, let following = next(after: current) else { return }
        preload(following)
    }

    /// The kick and loudness of what is heard, each player's in its share of the fade.
    private func beatNow() -> WrappedBeatSample {
        var sample = WrappedBeatSample()
        for player in [active, standby].compactMap({ $0 }) {
            let key = ObjectIdentifier(player)
            guard let meter = meters[key], let weight = weights[key], weight > 0 else { continue }
            let now = player.currentTime().seconds
            guard now.isFinite else { continue }
            sample.pulse += meter.pulse(at: now) * weight
            sample.level += meter.level(at: now) * weight
        }
        return sample
    }

    func toggleMute() {
        isMuted.toggle()
        if !isFading { active?.volume = master }
    }

    func pause() {
        paused = true
        active?.pause()
        standby?.pause()
    }

    func resume() {
        paused = false
        guard let active else { return }
        active.volume = master
        active.play()
    }

    func release() {
        switchJob?.cancel()
        preloadJob?.cancel()
        fadeJob?.cancel()
        watchJob?.cancel()
        switchToken = nil
        fadeToken = nil
        preloadingId = nil
        for player in [active, standby].compactMap({ $0 }) {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
        active = nil
        standby = nil
        activeId = nil
        standbyId = nil
        meters.removeAll()
        weights.removeAll()
    }
}

/// Lets two song lookups run at once, so the first pages' songs are not queued behind the rest.
actor WrappedLookupGate {
    private let limit: Int
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.limit = limit
    }

    func enter() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            waiting.append(continuation)
        }
    }

    func leave() {
        if waiting.isEmpty {
            running = max(running - 1, 0)
        } else {
            waiting.removeFirst().resume()
        }
    }
}

/// Where a song's chorus starts: the line sung most often, from its synced lyrics, or 40 % of
/// the way in when it has none.
enum WrappedChorus {
    @MainActor
    static func start(id: String, track: Track?) async -> Double? {
        let duration = track?.duration ?? 0
        let lines = await syncedLines(id: id, track: track)
        if let lines, let chorus = pick(lines, duration: duration) { return chorus }
        return duration > 0 ? duration * 0.4 : nil
    }

    /// Synced lyrics: the ones saved with a download, the ones already fetched, else a fresh
    /// look-up (six seconds at most).
    @MainActor
    static func syncedLines(id: String, track: Track?) async -> [LyricLine]? {
        var lines: [LyricLine] = []
        if let saved = Downloads.shared.cachedLyrics(for: id), saved.synced {
            lines = saved.lines
        } else if let cached = await LyricsCache.shared.candidates(for: id),
                  let synced = cached.first(where: { $0.synced }) {
            lines = synced.result.lines
        } else if let track {
            let title = track.title
            let artist = track.artist
            let duration = track.duration
            let found: [LyricLine]? = await withTaskGroup(of: [LyricLine]?.self) { group in
                group.addTask {
                    let candidates = await Lyrics.search(title: title, artist: artist,
                                                         videoId: id, duration: duration)
                    return candidates.first(where: { $0.synced })?.result.lines
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    return nil
                }
                let first: [LyricLine]?? = await group.next()
                group.cancelAll()
                return first ?? nil
            }
            lines = found ?? []
        }
        // Plain lyrics have no times; those cannot be put on the song.
        return lines.filter { $0.time > 0 }.count >= 4 ? lines : nil
    }

    /// The chorus: the line sung most often in the body of the song (20–85 % in), first heard
    /// there. Without a repeated line, the line closest to 35 % of the way in.
    static func pick(_ lines: [LyricLine], duration: Double) -> Double? {
        let usable: [Int] = lines.indices.filter { index in
            lines[index].text.contains { $0.isLetter || $0.isNumber }
        }
        guard usable.count >= 4, let lastIndex = usable.last else { return nil }
        let length = duration > 0 ? duration : lines[lastIndex].time + 10
        let low = length * 0.2
        let high = length * 0.85
        let groups = Dictionary(grouping: usable, by: { norm(lines[$0].text) })
            .filter { $0.key.count >= 6 && $0.value.count >= 2 }
        var best: (index: Int, size: Int)?
        for group in groups.values {
            guard let first = group.first(where: { lines[$0].time >= low && lines[$0].time <= high }) else { continue }
            if let current = best {
                let bigger = group.count > current.size
                let earlier = group.count == current.size && lines[first].time < lines[current.index].time
                if bigger || earlier { best = (first, group.count) }
            } else {
                best = (first, group.count)
            }
        }
        if let best { return lines[best.index].time }
        let target = length * 0.35
        let inBody = usable.filter { lines[$0].time >= low && lines[$0].time <= high }
        guard let closest = inBody.min(by: { abs(lines[$0].time - target) < abs(lines[$1].time - target) }) else {
            return nil
        }
        return lines[closest].time
    }

    private static func norm(_ text: String) -> String {
        let kept = text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }
        return kept.split(separator: " ").joined(separator: " ")
    }
}
