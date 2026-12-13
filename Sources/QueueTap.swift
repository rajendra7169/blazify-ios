import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// A song tapped while an earlier list is still loading keeps playing.
///
/// A queue filled in behind its first song (a radio, the related songs that
/// carry a list on) answers whenever the network does. A slow answer for an
/// earlier tap must not touch the queue once another song has been tapped:
/// it went on to the next song, past the one just tapped, which looked like a
/// tap that did nothing. Every new queue gets a number; an answer that comes
/// back for an older number is dropped. The same rule as the Android app.
enum QueueTap {
    /// Bumped by every new queue (`Player.play`).
    static var current = 0
}

extension Player {
    /// True, and noted in the problem log, when the queue the answer was
    /// asked for has since been replaced by a newer tap.
    func isLateAnswer(_ token: Int, for videoId: String) -> Bool {
        guard token != QueueTap.current else { return false }
        VideoArtLog.note("queue for \(videoId.isEmpty ? "an earlier tap" : videoId) answered after a newer one — dropped")
        return true
    }
}
