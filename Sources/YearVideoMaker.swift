import CryptoKit
import Foundation
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The year in numbers, read from this phone's listening history: the top five songs and how
/// often each played, the minutes, how many songs and artists, and the artist of the year.
struct YVYearStats {
    let year: Int
    /// Most played first.
    let top: [(track: Track, plays: Int)]
    let minutes: Int
    let songs: Int
    let artists: Int
    let topArtist: String?

    /// December looks back on the year that is ending, every other month on the last full year,
    /// the way Wrapped does.
    static func year(_ now: Date = Date()) -> Int {
        let cal = Calendar.current
        let y = cal.component(.year, from: now)
        return cal.component(.month, from: now) == 12 ? y : y - 1
    }

    @MainActor
    static func read(_ year: Int) -> YVYearStats {
        let cal = Calendar.current
        let start = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? .distantPast
        let end = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? .distantFuture
        var byId: [String: Track] = [:]
        for track in PlayHistory.tracks where byId[track.videoId] == nil { byId[track.videoId] = track }
        var counts: [String: Int] = [:]
        var artists: [String: Int] = [:]
        var seconds = 0.0
        for event in PlayHistory.events where event.at >= start && event.at < end {
            guard let track = byId[event.videoId] else { continue }
            counts[event.videoId, default: 0] += 1
            seconds += max(track.duration, 0)
            for name in track.artist.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) })
                where !name.isEmpty {
                artists[name, default: 0] += 1
            }
        }
        let top = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(5)
            .compactMap { pair in byId[pair.key].map { (track: $0, plays: pair.value) } }
        return YVYearStats(year: year, top: top, minutes: Int(seconds / 60), songs: counts.count,
                           artists: artists.count,
                           topArtist: artists.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key)
    }
}

/// Gathers what the video needs (covers, artist photos, colours, the chorus of each song from its
/// synced lyrics) and makes the file.
final class YearVideoMaker {
    enum Phase { case fetching, drawing }

    struct Failed: Error {
        let why: String
    }

    private let dir: URL

    init() {
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("yearvideo", isDirectory: true)
    }

