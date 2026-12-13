import AVFoundation
import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The music under Wrapped: its own player, apart from the app's queue, playing each page's
/// song from 30 seconds in, from the phone when it is kept there and streamed otherwise.
@MainActor
final class WrappedAudio: ObservableObject {
    @Published private(set) var isMuted = false

    private var player: AVPlayer?
    private var currentId: String?
    private var job: Task<Void, Never>?

    func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
    }

    func play(_ songId: String?) {
        if let songId, songId == currentId {
            if player?.timeControlStatus != .playing { player?.play() }
            return
        }
        job?.cancel()
        currentId = songId
        guard let songId else {
            player?.pause()
            return
        }
        job = Task { [weak self] in
            guard let url = await Self.address(for: songId), !Task.isCancelled, let self else { return }
            let item = AVPlayerItem(url: url)
            let player = self.player ?? AVPlayer()
            self.player = player
            player.replaceCurrentItem(with: item)
            player.isMuted = self.isMuted
            // A seek before the song is ready is dropped, so wait for it (ten seconds at most).
            var waited = 0
            while item.status == .unknown, waited < 100 {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if Task.isCancelled { return }
                waited += 1
            }
            guard item.status == .readyToPlay, self.currentId == songId else { return }
            _ = await player.seek(to: CMTime(seconds: 30, preferredTimescale: 600))
            guard !Task.isCancelled, self.currentId == songId else { return }
            player.play()
        }
    }

    /// Where a song plays from: the phone's own copy first, then the stream.
    private static func address(for songId: String) async -> URL? {
        if LocalMusic.isLocal(songId) { return LocalMusic.shared.localAudioURL(for: songId) }
        if let saved = Downloads.shared.localAudioURL(for: songId) { return saved }
        if let cached = AudioCache.shared.cachedURL(for: songId) { return cached }
        return await YouTube.streamURL(for: songId)?.url
    }

    func pause() {
        player?.pause()
    }

    func resume() {
        if currentId != nil { player?.play() }
    }

    func release() {
        job?.cancel()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        currentId = nil
    }
}
