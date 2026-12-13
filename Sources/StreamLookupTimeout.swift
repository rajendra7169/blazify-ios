import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// A song's stream lookup must never wait forever. One that hangs (a
/// connection that opened and then went quiet) held the song for a minute or
/// more, each source in turn waiting out its own request; the retry that
/// follows a failure (a fresh start, then the same song again) usually
/// answers in a second or two, so the lookup is given up on after 25 s.
/// The same limit as the Android app.
extension YouTube {
    static let streamLookupTimeout: Double = 25

    /// `streamURL(for:)`, or nil once `seconds` have passed without an answer.
    static func streamURL(for videoId: String, giveUpAfter seconds: Double,
                          lastResort: Bool = false) async -> (url: URL, duration: Double)? {
        await withTaskGroup(of: Optional<(url: URL, duration: Double)>.self) { group in
            group.addTask { await streamURL(for: videoId, lastResort: lastResort) }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if !Task.isCancelled {
                    VideoArtLog.note("audio: lookup for \(videoId) hung, given up after \(Int(seconds)) s")
                }
                return nil
            }
            let first: (url: URL, duration: Double)?? = await group.next()
            group.cancelAll()
            return first ?? nil
        }
    }
}