    /// Nil when there are fewer than five songs to show.
    func load(year: Int) async -> YearVideoData? {
        let stats = await MainActor.run { YVYearStats.read(year) }
        guard stats.top.count >= 5 else { return nil }
        let name = await MainActor.run { Auth.shared.accountName }?
            .trimmingCharacters(in: .whitespaces)
            .split(separator: " ").first.map(String.init)
        let songs: [YVSong] = await withTaskGroup(of: (Int, YVSong).self) { group in
            for (i, entry) in stats.top.prefix(5).enumerated() {
                group.addTask { (4 - i, await self.song(entry.track, plays: entry.plays, i: i)) }
            }
            var out: [(Int, YVSong)] = []
            for await item in group { out.append(item) }
            // The video counts down: index 0 is #5.
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
        let minutes = stats.minutes
        let strings = YVStrings(
            introYour: String(localized: "Your \(year)"),
            introInMusic: String(localized: "in music."),
            minutesLabel: String(localized: "Minutes listened"),
            days: Self.soundLine(minutes),
            songsPlayed: String(localized: "songs played"),
            artists: String(localized: "artists"),
            topSong: String(localized: "Your top song"),
            plays: { $0 == 1 ? String(localized: "\($0) play this year") : String(localized: "\($0) plays this year") },
            playsShort: { $0 == 1 ? String(localized: "\($0) play") : String(localized: "\($0) plays") },
            artistOfYear: String(localized: "Artist of the year"),
            artistOfYearLine: { String(localized: "\($0) was your artist of the year") },
            title: name.map { String(localized: "\($0)'s \(year)") } ?? String(localized: "Your \(year)"),
            folio: String(localized: "BLAZIFY — YEAR IN MUSIC"),
            numbers: String(localized: "THE NUMBERS"),
            contents: String(localized: "CONTENTS"),
            number: { String(localized: "NO. \($0)") },
            inThisIssue: String(localized: "In this issue"),
            issueFor: String(localized: "Five songs, one year."),
            noLyrics: {
                $0 == 1 ? String(localized: "No synced lyrics for this one. It played \($0) time anyway.")
                    : String(localized: "No synced lyrics for this one. It played \($0) times anyway.")
            },
            recap: String(localized: "\(YV.fmt(minutes)) minutes · \(YV.fmt(stats.songs)) songs · \(YV.fmt(stats.artists)) artists")
        )
        let logo = UIImage(named: "blaze_logo") ?? UIImage()
        return YearVideoData(year: year, minutes: minutes, songsPlayed: stats.songs, artistCount: stats.artists,
                             topArtist: stats.topArtist, songs: songs, strings: strings, logo: logo,
                             logoWhite: UIImage(named: "blaze_logo_white") ?? logo)
    }

    /// "That's 3 days of sound." — or hours for a short year, and nothing under an hour, with
    /// the right word for one.
    private static func soundLine(_ minutes: Int) -> String {
        if minutes >= 1440 {
            let days = minutes / 1440
            return days == 1 ? String(localized: "That's \(days) day of sound.")
                : String(localized: "That's \(days) days of sound.")
        }
        if minutes >= 60 {
            let hours = minutes / 60
            return hours == 1 ? String(localized: "That's \(hours) hour of sound.")
                : String(localized: "That's \(hours) hours of sound.")
        }
        return ""
    }

    func scene(_ data: YearVideoData, _ theme: YearVideoTheme) -> YearScene { yearScene(theme, data) }

    /// Makes the MP4, or hands back the one already made from the same year, songs, words and
    /// look. Returns the file and how many songs had to stay silent.
    func make(_ data: YearVideoData, _ theme: YearVideoTheme,
              progress: @escaping (Phase, CGFloat) -> Void,
              preview: @escaping (UIImage) -> Void = { _ in }) async throws -> (URL, Int) {
        // One video at a time: they share the phone's video encoder, and a render that was just
        // stopped finishes letting go of it before the next one starts.
        await Self.encoding.lock()
        do {
            let made = try await makeAlone(data, theme, progress: progress, preview: preview)
            await Self.encoding.unlock()
            return made
        } catch {
            await Self.encoding.unlock()
            throw error
        }
    }

    private func makeAlone(_ data: YearVideoData, _ theme: YearVideoTheme,
                           progress: @escaping (Phase, CGFloat) -> Void,
                           preview: @escaping (UIImage) -> Void) async throws -> (URL, Int) {
        try Task.checkCancellation()
        if let done = ready(data, theme) { return done }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let (pcm, silent) = await soundtrack(data) { progress(.fetching, $0) }
        try Task.checkCancellation()
        if silent >= Self.tooManySilent { throw Failed(why: "Too many songs could not be fetched") }
        let out = file(data, theme)
        let part = dir.appendingPathComponent(out.lastPathComponent + ".part.mp4")
        do {
            try await YVEncoder(part).encode(newScene: { yearScene(theme, data) }, pcm: pcm, workers: Self.workers,
                                             lines: Self.height, progress: { progress(.drawing, $0) }, onFrame: preview)
            // Only a finished video gets its name and its key, so a cut-off one is never reused.
            try? FileManager.default.removeItem(at: keyFile(out))
            try? FileManager.default.removeItem(at: out)
            try FileManager.default.moveItem(at: part, to: out)
            try "\(key(data, theme))\n\(silent)".write(to: keyFile(out), atomically: true, encoding: .utf8)
            return (out, silent)
        } catch {
            // A video that could not be finished is not kept.
            try? FileManager.default.removeItem(at: part)
            try? FileManager.default.removeItem(at: keyFile(out))
            throw error
        }
    }

    /// The video of `theme` for this data if it is already made, else nil.
    func ready(_ data: YearVideoData, _ theme: YearVideoTheme) -> (URL, Int)? {
        let out = file(data, theme)
        guard let text = try? String(contentsOf: keyFile(out), encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: "\n")
        let size = (try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0, lines.first == key(data, theme) else { return nil }
        return (out, lines.count > 1 ? Int(lines[1]) ?? 0 : 0)
    }

    private func file(_ data: YearVideoData, _ theme: YearVideoTheme) -> URL {
        dir.appendingPathComponent("Blazify-\(data.year)-\(theme.rawValue).mp4")
    }

    private func keyFile(_ out: URL) -> URL { dir.appendingPathComponent(out.lastPathComponent + ".key") }

    /// Everything a video shows: when any of it changes, the old video no longer fits.
    private func key(_ data: YearVideoData, _ theme: YearVideoTheme) -> String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        // The 2 is the file's own version: raised when the way a video is made changes.
        var text = "2|\(theme.rawValue)|\(Self.height)|\(data.year)|\(data.minutes)|\(data.songsPlayed)|"
            + "\(data.artistCount)|\(data.topArtist ?? "")|\(build)|\(Locale.current.identifier)|\(data.strings.recap)|"
        for sg in data.songs {
            text += "\(sg.id),\(sg.title),\(sg.artist),\(sg.plays),\(sg.chorusMs),\(sg.photo != nil),\(Int(sg.cover.size.width)),"
            for l in sg.lines { text += "\(l.text)@\(l.start);" }
            text += "|"
        }
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The five choruses, fetched and mixed once and shared by every look made after.
    private func soundtrack(_ data: YearVideoData, progress: @escaping (CGFloat) -> Void) async -> ([Int16], Int) {
        let songs = data.songs.map { "\($0.id)@\($0.chorusMs)" }.joined(separator: ",")
        if let hit = Self.mixedLock.withLock({ Self.mixed }), hit.key == songs {
            progress(1)
            return (hit.pcm, hit.silent)
        }
        let started = Date()
        let (pcm, silent) = await YVAudio(dir: dir.appendingPathComponent("audio", isDirectory: true))
            .build(data.songs, progress: progress)
        YVTimes.note("soundtrack \(YVTimes.ms(started)) ms for \(data.songs.count) songs")
        // A mix that failed is not kept, so Try again after reconnecting fetches the songs anew.
        if silent < Self.tooManySilent { Self.mixedLock.withLock { Self.mixed = (songs, pcm, silent) } }
        return (pcm, silent)
    }

    /// How tall the video is, from the phone's hardware alone (so the same phone always makes the
    /// same file): 1080p on phones with plenty of memory and cores, 544x960 on small ones, 720p
    /// otherwise. Status and chat apps shrink a video to about 720p anyway, and every step down
    /// draws in roughly half the time.
    static let height: Int = {
        let info = ProcessInfo.processInfo
        let gb = Double(info.physicalMemory) / 1_073_741_824
        let cores = info.activeProcessorCount
        if gb < 3 || cores <= 4 { return 960 }
        if gb >= 5.5 && cores >= 6 { return 1920 }
        return 1280
    }()

    /// How many frames are drawn at once: up to four, leaving two cores for the screen and the
    /// encoder; two on a phone with little memory.
    static let workers: Int = {
        let info = ProcessInfo.processInfo
        let byCores = min(max(info.activeProcessorCount - 2, 1), 4)
        let byMemory = Double(info.physicalMemory) / 1_073_741_824 >= 4 ? 4 : 2
        return min(byCores, byMemory)
    }()

    /// This many silent songs and the video is not made.
    private static let tooManySilent = 3

    private static let encoding = YVLock()
    private static let mixedLock = NSLock()
    private static var mixed: (key: String, pcm: [Int16], silent: Int)?

    /// Drops the fetched songs and the mixed soundtrack; the finished videos stay until the cache
    /// is cleared.
    func cleanUp() {
        Self.mixedLock.withLock { Self.mixed = nil }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("audio", isDirectory: true))
    }

    // MARK: One song

    private func song(_ track: Track, plays: Int, i: Int) async -> YVSong {
        let k = 4 - i
        let durationMs = Int(max(track.duration, 0) * 1000)
        let artURL = await MainActor.run { track.artURL(size: 800) }
        async let coverImage = image(artURL)
        async let photoImage = artistPhoto(track.artist)
        async let found = lyrics(track)
        let cover = await coverImage ?? Self.placeholderCover()
        let entries = await found
        let chorus = entries.flatMap { Self.pickChorus($0, durationMs: durationMs) }
        let chorusMs: Int
        if let chorus, let entries {
            chorusMs = Int(entries[chorus].time * 1000)
        } else {
            chorusMs = durationMs > 0 ? Int(Double(durationMs) * 0.4) : 45_000
        }
        var lines: [YVLine] = []
        if let chorus, let entries { lines = Self.linesFrom(entries, chorus, k) }
        return YVSong(id: track.videoId, rank: "0\(i + 1)", title: track.title, artist: track.artist,
                      cover: cover, photo: await photoImage, color: Self.color(of: cover), plays: plays,
                      lines: lines, chorusMs: chorusMs, durationMs: durationMs)
    }

    private func image(_ url: URL?) async -> UIImage? {
        guard let url, let data = await ArtFetch.data(from: url) else { return nil }
        return UIImage(data: data)
    }

    /// The first credited artist's picture, when YouTube has one within a few seconds.
    private func artistPhoto(_ credit: String) async -> UIImage? {
        let first = credit.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? credit
        return await Self.within(8) { () -> UIImage? in
            guard let id = await YouTube.resolveArtistId(name: first),
                  let page = await YouTube.artist(browseId: id),
                  let url = page.thumbnailURL else { return nil }
            return await self.image(url)
        } ?? nil
    }

    /// Synced lyrics: the ones picked or saved for the song, else a fresh look-up (8 s at most).
    private func lyrics(_ track: Track) async -> [LyricLine]? {
        let id = track.videoId
        var result: LyricsResult? = await MainActor.run {
            LyricsStore.load(for: id)?.result
                ?? Downloads.shared.cachedLyrics(for: id)
                ?? AudioCache.shared.cachedLyrics(for: id)
        }
        if result?.synced != true {
            let fresh = await Self.within(8) {
                Lyrics.best(await LyricsCache.shared.warm(videoId: id, title: track.title, artist: track.artist,
                                                         duration: track.duration))
            } ?? nil
            if fresh?.synced == true { result = fresh }
        }
        guard let result, result.synced else { return nil }
        // Plain lyrics have no times; those cannot be put on the beat.
        return result.lines.filter { $0.time > 0 }.count >= 4 ? result.lines : nil
    }

    /// Runs `work`, giving up after `seconds`.
    private static func within<T>(_ seconds: Double, _ work: @escaping () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func placeholderCover() -> UIImage {
        YV.bake(800, 800, opaque: true) { c in
            c.yvFill(CGRect(x: 0, y: 0, width: 800, height: 800), 0xff2a_1a0c)
            UIImage(named: "blaze_logo")?.draw(in: CGRect(x: 250, y: 250, width: 300, height: 300))
        }
    }

    /// A lively colour from the cover: its average, made more vivid and kept mid-bright.
    private static func color(of cover: UIImage) -> UInt32 {
        guard let avg = cover.averageColor else { return 0xffff_a726 }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        avg.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let vivid = UIColor(hue: h, saturation: min(s * 1.5, 1), brightness: min(max(b, 0.45), 0.85), alpha: 1)
        var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0
        vivid.getRed(&r, green: &g, blue: &bl, alpha: &a)
        return 0xff00_0000 | (UInt32(r * 255) << 16) | (UInt32(g * 255) << 8) | UInt32(bl * 255)
    }

    // MARK: The chorus

    private static func usable(_ e: LyricLine) -> Bool {
        e.text.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }

    private static func norm(_ s: String) -> String {
        let kept = s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(kept)).split(separator: " ").joined(separator: " ")
    }

    /// The chorus: the line sung most often in the body of the song (20–85 % in), first heard
    /// there. Without a repeated line, the line closest to 35 % of the way in.
    static func pickChorus(_ entries: [LyricLine], durationMs: Int) -> Int? {
        let idx = entries.indices.filter { usable(entries[$0]) }
        guard idx.count >= 4, let lastIdx = idx.last else { return nil }
        let dur = durationMs > 0 ? Double(durationMs) : entries[lastIdx].time * 1000 + 10_000
        let lo = dur * 0.2
        let hi = dur * 0.85
        func ms(_ i: Int) -> Double { entries[i].time * 1000 }
        let groups = Dictionary(grouping: idx) { norm(entries[$0].text) }
            .filter { $0.key.count >= 6 && $0.value.count >= 2 }
        let candidates: [(first: Int, size: Int)] = groups.values.compactMap { g in
            g.first { ms($0) >= lo && ms($0) <= hi }.map { (first: $0, size: g.count) }
        }
        // Most sung wins; between equals, the one heard first.
        if let best = candidates.max(by: { a, b in
            a.size != b.size ? a.size < b.size : ms(a.first) > ms(b.first)
        }) { return best.first }
        return idx.filter { ms($0) >= lo && ms($0) <= hi }
            .min { abs(ms($0) - dur * 0.35) < abs(ms($1) - dur * 0.35) }
    }

    /// The lines heard during the song's scene, on the video's clock, with each word's timing.
    private static func linesFrom(_ entries: [LyricLine], _ chorus: Int, _ k: Int) -> [YVLine] {
        let songAt = YVTimeline.song[k]
        let sceneLen = YVTimeline.songEnd(k) - songAt
        let base = entries[chorus].time
        let picked = (chorus..<entries.count).filter {
            usable(entries[$0]) && CGFloat(entries[$0].time - base) < sceneLen - 0.6
        }.prefix(3)
        return picked.map { i in
            let e = entries[i]
            let start = songAt + CGFloat(e.time - base)
            let next: CGFloat? = i + 1 < entries.count ? songAt + CGFloat(entries[i + 1].time - base) : nil
            let end = min(next ?? start + 3, YVTimeline.songEnd(k))
            let text = e.text.trimmingCharacters(in: .whitespaces)
            return YVLine(text: text, start: start, end: end, words: words(text, e, start, end, base, k))
        }
    }

    private static func words(_ text: String, _ e: LyricLine, _ start: CGFloat, _ end: CGFloat,
                              _ base: Double, _ k: Int) -> [YVWord] {
        let ns = text as NSString
        let songAt = YVTimeline.song[k]
        if !e.words.isEmpty {
            var cursor = 0
            var out: [YVWord] = []
            for w in e.words {
                let word = w.text.trimmingCharacters(in: .whitespaces)
                if word.isEmpty { continue }
                let found = ns.range(of: word, options: [], range: NSRange(location: cursor, length: ns.length - cursor))
                if found.location == NSNotFound {
                    out.removeAll()
                    break
                }
                let ws = songAt + CGFloat(w.start - base)
                let we = songAt + CGFloat(w.end - base)
                out.append(YVWord(from: found.location, to: found.location + found.length, start: ws, end: max(we, ws + 0.05)))
                cursor = found.location + found.length
            }
            if !out.isEmpty { return out }
        }
        // No word timings: spread the line's time over its words by length.
        let spans = (try? NSRegularExpression(pattern: "\\S+"))?
            .matches(in: text, range: NSRange(location: 0, length: ns.length)).map(\.range) ?? []
        let total = max(spans.reduce(0) { $0 + $1.length + 1 }, 1)
        let len = max(end - start, 0.4)
        var acc = 0
        return spans.map { r in
            let a = start + len * CGFloat(acc) / CGFloat(total)
            acc += r.length + 1
            return YVWord(from: r.location, to: r.location + r.length, start: a, end: start + len * CGFloat(acc) / CGFloat(total))
        }
    }
}

/// A lock for async work: one holder at a time, the rest wait their turn.
actor YVLock {
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func lock() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func unlock() {
        if waiting.isEmpty {
            busy = false
        } else {
            waiting.removeFirst().resume()
        }
    }
}
