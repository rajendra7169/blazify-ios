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
/// The same source and rules as the Android app.
enum LastResortStream {
    /// The progressive file in a player answer: itag 18 when offered, else
    /// the smallest one with AAC sound. Read from `formats`, the list the
    /// other sources leave empty, instead of being rejected for having no
    /// `adaptiveFormats`.
    static func pick(_ streaming: [String: Any], details: [String: Any]?,
                     videoId: String) -> (url: URL, duration: Double)? {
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
        var duration = (Double(chosen["approxDurationMs"] as? String ?? "") ?? 0) / 1000
        if duration <= 0, let ls = details?["lengthSeconds"] as? String {
            duration = Double(ls) ?? 0
        }
        VideoArtLog.note("audio: \(videoId) plays from the last-resort 360p file (itag \(chosen["itag"] as? Int ?? 0))")
        return (url, duration)
    }
}
