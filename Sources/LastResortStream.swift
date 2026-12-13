import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The last-resort stream source (IOS_PRODUCER).
///
/// YouTube's iOS producer app hands out one progressive file (itag 18: a
/// 360p picture with AAC sound) with no token and no cipher, for songs
/// without a video too. Its sound is lower quality, so it is asked only for
/// the song being played, and only when every other source has failed. It is
/// never remembered as the source that worked, never looked up ahead, never
/// kept in the song cache in place of the full song and never downloaded:
/// those all ask without it. The player only ever plays its sound.
///
/// The file is tested before it plays: YouTube sometimes keeps only a stub
/// of it (76 KB of a three-minute song, then "not found"). Played untested,
/// the song sat loading and was retried; now it fails within seconds and the
/// next song plays.
///
/// The same source and rules as the Android app.
enum LastResortStream {
    /// How long the test may take: reading, then in all. YouTube's first read
    /// from the middle of this file often takes several seconds (then 30 ms
    /// on a repeat): at four seconds the test failed seven times in thirteen.
    static let testReadTimeout: TimeInterval = 12
    static let testTotalTimeout: TimeInterval = 15

    /// The progressive file in a player answer, once it has passed its test.
    static func resolve(_ streaming: [String: Any], details: [String: Any]?,
                        videoId: String) async -> (url: URL, duration: Double)? {
        guard let picked = pick(streaming, details: details, videoId: videoId) else { return nil }
        guard await passesTest(picked.url, length: picked.testLength) else {
            VideoArtLog.note("audio: IOS_PRODUCER for \(videoId) → the 360p file failed its test (a stub)")
            return nil
        }
        VideoArtLog.note("audio: \(videoId) plays from the last-resort 360p file")
        return (picked.url, picked.duration)
    }

    /// The progressive file in a player answer: itag 18 when offered, else
    /// the smallest one with AAC sound. Read from `formats`, the list the
    /// other sources leave empty, instead of being rejected for having no
    /// `adaptiveFormats`.
    static func pick(_ streaming: [String: Any], details: [String: Any]?,
                     videoId: String) -> (url: URL, duration: Double, testLength: Int64?)? {
        let formats = (streaming["formats"] as? [[String: Any]] ?? []).filter { f in
            let mime = f["mimeType"] as? String ?? ""
            let url = f["url"] as? String ?? ""
            return mime.contains("mp4a") && !url.isEmpty
        }
        func rate(_ f: [String: Any]) -> Int {
            (f["bitrate"] as? Int) ?? (f["averageBitrate"] as? Int) ?? Int.max
        }
        let chosen = formats.first { ($0["itag"] as? Int) == 18 }
            ?? formats.min { rate($0) < rate($1) }
        guard let chosen, let u = chosen["url"] as? String, let url = URL(string: u) else {
            VideoArtLog.note("audio: IOS_PRODUCER for \(videoId) → no progressive file")
            return nil
        }
        let ms = Double(chosen["approxDurationMs"] as? String ?? "") ?? 0
        var duration = ms / 1000
        if duration <= 0, let ls = details?["lengthSeconds"] as? String {
            duration = Double(ls) ?? 0
        }
        // The file comes without its size: the test goes halfway through what
        // its length and bitrate add up to, well inside a whole file and far
        // past a stub. (Two thirds of the size, read at three quarters of that.)
        var testLength: Int64?
        if let size = Int64(chosen["contentLength"] as? String ?? "") {
            testLength = size
        } else if ms > 0 {
            let bitrate = (chosen["averageBitrate"] as? Int) ?? (chosen["bitrate"] as? Int) ?? 0
            if bitrate > 0 { testLength = Int64(Double(bitrate) * ms / 8000) * 2 / 3 }
        }
        return (url, duration, testLength)
    }

    /// Two bytes from three quarters of `length` in: a stub answers "not
    /// found" or nothing at all.
    static func passesTest(_ url: URL, length: Int64?) async -> Bool {
        let at: Int64 = (length ?? 0) > 2 ? (length ?? 0) * 3 / 4 : 0
        var req = URLRequest(url: url)
        req.setValue("bytes=\(at)-\(at + 1)", forHTTPHeaderField: "Range")
        req.setValue(StreamClient.iosProducer.userAgent, forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = testReadTimeout
        config.timeoutIntervalForResource = testTotalTimeout
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (_, response) = try await session.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            return (200..<300).contains(code)
        } catch {
            return false
        }
    }
}
