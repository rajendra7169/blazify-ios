import AVFoundation
import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// A song waiting on a connection that is gone.
///
/// A stream whose link arrived but whose sound never does left the player
/// "playing" with the lock screen up and no sound: people found it hours
/// later, never having heard a note. The 45-second watch in Player only put
/// up a message. This one looks at a song still waiting 15 s after it
/// started: if YouTube cannot be reached, it looks again every 20 s, and if
/// the song is still silent a minute and a half on, playback stops and says
/// why. Only a connection that really comes back (YouTube unreachable at one
/// look, reachable at the next) fetches the song afresh; a flicker of signal
/// does not. Pressing play again watches the song afresh.
///
/// The same rules as the Android app (MusicService.watchForInitialStall).
enum SilentWait {
    /// The first look, after the song has had its patience.
    static let firstLook: UInt64 = 15_000_000_000
    /// How often a song waiting on a connection that seems gone looks again.
    static let recheck: UInt64 = 20_000_000_000
    /// The longest a song may sit silent waiting on a connection.
    static let maxSilent: TimeInterval = 90

    /// Bumped by every new watch, so an older one knows to step aside.
    @MainActor static var generation = 0

    /// Whether YouTube answers at all. Eight seconds: at four, slow mobile
    /// data or a budget phone's first connection was taken for none.
    static func canReachYouTube() async -> Bool {
        guard let url = URL(string: "https://www.youtube.com/generate_204") else { return false }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        req.httpMethod = "HEAD"
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            return code >= 200 && code < 400
        } catch {
            return false
        }
    }
}

extension Player {
    /// Watch `avPlayer`'s song until it is heard, it is paused or it changes.
    /// A file on the phone needs no connection and is not watched.
    func watchSilentStart(on avPlayer: AVPlayer) {
        guard let item = avPlayer.currentItem,
              let url = (item.asset as? AVURLAsset)?.url, !url.isFileURL,
              let videoId = current?.videoId, !isCurrentLive else { return }
        Task { @MainActor [weak self, weak avPlayer, weak item] in
            SilentWait.generation += 1
            let mine = SilentWait.generation
            let since = Date()
            var wasUnreachable = false
            try? await Task.sleep(nanoseconds: SilentWait.firstLook)
            while true {
                // Anything that got better meanwhile — it started, it was
                // paused, the song changed — leaves nothing to recover from.
                guard let self, let avPlayer, let item,
                      mine == SilentWait.generation,
                      avPlayer.currentItem === item,
                      self.current?.videoId == videoId,
                      avPlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate,
                      self.currentTime < 1 else { return }
                if await SilentWait.canReachYouTube() {
                    // Back from no connection at all: a fresh link, which
                    // watches itself. Reachable all along is the stream's own
                    // trouble, left to the player's other watches.
                    if wasUnreachable, mine == SilentWait.generation, self.current?.videoId == videoId {
                        VideoArtLog.note("silent wait \(videoId): connection back, fetching it afresh")
                        self.reopen()
                    }
                    return
                }
                wasUnreachable = true
                if Date().timeIntervalSince(since) >= SilentWait.maxSilent {
                    guard mine == SilentWait.generation, self.current?.videoId == videoId else { return }
                    VideoArtLog.note("silent wait \(videoId): no connection after \(Int(SilentWait.maxSilent)) s, stopping")
                    self.discardPlayer()
                    self.isLoading = false
                    self.lastError = String(localized: "No network connection")
                    return
                }
                VideoArtLog.note("silent wait \(videoId): no connection, looking again soon")
                try? await Task.sleep(nanoseconds: SilentWait.recheck)
            }
        }
    }
}
