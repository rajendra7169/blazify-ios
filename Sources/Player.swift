import AVFoundation
import MediaPlayer
import UIKit
import Foundation
import SwiftUI

/// Queue-based player. Resolves each track on-device (VISIONOS) and STREAMS the URL
/// directly in AVPlayer — instant start, seek, background + lock screen, auto-advance.
///
/// AVPlayer misreads this fragmented-MP4 format's duration (~2×), so we always use
/// the REAL duration from the format metadata and cap playback at it via
/// `forwardPlaybackEndTime` — otherwise the song stalls at the real end (looking like
/// it paused halfway) and never fires "ended", so it wouldn't auto-advance.
final class Player: ObservableObject {

    enum RepeatMode: Int { case off, all, one }

    @Published var queue: [Track] = []
    @Published var index = 0
    @Published var isPlaying = false
    @Published var isLoading = false
    /// Live position lives on its OWN observable. As a @Published on Player it
    /// re-rendered every screen observing the player four times a second —
    /// Home, Artist, the whole shell — which is exactly the lag that showed.
    let clock = PlaybackClock()
    var currentTime: Double {
        get { clock.currentTime }
        set { clock.currentTime = newValue }
    }
    @Published var duration = 0.0

    /// Broadcasts that are on air, so the screens can mark them: nothing else
    /// about such an item says what it is, and there is no time to show for
    /// something that is only ever wherever it is now.
    @Published private(set) var liveBroadcasts: Set<String> = []
    /// When each broadcast was last picked up again, so a failing one cannot loop.
    private var liveRestartedAt: [String: Date] = [:]

    var isCurrentLive: Bool {
        guard let id = current?.videoId else { return false }
        return liveBroadcasts.contains(id)
    }

    /// "Play this a few times": how many more times round before the queue goes
    /// on, and the repeat mode to put back when it does.
    @Published private(set) var repeatTimesLeft = 0
    private var repeatModeBeforeCount: RepeatMode = .off

    /// What SponsorBlock says is not music in whatever is playing, and how much
    /// of it has been jumped so far — the lyrics are timed to the song, so they
    /// have to be told about time that never played.
    private var sponsorSegments: [SponsorBlock.Segment] = []
    private var sponsorTask: Task<Void, Never>?
    /// The last stretch jumped, so a clock that reports the old second once more
    /// while the seek lands cannot count the same jump twice.
    private var lastSponsorSkip: (end: Double, at: Date)?
    @Published private(set) var sponsorSkipped = 0.0
    @Published var showFullPlayer = false

    /// Opens the full player. Through a transaction with animations off, so
    /// the cover does not slide itself up: the player fades in on its own,
    /// and the two motions together — the cover's slide and the player's own
    /// arrival — were a screen full of things moving separately.
    func openFullPlayer() {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { showFullPlayer = true }
    }

    /// How far the full player sits below its open position, in points.
    ///
    /// Zero is fully open; a screen height is fully away. It lives here rather
    /// than inside the player's own view because the mini player drags it open
    /// — one finger movement, two views, and they cannot share a number that
    /// belongs privately to one of them.
    @Published var sheetDrag: CGFloat = 0

    @Published var lastError: String?

    @Published var isShuffled = false
    @Published var repeatMode: RepeatMode = .off
    @Published var favorites: Set<String> = []
    /// Full tracks for the Favorites tab (works offline and signed out).
    @Published var favoriteTracks: [Track] = []
    /// Seed color for the player's dynamic gradient (from album art; amber fallback).
    @Published var artColor: Color = Blaze.amber

    /// Order before shuffle, so toggling shuffle off restores it.
    private var originalQueue: [Track] = []

    var current: Track? { queue.indices.contains(index) ? queue[index] : nil }
    var hasTrack: Bool { current != nil }

    /// The song after this one, when the queue has one. What the Video design
    /// opens ahead so a skip does not start its picture from nothing.
    var upNext: Track? {
        queue.indices.contains(index + 1) ? queue[index + 1] : nil
    }

    /// How many seconds of the song are in hand beyond where it is playing.
    ///
    /// Read, not published: it is set on the same tick as the position, and
    /// everything watching the player is drawn again for that tick anyway.
    /// A second announcement for the same moment would only draw it all twice.
    private(set) var bufferedAhead: TimeInterval = 0

    /// Enough of the song in hand that the picture can start taking the line
    /// without the song running dry. Android's player waits for the music to be
    /// comfortable before the picture fetches anything, for the same reason.
    static let comfortableAhead: TimeInterval = 6

    /// Whether the picture may start fetching now: the song is not still being
    /// opened, and either it is paused — nothing to compete with — or it has
    /// enough in hand. A broadcast never has much in hand and is let through.
    var songComfortable: Bool {
        !isLoading && (!isPlaying || isCurrentLive || bufferedAhead >= Self.comfortableAhead)
    }

    /// Waits until the song is comfortable, giving up after a while so a slow
    /// line still gets its picture eventually rather than never.
    func waitUntilSongComfortable(upTo seconds: TimeInterval = 30) async {
        let deadline = Date().addingTimeInterval(seconds)
        while !songComfortable, Date() < deadline {
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    private static func bufferedAhead(of item: AVPlayerItem?, at time: CMTime) -> TimeInterval {
        guard let item, time.isNumeric else { return 0 }
        let now = time.seconds
        for value in item.loadedTimeRanges {
            let range = value.timeRangeValue
            let start = range.start.seconds, end = range.end.seconds
            guard start.isFinite, end.isFinite else { continue }
            if start <= now + 0.5, end > now { return end - now }
        }
        return 0
    }
    var progress: Double {
        // A position that is not a number — a player asked for its time
        // before it has one answers with one — would put a width that is not
        // a number on the bar, which then draws whatever it drew last.
        guard duration > 0, currentTime.isFinite, duration.isFinite else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }

    private var avPlayer: AVPlayer?
    private var timeObserver: Any?
    private var volumeObs: NSKeyValueObservation?
    /// Whether the silence is what stopped the music.
    private var pausedByMute = false
    private var statusObs: NSKeyValueObservation?
    private var rateObs: NSKeyValueObservation?
    private var isSeeking = false
    /// Crossfade needs a second player: one AVPlayer holds one item, so the
    /// outgoing song keeps playing on this one while the new song starts.
    private var fadePlayer: AVPlayer?
    private var fadeTimer: Timer?
    /// True while a crossfade is running, so the normal end-of-track handler
    /// doesn't also try to advance.
    private var crossfading = false
    /// The next track, already built and buffered but paused. Swapping to this
    /// on end is what removes the gap — loading from scratch is the gap.
    private var preparedPlayer: AVPlayer?
    /// The REAL length of the prepared / crossfading track. AVPlayer misreads
    /// this fragmented MP4 by roughly 2×, so the true duration has to travel
    /// with the player we hand over to — reading it back off AVPlayer gives the
    /// doubled figure, and the song then runs past its end into silence.
    private var preparedDuration: Double = 0
    private var fadeDuration: Double = 0
    private var preparedIndex: Int?
    /// Which song the prepared player holds. The queue can be reordered
    /// underneath an index — a song dragged in ahead, one removed — and a
    /// handover that only checked the index would play the wrong song.
    private var preparedVideoId: String?
    private var endHandled = false
    private var artwork: MPMediaItemArtwork?
    /// The same cover, as a picture, for a screen that wants it at once —
    /// the design previews showed black while they fetched a size of their
    /// own that nothing had cached, with this already in hand.
    @Published private(set) var artworkImage: UIImage?

    init() {
        configureSession()
        setupRemoteCommands()
        Task { @MainActor [weak self] in
            CastSession.shared.onEnded = { [weak self] in self?.castSongEnded() }
            CastSession.shared.onStoppedThere = { [weak self] in self?.castStoppedThere() }
        }
        loadFavorites()
        restoreModes()
        restoreQueue()
        observeRouteChanges()
        observeInterruptions()
        observeVolume()
        NotificationCenter.default.addObserver(
            forName: .blazifyAudioPrefsChanged, object: nil, queue: .main,
        ) { [weak self] _ in self?.applyAudioPrefs() }
        // Backgrounding is the moment worth persisting the position.
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            self?.saveQueue()
            self?.backgroundedAt = Date()
        }
        // Back after a long spell away: start the network side afresh before
        // anything is asked of it, as opening the app does. Coming back after
        // a few hours used to mean every song failing until the app was closed.
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            guard let self, let away = self.backgroundedAt else { return }
            self.backgroundedAt = nil
            guard Date().timeIntervalSince(away) >= 10 * 60 else { return }
            self.lastFreshStart = Date()
            YouTube.freshStart()
        }
        // The phone's media services restarted underneath us, which happens
        // after long spells in the background. Every audio object made before
        // is dead from that moment: the session's setup is gone, and the
        // players fail whatever they are given. Apple's answer is to set the
        // session up again and build the players anew — what closing and
        // reopening the app did by accident.
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main,
        ) { [weak self] _ in self?.mediaServicesWereReset() }
        // Being killed. A music app that is playing is not suspended, so when
        // it is swiped away this is called, and it matters: the equaliser's
        // tap is in the middle of rendering, and a process cut off there
        // leaves the hardware repeating whatever was last in its buffer — a
        // short burst of noise at the moment of closing. Stop, and hand the
        // session back, before that can happen.
        NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            self?.saveQueue()
            self?.avPlayer?.pause()
            self?.avPlayer?.replaceCurrentItem(with: nil)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        Task { await syncFavorites() }
        // Another account in use: its liked songs come in, and the last one's go.
        NotificationCenter.default.addObserver(
            forName: .blazifyAccountChanged, object: nil, queue: .main,
        ) { [weak self] _ in
            guard let self else { return }
            Task { await self.syncFavorites() }
        }
        Task { @MainActor in
            ListenTogether.shared.onRemote = { [weak self] action in
                self?.applyRemote(action)
            }
        }
        // Whose item ended, not merely that one did.
        //
        // Registered against every item in the process, this fired for anything
        // in the application that reaches an end — and the music video behind
        // the Video Art design is an AVPlayerItem like any other. Three or four
        // minutes into a song, the video would finish, this would read it as the
        // song finishing, and the queue would walk on to another track with
        // nobody having touched anything. The prepared gapless item would have
        // done the same.
        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main,
        ) { [weak self] note in
            guard let self,
                  let ended = note.object as? AVPlayerItem,
                  ended === self.avPlayer?.currentItem
            else { return }
            self.trackEnded()
        }
    }

    // MARK: - Persistence of the session

    private struct SavedQueue: Codable {
        let tracks: [Track]
        let index: Int
        let position: Double
        /// The radio filling the queue and where it had got to, so after a
        /// restart it goes on paging that radio. Optional: older saves lack them.
        var radioSeed: Track?
        var radioContinuation: String?
        var radioTapped: Track?
        var radioSeedsUsed: [String]?
    }

    /// Settings → Player → Remember the queue.
    private func saveQueue() {
        guard PlaybackPrefs.shared.persistentQueue else { return }
        let saved = SavedQueue(tracks: queue, index: index, position: currentTime,
                               radioSeed: radioSeed, radioContinuation: radioContinuation,
                               radioTapped: radioTapped, radioSeedsUsed: Array(radioSeedsUsed))
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: "savedQueue")
        }
    }

    /// Restores the queue paused at where you left off — never auto-playing,
    /// which would start music the moment the app opens.
    private func restoreQueue() {
        guard PlaybackPrefs.shared.persistentQueue,
              let data = UserDefaults.standard.data(forKey: "savedQueue"),
              let saved = try? JSONDecoder().decode(SavedQueue.self, from: data),
              !saved.tracks.isEmpty else { return }
        queue = saved.tracks
        originalQueue = saved.tracks
        index = min(max(saved.index, 0), saved.tracks.count - 1)
        // The radio goes on where it was: its next page, and when it runs out a
        // radio of the song the queue was started from. A save from before
        // these were kept falls back on the queue's first song, which is the
        // one a song's radio queue was started from.
        resetRadio(tapped: saved.radioTapped ?? saved.tracks.first)
        if let seed = saved.radioSeed {
            radioSeed = seed
            radioContinuation = saved.radioContinuation
        }
        radioSeedsUsed = Set(saved.radioSeedsUsed ?? [])
        resumePosition = saved.position
        resumeVideoId = saved.tracks[index].videoId
        // Fill the transport in now so the slider and times aren't blank before
        // the first tap.
        if let track = current {
            duration = Downloads.shared.duration(for: track.videoId) ?? track.duration
            currentTime = saved.position
        }
    }

    /// Where a restored session left off, applied once the stream is ready.
    ///
    /// It belongs to one song. Somebody who reopens the app and, without
    /// touching the restored song, plays a different one must not have that
    /// song start at the old one's position — so the id is kept and checked.
    private var resumePosition: Double = 0
    private var resumeVideoId: String?
    /// Set when the load was triggered by the user pressing play, so the stream
    /// starts as soon as it's seeked instead of needing a second press.
    private var playWhenReady = false

    private func saveModes() {
        guard PlaybackPrefs.shared.rememberShuffleRepeat else { return }
        UserDefaults.standard.set(isShuffled, forKey: "shuffleOn")
        UserDefaults.standard.set(repeatMode.rawValue, forKey: "repeatMode")
    }

    private func restoreModes() {
        guard PlaybackPrefs.shared.rememberShuffleRepeat else { return }
        isShuffled = UserDefaults.standard.bool(forKey: "shuffleOn")
        repeatMode = RepeatMode(rawValue: UserDefaults.standard.integer(forKey: "repeatMode")) ?? .off
    }

    /// Settings → Player → Resume on Bluetooth: start again when headphones or
    /// a speaker reconnect, which iOS reports as an route change.
    /// Audio interruptions (a call, Siri) and iOS pausing us. Without this the
    /// transport keeps claiming it's playing after the system has stopped us.
    /// Settings → Player → Pause when muted.
    ///
    /// iOS has no "device volume is zero" notification, but the audio session
    /// publishes its output volume, so the change can be watched directly.
    /// Whether we paused for this reason is remembered, so turning the sound
    /// back up only resumes what the silence stopped — not something paused by
    /// hand ten minutes earlier.
    private func observeVolume() {
        volumeObs = AVAudioSession.sharedInstance().observe(
            \.outputVolume, options: [.new],
        ) { [weak self] session, _ in
            DispatchQueue.main.async {
                guard let self, PlaybackPrefs.shared.pauseOnMute else { return }
                if session.outputVolume <= 0.001 {
                    if self.isPlaying {
                        self.pausedByMute = true
                        self.pause()
                    }
                } else if self.pausedByMute {
                    self.pausedByMute = false
                    self.resume()
                }
            }
        }
    }

    private func observeInterruptions() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main,
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            // The TV or speaker plays on through a call on the phone.
            if self.isCastingNow { return }
            switch type {
            case .began:
                self.isPlaying = false
                self.updateNowPlaying()
            case .ended:
                let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
                    .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
                guard options.contains(.shouldResume) else { return }
                // The session goes inactive during an interruption; it has to be
                // reactivated before the player will make sound again.
                try? AVAudioSession.sharedInstance().setActive(true)
                self.avPlayer?.play()
                self.avPlayer?.rate = Float(PlaybackPrefs.shared.speed)
            @unknown default:
                break
            }
        }
    }

    private func observeRouteChanges() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main,
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
            switch reason {
            case .oldDeviceUnavailable:
                // Headphones or a speaker went away — iOS pauses us, so the
                // transport must stop claiming it's playing.
                self.avPlayer?.pause()
                self.isPlaying = false
                self.updateNowPlaying()
            case .newDeviceAvailable:
                guard PlaybackPrefs.shared.resumeOnBluetooth,
                      self.hasTrack, !self.isPlaying else { return }
                self.toggle()
            default:
                break
            }
        }
    }

    // MARK: - Queue control

    func play(_ tracks: [Track], startAt: Int) {
        // A new choice gets a clean slate, whatever failed before it.
        failedInARow = 0
        // A newer queue: late answers for the one before are dropped (QueueTap.swift).
        QueueTap.current += 1
        originalQueue = tracks
        queue = tracks
        index = startAt
        resetRadio(tapped: tracks.indices.contains(startAt) ? tracks[startAt] : nil)
        if isShuffled { applyShuffle() }
        loadCurrent()
    }

    /// Start one song and build a radio behind it.
    ///
    /// For a song chosen on its own — from search, or from a shelf with nothing
    /// around it — the queue would otherwise be one track long. The radio that
    /// rescues that only runs once the queue empties, so the related tracks get
    /// fetched at the exact moment the song ends, which is heard as a stop.
    ///
    /// Playing the results list instead is worse: search for a song and every
    /// result is a version of that same song, so the queue fills with its own
    /// remixes rather than anything to listen to next.
    ///
    /// So: play it now, and fill in behind it while it plays.
    func playWithRadio(_ track: Track) {
        // Set before the song starts, so the carry-on below waits for this
        // radio instead of fetching one of its own for the same song.
        let fills = PlaybackPrefs.shared.autoplay && PlaybackPrefs.shared.autoRadioQueue
            && !LocalMusic.isLocal(track.videoId) && !track.videoId.isEmpty
        if fills { queueLoading = true }
        play([track], startAt: 0)
        guard fills else { return }
        let token = QueueTap.current

        Task { @MainActor in
            defer { self.queueLoading = false }
            var page = await self.radioFirstPage(for: track)
            VideoArtLog.note("radio \(track.videoId): request 1 brought \(page.tracks.count) songs")
            if page.tracks.isEmpty {
                // One more try: a slow or dropped answer left the queue one song long,
                // and then it only filled once that song had ended.
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                page = await self.radioFirstPage(for: track)
            }
            let fresh = page.tracks
            // The person may have moved on to another song while this was in flight;
            // songs like the old one would not belong behind the new one.
            guard !self.isLateAnswer(token, for: track.videoId) else { return }
            guard self.hasTrack else {
                VideoArtLog.note("radio \(track.videoId): arrived while nothing was loaded, \(fresh.count) not added")
                return
            }
            guard self.current?.videoId == track.videoId else {
                VideoArtLog.note("radio \(track.videoId): moved on, \(fresh.count) not added")
                return
            }
            // This song's radio is the queue's from here on: later songs come from
            // its next pages, not from a new radio for whatever is last.
            if !fresh.isEmpty { self.adoptRadio(seed: track, continuation: page.continuation) }
            // What is already queued stays (a Play next, an Add to queue made meanwhile);
            // the radio goes after it, without repeats. It used to be dropped whenever the
            // queue was no longer exactly this one song.
            let add = self.radioSongsToAdd(fresh, seed: track, refill: false)
            VideoArtLog.note("radio \(track.videoId): \(fresh.count) found, \(add.count) added to \(self.queue.count)")
            guard !add.isEmpty else { return }
            self.queue.append(contentsOf: add)
            self.originalQueue = self.queue
            self.saveQueue()
        }
    }

    /// A song started from a result that gave no length (a top result, a Home
    /// shelf) carried none for its whole stay in the queue, while every song
    /// after it came with one. Once it plays the player knows the real length,
    /// so the queue gets it too. By id, not by place, so a length can never
    /// land on the song next to it; and only where there was none.
    /// Called only with a length that can be trusted: the stream's own, a
    /// downloaded or kept file's recorded one. It also puts right a length the
    /// queue already held that was wrong.
    private func noteLength(_ seconds: Double, for videoId: String) {
        func wrong(_ t: Track) -> Bool { t.videoId == videoId && abs(t.duration - seconds) > 3 }
        guard seconds > 0, seconds.isFinite, !videoId.isEmpty, queue.contains(where: wrong) else { return }
        func filled(_ t: Track) -> Track {
            guard wrong(t) else { return t }
            return Track(videoId: t.videoId, title: t.title, artist: t.artist, thumbnail: t.thumbnail,
                         duration: seconds, artistId: t.artistId, explicit: t.explicit, video: t.video,
                         videoType: t.videoType, setVideoId: t.setVideoId)
        }
        queue = queue.map(filled)
        originalQueue = originalQueue.map(filled)
    }

    // MARK: - Carrying on with similar songs

    /// A queue is still being filled in behind its first song (a radio on its
    /// way): its one song so far is not the end of it.
    private var queueLoading = false
    /// A list running out is being carried on with similar songs; one request
    /// at a time.
    private var continuingWithSimilar = false
    /// An album, a playlist or a list from the library has an end, and reaching
    /// it used to mean the music stopped while the next songs were looked for.
    /// With Similar content on (Autoplay and Start a radio, both on by
    /// default), more songs join the end of the queue three songs before it,
    /// and again each time the end comes near, as YouTube Music does. Not while
    /// a queue is still loading, on repeat, on a live station or in Listen
    /// Together. Where the songs come from is `fetchRadioSongs`.
    private func maybeContinueWithSimilar() {
        let prefs = PlaybackPrefs.shared
        guard prefs.autoplay, prefs.autoRadioQueue,
              !queueLoading, !continuingWithSimilar,
              repeatMode == .off,
              !queue.isEmpty, queue.count - index <= 3,
              let current, !liveBroadcasts.contains(current.videoId) else { return }
        let lastQueued = queue.last?.videoId
        continuingWithSimilar = true
        // A guest follows the host's queue, and the host's own choice is
        // what the room hears.
        fetchRadioSongs(notInRoom: true) { add in
            self.continuingWithSimilar = false
            // The person may have started something else meanwhile; then this
            // is not wanted.
            guard let add, !add.isEmpty, self.hasTrack, self.queue.last?.videoId == lastQueued else { return }
            self.queue.append(contentsOf: add)
            self.originalQueue.append(contentsOf: add)
            self.saveQueue()
            // The song playing may be the last one, already past the point
            // where the next is made ready; now there is a next to get ready.
            self.prefetchNext()
            VideoArtLog.note("queue ran low: carrying on with \(add.count) songs like \(self.radioSeed?.videoId ?? "?")")
        }
    }

    // MARK: - The radio behind the queue

    /// The song whose radio is filling this queue, and the key to that radio's
    /// next page.
    ///
    /// A queue used to grow by starting a new radio from whatever song was
    /// last in it, every fifty songs or so. Each new radio began where the
    /// last had drifted furthest, so a Hindi song's queue walked on to Nepali
    /// pop, then to bhajans. Now the same radio is paged for as long as it
    /// goes on, which is hundreds of songs.
    private var radioSeed: Track?
    private var radioContinuation: String?
    /// The song this queue was started from.
    private var radioTapped: Track?
    /// Songs played to the end or liked while this queue plays: the listener
    /// chose to keep them, so a new radio may start from one of them. Newest last.
    private var radioAnchors: [Track] = []
    /// Songs whose radio this queue has already asked for.
    private var radioSeedsUsed: Set<String> = []
    /// Requests in a row that brought nothing, so a radio that cannot be
    /// reached is given up on rather than asked for forever.
    private var radioFailures = 0

    /// A new queue: nothing of the old one's radio carries over.
    private func resetRadio(tapped: Track?) {
        radioSeed = nil
        radioContinuation = nil
        radioSeedsUsed = []
        radioAnchors = []
        radioFailures = 0
        radioTapped = tapped.flatMap { canSeedRadio($0) ? $0 : nil }
    }

    /// This song's radio now fills the queue.
    private func adoptRadio(seed: Track, continuation: String?) {
        radioSeed = seed
        radioContinuation = continuation
        radioSeedsUsed.insert(seed.videoId)
        radioFailures = 0
    }

    /// A song with a radio: an imported file or a station has none.
    private func canSeedRadio(_ track: Track) -> Bool {
        !track.videoId.isEmpty && !LocalMusic.isLocal(track.videoId) && !liveBroadcasts.contains(track.videoId)
    }

    /// A song of this queue was played to its end, or liked: one a new radio
    /// may start from.
    private func noteRadioAnchor(_ track: Track) {
        guard canSeedRadio(track), queue.contains(where: { $0.videoId == track.videoId }) else { return }
        radioAnchors.removeAll { $0.videoId == track.videoId }
        radioAnchors.append(track)
        if radioAnchors.count > 30 { radioAnchors.removeFirst(radioAnchors.count - 30) }
    }

    /// Which radio the next songs come from: the next page of the one already
    /// filling the queue; once that has run out, the radio of the song the
    /// queue was started from; then of the newest song played through or liked.
    /// Never simply the last song queued. Only when every one of those has had
    /// its turn does the song playing seed one.
    private func nextRadioRequest() -> (seed: Track, continuation: String?)? {
        if let seed = radioSeed, let next = radioContinuation { return (seed, next) }
        if let tapped = radioTapped, !radioSeedsUsed.contains(tapped.videoId) { return (tapped, nil) }
        if let anchor = radioAnchors.last(where: { !radioSeedsUsed.contains($0.videoId) }) { return (anchor, nil) }
        if let current, canSeedRadio(current), !radioSeedsUsed.contains(current.videoId) { return (current, nil) }
        return nil
    }

    /// Fetches the next songs for this queue and hands over the ones to add —
    /// none when there are none — or nil when a newer queue has replaced this
    /// one meanwhile. A page that is all songs already queued is followed by
    /// the next one, a few times at most.
    private func fetchRadioSongs(notInRoom: Bool = false, _ done: @escaping ([Track]?) -> Void) {
        let token = QueueTap.current
        Task { @MainActor in
            if notInRoom, ListenTogether.shared.state == .inRoom {
                done([])
                return
            }
            var add: [Track] = []
            var tries = 0
            while add.isEmpty, tries < 3, let request = self.nextRadioRequest() {
                tries += 1
                let page: YouTube.RadioPage
                if let continuation = request.continuation {
                    page = await YouTube.radioPage(playlistId: "RDAMVM" + request.seed.videoId,
                                                   continuation: continuation)
                } else {
                    page = await self.radioFirstPage(for: request.seed)
                }
                guard QueueTap.current == token else {
                    done(nil)
                    return
                }
                if page.tracks.isEmpty, page.continuation == nil {
                    // Nothing came back: most likely no connection. The same
                    // request is tried again with the next song, and given up
                    // on after a second miss so another seed can have a turn.
                    self.radioFailures += 1
                    VideoArtLog.note("radio \(request.seed.videoId): page came back empty (\(self.radioFailures) in a row)")
                    if self.radioFailures >= 2 {
                        self.radioFailures = 0
                        if request.continuation != nil {
                            self.radioContinuation = nil
                        } else {
                            self.radioSeedsUsed.insert(request.seed.videoId)
                        }
                    }
                    break
                }
                self.adoptRadio(seed: request.seed, continuation: page.continuation)
                add = self.radioSongsToAdd(page.tracks, seed: request.seed, refill: true)
                VideoArtLog.note("radio \(request.seed.videoId): \(request.continuation == nil ? "first page" : "next page") brought \(page.tracks.count), \(add.count) new")
            }
            done(add)
        }
    }

    /// Songs heard this recently are left out when a list is carried on.
    private static let similarSkipHeard: TimeInterval = 6 * 60 * 60

    /// What of a radio page joins the queue: never a song already in the queue
    /// or twice in one batch (pages of one radio overlap by about half), and
    /// never a blocked artist — on the first page too, which used to let them
    /// through. A carry-on (`refill`) also applies the content settings and
    /// drops songs heard in the last few hours when enough are left to keep
    /// playing.
    /// On the main actor: the blocked-artist list lives there.
    @MainActor
    private func radioSongsToAdd(_ fresh: [Track], seed: Track, refill: Bool) -> [Track] {
        let queued = Set(queue.map(\.videoId))
        var unique = Set<String>()
        var songs = fresh.filter {
            !$0.videoId.isEmpty && $0.videoId != seed.videoId
                && !queued.contains($0.videoId) && unique.insert($0.videoId).inserted
        }.withoutBlockedArtists()
        guard refill else { return songs }
        songs = ContentPrefs.filtered(songs)
        songs = withoutClips(songs, seed: seed)
        let since = Date().addingTimeInterval(-Self.similarSkipHeard)
        let heardLately = Set(PlayHistory.events.filter { $0.at >= since }.map(\.videoId))
        // Only drop the songs heard lately when enough are left to keep playing.
        let notHeard = songs.filter { !heardLately.contains($0.videoId) }
        return notHeard.count >= 5 ? notHeard : songs
    }

    /// In the songs Blazify picks to carry a queue on: no 30-second clips
    /// behind a full-length song, and no "Trending Version" cuts — both turn up
    /// on later radio pages and sound like a skip. Left as they were when fewer
    /// than five songs would remain, so the queue never runs dry over it.
    private func withoutClips(_ songs: [Track], seed: Track) -> [Track] {
        // The queue's figure for the seed: a tapped song often arrives without a
        // length, and the player fills it in once it plays.
        let seedLength = queue.first { $0.videoId == seed.videoId && $0.duration > 0 }?.duration ?? seed.duration
        let kept = songs.filter { song in
            if song.title.range(of: "trending version", options: .caseInsensitive) != nil { return false }
            if seedLength > 120, song.duration > 0, song.duration < 90 { return false }
            return true
        }
        return kept.count >= 5 ? kept : songs
    }

    /// The first page of a song's radio: YouTube's own (what YouTube Music and
    /// Blazify on Android queue), else the songs on its Related page.
    private func radioFirstPage(for track: Track) async -> YouTube.RadioPage {
        var page = await YouTube.radioPage(playlistId: "RDAMVM" + track.videoId)
        page.tracks = page.tracks.filter { !$0.videoId.isEmpty && $0.videoId != track.videoId }
        if !page.tracks.isEmpty { return page }
        // Says why a song ended up playing alone, with nothing to skip to.
        VideoArtLog.note("queue request for \(track.videoId) (radio) came back with no songs: trying its related songs")
        // The Related page also lists "Other performances": remixes, covers and
        // live clips of this same song, which would play it again and again.
        let core = Self.titleCore(track.title)
        let related = await YouTube.related(videoId: track.videoId)
            .flatMap(\.items)
            .filter { $0.browseId == nil }
            .map(\.asTrack)
            .filter { !$0.videoId.isEmpty && $0.videoId != track.videoId }
            .filter { core.count < 4 || !Self.titleCore($0.title).contains(core) }
        if related.isEmpty { VideoArtLog.note("queue request for \(track.videoId) (related) came back with no songs") }
        return YouTube.RadioPage(tracks: related, continuation: nil, seed: nil)
    }

    /// A title without what versions add to it — "(Remix)", "[Live]",
    /// "- Slowed", "| Indian Idol", "ft. …" — to tell another take of the same
    /// song.
    private static func titleCore(_ title: String) -> String {
        var core = title.lowercased()
        for mark in [" (", " [", " - ", " | ", " ft.", " feat"] {
            if let cut = core.range(of: mark) { core = String(core[..<cut.lowerBound]) }
        }
        return core.trimmingCharacters(in: .whitespaces)
    }

    /// Advance if there's somewhere to go. Returns false at the end of the
    /// queue so the caller can stop rather than sit there looking like it plays.
    @discardableResult
    func next(auto: Bool = false) -> Bool {
        // Moved on by hand: the count belonged to the song that was playing.
        if !auto {
            repeatCurrentSong(times: 0)
            if index < queue.count - 1 || repeatMode == .all { noteSkip() }
        }
        if index < queue.count - 1 {
            // The next song's player is built and buffering from the moment
            // this one is safely ahead, so a skip by hand starts it on the
            // spot. It used to be built only for the last ten seconds and
            // used only when the song ended by itself; a skip threw it away
            // and started from nothing — a new connection, a buffer, three
            // seconds of silence after a tap.
            if !auto, adoptPreparedPlayer(byHand: true) { return true }
            index += 1
            loadCurrent()
            return true
        } else if repeatMode == .all {
            index = 0
            loadCurrent()
            return true
        }
        return false
    }

    /// The listener moved on to another song within half a minute: noted in
    /// the skip log for the queue to learn from later (SkipLog.swift). Moving
    /// back a song, a broken song skipped by the player and Blaze Together do
    /// not count.
    private func noteSkip() {
        guard let track = current, !track.videoId.isEmpty else { return }
        let played = currentTime
        guard played < SkipLog.skipBefore else { return }
        let entry = SkipEntry(songId: track.videoId, artistIds: [track.artistId].compactMap { $0 },
                              at: Int64(Date().timeIntervalSince1970 * 1000),
                              playedMs: Int64(max(played, 0) * 1000), queueIndex: index,
                              seedId: radioSeed?.videoId ?? radioTapped?.videoId)
        Task { @MainActor in
            guard ListenTogether.shared.state != .inRoom else { return }
            SkipLog.shared.record(entry)
        }
    }

    // MARK: - Shuffle / repeat / favorite

    func toggleShuffle() {
        defer { saveModes() }
        isShuffled.toggle()
        guard let cur = current else { return }
        if isShuffled {
            applyShuffle()
        } else {
            queue = originalQueue
            index = originalQueue.firstIndex(of: cur) ?? 0
        }
    }

    /// Keep the current track, shuffle everything else after it.
    private func applyShuffle() {
        guard let cur = current else { return }
        var rest = queue
        rest.removeAll { $0 == cur }
        rest.shuffle()
        queue = [cur] + rest
        index = 0
    }

    func cycleRepeat() {
        defer { saveModes() }
        // Setting the repeat mode by hand is the last word on it, so a count of
        // times left stops rather than quietly undoing the choice later.
        repeatTimesLeft = 0
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    func toggleFavorite() {
        guard let track = current else { return }
        setFavorite(track, liked: !favorites.contains(track.videoId))
    }

    /// Optimistic local toggle, mirrored to the YouTube library when signed in
    /// (and reverted if the call fails). The whole track is kept so the
    /// Favorites tab works offline and signed out.
    func setFavorite(_ track: Track, liked: Bool) {
        // Settings → Player: save it offline the moment it's favourited.
        if liked, PlaybackPrefs.shared.autoDownloadOnLike {
            Downloads.shared.download(track)
        }
        Task { await LastFM.shared.love(track, loved: liked) }
        let id = track.videoId
        apply(track, liked: liked)
        if liked { noteRadioAnchor(track) }
        guard Auth.shared.isLoggedIn else { return }
        Task {
            let ok = await YouTube.rateSong(videoId: id, like: liked)
            if !ok {
                await MainActor.run { self.apply(track, liked: !liked) }
            }
        }
    }

    private func apply(_ track: Track, liked: Bool) {
        if liked {
            favorites.insert(track.videoId)
            if !favoriteTracks.contains(where: { $0.videoId == track.videoId }) {
                favoriteTracks.insert(track, at: 0)
            }
        } else {
            favorites.remove(track.videoId)
            favoriteTracks.removeAll { $0.videoId == track.videoId }
        }
        saveFavorites()
    }

    var isCurrentFavorite: Bool {
        guard let id = current?.videoId else { return false }
        return favorites.contains(id)
    }

    /// Pull the account's Liked songs so hearts reflect the real library.
    ///
    /// The songs brought in this way are remembered, along with whose they
    /// were. When the account in use is a different one, the last account's
    /// come out before this one's go in, so two accounts' likes never mix.
    /// Songs favourited here by hand are never taken out.
    func syncFavorites() async {
        guard Auth.shared.isLoggedIn else { return }
        let owner = Auth.shared.currentAccountKey ?? ""
        let liked = await YouTube.likedSongs()
        await MainActor.run {
            // Asked for an account that has since been switched away from:
            // the newer sync speaks for the account in use.
            guard Auth.shared.currentAccountKey == owner else { return }
            let defaults = UserDefaults.standard
            if defaults.string(forKey: Self.syncedOwnerKey) != owner {
                self.dropSyncedFavorites()
                defaults.set(owner, forKey: Self.syncedOwnerKey)
            }
            guard !liked.isEmpty else { return }
            var synced = Set(defaults.stringArray(forKey: Self.syncedIdsKey) ?? [])
            for track in liked where !self.favorites.contains(track.videoId) {
                self.favorites.insert(track.videoId)
                self.favoriteTracks.append(track)
                synced.insert(track.videoId)
            }
            defaults.set(Array(synced), forKey: Self.syncedIdsKey)
            self.saveFavorites()
        }
    }

    /// Whose liked songs the synced favourites are, and which ones they are.
    private static let syncedOwnerKey = "favoritesSyncedAccount"
    private static let syncedIdsKey = "favoritesSyncedIds"

    /// Take out every favourite that only came in from an account's likes.
    private func dropSyncedFavorites() {
        let synced = Set(UserDefaults.standard.stringArray(forKey: Self.syncedIdsKey) ?? [])
        UserDefaults.standard.removeObject(forKey: Self.syncedIdsKey)
        guard !synced.isEmpty else { return }
        favorites.subtract(synced)
        favoriteTracks.removeAll { synced.contains($0.videoId) }
        saveFavorites()
    }

    private func saveFavorites() {
        guard let data = try? JSONEncoder().encode(favoriteTracks) else { return }
        UserDefaults.standard.set(data, forKey: "favoriteTracks")
    }

    private func loadFavorites() {
        guard let data = UserDefaults.standard.data(forKey: "favoriteTracks"),
              let saved = try? JSONDecoder().decode([Track].self, from: data) else { return }
        favoriteTracks = saved
        favorites = Set(saved.map(\.videoId))
    }

    /// Log the play so Trending, Stats and History all have something to read.
    private func countPlay(_ track: Track) {
        PlayHistory.record(track)
        repairArtist(track)
    }

    /// Songs whose artist has been asked for once this run (`repairArtist`).
    private var artistRepairsAsked: Set<String> = []

    /// A song saved with a length or "Played" as its artist (signed in, an
    /// artist page's video rows start with those, and older versions read them
    /// as the artist) gets its real artists the next time it plays, asked once
    /// from the song's own queue, and they are put right in the queue, Liked
    /// and the history.
    private func repairArtist(_ track: Track) {
        let artist = track.artist.trimmingCharacters(in: .whitespaces)
        guard !track.videoId.isEmpty, !LocalMusic.isLocal(track.videoId),
              artist.isEmpty || ArtistNames.isRowLabel(artist),
              artistRepairsAsked.insert(track.videoId).inserted else { return }
        let id = track.videoId
        Task { @MainActor in
            guard let real = await YouTube.radioPage(playlistId: "RDAMVM" + id, videoId: id).seed else { return }
            let name = real.artist.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !ArtistNames.isRowLabel(name) else { return }
            self.renameArtist(of: id, to: name, artistId: real.artistId)
        }
    }

    private func renameArtist(of id: String, to artist: String, artistId: String?) {
        func fixed(_ t: Track) -> Track {
            guard t.videoId == id else { return t }
            return Track(videoId: t.videoId, title: t.title, artist: artist, thumbnail: t.thumbnail,
                         duration: t.duration, artistId: artistId ?? t.artistId, explicit: t.explicit,
                         video: t.video, videoType: t.videoType, setVideoId: t.setVideoId)
        }
        queue = queue.map(fixed)
        originalQueue = originalQueue.map(fixed)
        if favoriteTracks.contains(where: { $0.videoId == id }) {
            favoriteTracks = favoriteTracks.map(fixed)
            saveFavorites()
        }
        if let kept = PlayHistory.tracks.first(where: { $0.videoId == id }) {
            PlayHistory.update(fixed(kept))
        }
        saveQueue()
        updateNowPlaying()
    }

    /// Jump to a specific queue position (from the Queue screen).
    /// Drag-to-reorder from the queue. The playing song keeps playing: its index
    /// just follows it to wherever it ended up.
    func moveInQueue(from offsets: IndexSet, to destination: Int) {
        guard let playing = current else { return }
        queue.move(fromOffsets: offsets, toOffset: destination)
        originalQueue = queue
        if let now = queue.firstIndex(where: { $0.videoId == playing.videoId }) {
            index = now
        }
        saveQueue()
    }

    /// Remove one track. Dropping the playing song moves to what took its place.
    func removeFromQueue(at position: Int) {
        guard queue.indices.contains(position) else { return }
        let wasPlaying = position == index
        let removed = queue.remove(at: position)
        originalQueue.removeAll { $0.videoId == removed.videoId }

        if queue.isEmpty {
            avPlayer?.pause()
            isPlaying = false
            index = 0
            saveQueue()
            return
        }
        if wasPlaying {
            index = min(position, queue.count - 1)
            loadCurrent()
        } else if position < index {
            index -= 1
        }
        saveQueue()
    }

    /// Puts a song taken out of the queue back where it was (the queue's Undo). What is playing
    /// carries on: only the rows around it move.
    func restoreToQueue(_ track: Track, at position: Int) {
        let at = min(max(position, 0), queue.count)
        if queue.isEmpty {
            queue = [track]
            index = 0
        } else {
            queue.insert(track, at: at)
            if at <= index { index += 1 }
        }
        if !originalQueue.contains(where: { $0.videoId == track.videoId }) { originalQueue.append(track) }
        saveQueue()
    }

    func jump(to i: Int) {
        cancelCrossfade()
        discardPrepared()
        guard queue.indices.contains(i) else { return }
        // Going back a song is not leaving this one for something else.
        if i != index, i != index - 1 { noteSkip() }
        index = i
        loadCurrent()
    }

 /// Slot a song in right after the current one — "Play next".
    func playNext(_ track: Track) {
        guard hasTrack else {
            play([track], startAt: 0)
            return
        }
        guard !admissible([track]).isEmpty else { return }
        let at = playNextSlot()
        queue.insert(track, at: min(at, queue.count))
        originalQueue.insert(track, at: min(at, originalQueue.count))
        notePlayNextPick(track.videoId)
    }

    /// Songs picked for Play next that have not had their turn yet, oldest first.
    /// A new pick goes in behind them rather than jumping in front, so picking
    /// three songs plays them in the order they were picked.
    private var pendingPlayNextIds: [String] = []

    /// Where the next pick belongs: after the song playing and after any earlier
    /// picks still waiting behind it.
    private func playNextSlot() -> Int {
        var slot = index + 1
        var matched = 0
        while slot < queue.count, matched < pendingPlayNextIds.count,
              queue[slot].videoId == pendingPlayNextIds[matched] {
            slot += 1
            matched += 1
        }
        return slot
    }

    func notePlayNextPick(_ videoId: String) {
        pendingPlayNextIds.removeAll { $0 == videoId }
        pendingPlayNextIds.append(videoId)
    }

    /// Moves a song already in the queue up behind the one playing — what a swipe
    /// on a queue row does. Nothing is added, so it takes its turn behind the
    /// picks made before it.
    func moveToPlayNext(from: Int) {
        guard hasTrack, queue.indices.contains(from), from != index else { return }
        let track = queue[from]
        pendingPlayNextIds.removeAll { $0 == track.videoId }
        let target = playNextSlot()
        // Already standing in that spot.
        guard from != target else {
            notePlayNextPick(track.videoId)
            return
        }
        let to = from > target ? target : max(target - 1, index)
        guard from != to else {
            notePlayNextPick(track.videoId)
            return
        }
        moveInQueue(from: IndexSet(integer: from), to: from > to ? to : to + 1)
        notePlayNextPick(track.videoId)
    }

    /// Append songs to the end of the queue, starting playback if idle.
    /// Drops anything already queued when "No duplicates" is on.
    private func admissible(_ tracks: [Track]) -> [Track] {
        guard PlaybackPrefs.shared.preventDuplicates else { return tracks }
        let known = Set(queue.map(\.videoId))
        var seen = Set<String>()
        return tracks.filter {
            !known.contains($0.videoId) && seen.insert($0.videoId).inserted
        }
    }

    func addToQueue(_ tracks: [Track]) {
        let fresh = admissible(tracks)
        guard !fresh.isEmpty else { return }
        if queue.isEmpty {
            play(fresh, startAt: 0)
        } else {
            queue.append(contentsOf: fresh)
            originalQueue.append(contentsOf: fresh)
        }
    }

    /// Apply an action the room host performed.
    private func applyRemote(_ action: ListenTogether.RemoteAction) {
        switch action {
        case .play(let position):
            if duration > 0 { seekSilently(to: position) }
            avPlayer?.play()
            isPlaying = true
            updateNowPlaying()
        case .pause(let position):
            if duration > 0 { seekSilently(to: position) }
            avPlayer?.pause()
            isPlaying = false
            updateNowPlaying()
        case .seek(let position):
            seekSilently(to: position)
        case .queueNext(let track):
            playNext(track)
        case .changeTrack(let track, let position, let playing):
            guard track.videoId != current?.videoId else {
                seekSilently(to: position)
                return
            }
            queue = [track]
            index = 0
            // The room is already part-way through this song. Starting at zero
            // leaves a guest permanently behind by however long the host had
            // been playing, and nothing here corrects drift afterwards.
            joinAt = position
            joinPaused = !playing
            loadCurrent()
        }
    }

    /// Read the pending start position and forget it, so a later song does not
    /// inherit where an earlier one was joined.
    private func takeJoinAt() -> Double {
        defer { joinAt = 0 }
        // Back from a TV or speaker: the phone carries on from where it got to there.
        if let at = castResumeAt {
            castResumeAt = nil
            return at
        }
        return joinAt
    }

    /// Seek without broadcasting it back to the room.
    private func seekSilently(to seconds: Double) {
        guard let avPlayer, seconds.isFinite, seconds >= 0 else { return }
        currentTime = seconds
        avPlayer.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                      toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
    }

    // MARK: - Sleep timer

    @Published var sleepEndDate: Date?         // countdown target; nil = off
    @Published var sleepAtEndOfSong = false
 /// Stop after this many more songs (the "+/- N songs" option).
    @Published var sleepSongsRemaining: Int?
    private var sleepTimer: Timer?

    var sleepActive: Bool { sleepEndDate != nil || sleepAtEndOfSong || sleepSongsRemaining != nil }
    var sleepRemaining: TimeInterval? {
        guard let end = sleepEndDate else { return nil }
        return max(0, end.timeIntervalSinceNow)
    }

    func startSleepTimer(minutes: Int) {
        sleepAtEndOfSong = false
        sleepEndDate = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimer?.invalidate()
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let end = self.sleepEndDate else { return }
            if Date() >= end {
                self.stopForSleep()
            } else {
                self.objectWillChange.send()   // refresh the live countdown
            }
        }
    }

    func setSleepAtEndOfSong() {
        cancelSleepTimer()
        sleepAtEndOfSong = true
    }

    func startSleepAfterSongs(_ count: Int) {
        cancelSleepTimer()
        sleepSongsRemaining = max(1, count)
    }

    func cancelSleepTimer() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepEndDate = nil
        sleepAtEndOfSong = false
        sleepSongsRemaining = nil
    }

    /// Puts the player away: the song stops and the queue is emptied, so the
    /// mini player goes with it. What a downward swipe on the mini player does
    /// on Android, and now here.
    func dismissPlayback() {
        discardPlayer()
        sleepAtEndOfSong = false
        sleepSongsRemaining = nil
        cancelSleepTimer()
        queue = []
        originalQueue = []
        index = 0
        resetRadio(tapped: nil)
        duration = 0
        lastError = nil
        showFullPlayer = false
        saveQueue()
        updateNowPlaying()
    }

    private func stopForSleep() {
        cancelSleepTimer()
        if isCastingNow {
            if isPlaying { castToggle() }
            return
        }
        guard PlaybackPrefs.shared.sleepFadeOut, let player = avPlayer, isPlaying else {
            avPlayer?.pause()
            isPlaying = false
            updateNowPlaying()
            return
        }
        // Ease the volume down over five seconds rather than cutting off
        // mid-note, then restore it so the next play isn't silent.
        let startVolume = player.volume
        let steps = 25
        let interval = 5.0 / Double(steps)
        for step in 1...steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + interval * Double(step)) { [weak self] in
                guard let self, let player = self.avPlayer else { return }
                player.volume = startVolume * Float(1 - Double(step) / Double(steps))
                guard step == steps else { return }
                player.pause()
                player.volume = startVolume
                self.isPlaying = false
                self.updateNowPlaying()
            }
        }
    }

    func prev() {
        if currentTime > 3 || index == 0 {
            // Back to the top of the same song, which is not leaving it — a few
            // more times asked for still stands.
            seek(to: 0)
        } else {
            repeatCurrentSong(times: 0)
            // Offline, the nearest saved song further back (OfflinePrevious.swift).
            index = offlinePreviousIndex() ?? (index - 1)
            loadCurrent()
        }
    }

    /// Whether this broadcast may be picked up again, at most once every 30
    /// seconds — the same guard the Android service uses.
    private func allowLiveRestart(_ videoId: String) -> Bool {
        let now = Date()
        if let last = liveRestartedAt[videoId], now.timeIntervalSince(last) <= 30 { return false }
        liveRestartedAt[videoId] = now
        return true
    }

    /// Play this song `times` more times before moving on, or stop counting when
    /// `times` is zero.
    func repeatCurrentSong(times: Int) {
        guard times > 0 else {
            if repeatTimesLeft > 0 { repeatMode = repeatModeBeforeCount }
            repeatTimesLeft = 0
            return
        }
        if repeatTimesLeft == 0 { repeatModeBeforeCount = repeatMode }
        repeatTimesLeft = times
        repeatMode = .one
    }

    /// One more time round: count it, and let the queue go on once there are none left.
    private func countRepeat() {
        guard repeatTimesLeft > 0 else { return }
        repeatTimesLeft -= 1
        if repeatTimesLeft == 0 { repeatMode = repeatModeBeforeCount }
    }

    /// Advance once per track, whether triggered by the end notification or the
    /// time-observer backup.
    /// Looks for the song's video as the song starts, when the Video design is
    /// the one in use.
    ///
    /// The picture used to be looked for only when the full player was opened —
    /// a search and a stream lookup, one after the other, with the listener
    /// watching. On Android the player sheet exists all along, so its video is
    /// found during ordinary listening and is simply there when the sheet is
    /// raised. This does the same: the answer is remembered for hours, so the
    /// screen finds it waiting.
    private func warmVideoArt(for track: Track) {
        guard UserDefaults.standard.string(forKey: "playerDesign") == "video" else { return }
        let unmetered = Reachability.shared.isUnmetered
        guard unmetered || PlaybackPrefs.shared.videoOnMobile else { return }
        let height = unmetered ? 480 : 360

        guard !LocalMusic.isLocal(track.videoId), !track.videoId.isEmpty else { return }

        // Finding the address was only half of it: nothing was fetched until the
        // screen opened, so the first picture of a session still arrived seconds
        // late. This opens it too — after a couple of seconds, so the song's own
        // buffer gets the connection first, the way the Android player waits for
        // the music to be comfortable before the picture takes anything.
        Task.detached { [weak self] in
            guard let found = await SongVideos.shared.forSong(track, maxHeight: height) else { return }
            // Finding the address is two small requests; fetching the picture
            // is not, and waits until the song has some seconds in hand.
            // A short wait, not the full one: a few seconds of song in hand is
            // enough for the picture's first second to be fetched beside it.
            await self?.waitUntilSongComfortable(upTo: 4)
            await MainActor.run { VideoArtPlayers.shared.prepare(found) }
        }

        // The song after it gets its address looked up as well, so a skip does
        // not start the search over. Its own fetching waits until the screen has
        // taken this one in hand.
        if let next = queue.indices.contains(index + 1) ? queue[index + 1] : nil,
           !LocalMusic.isLocal(next.videoId), !next.videoId.isEmpty {
            Task.detached { _ = await SongVideos.shared.forSong(next, maxHeight: height) }
        }
    }

    /// What the community marked as not-the-song in this one.
    ///
    /// Nothing is asked for a file of your own or a broadcast: one has no video
    /// id for anybody to have marked, and the other has no fixed timeline to mark.
    private func refreshSponsorSegments(for videoId: String) {
        sponsorTask?.cancel()
        sponsorSegments = []
        sponsorSkipped = 0
        lastSponsorSkip = nil
        guard PlaybackPrefs.shared.sponsorBlock,
              !LocalMusic.isLocal(videoId),
              !YouTube.isLive(videoId)
        else { return }
        let categories = Set(PlaybackPrefs.shared.sponsorCategories
            .compactMap(SponsorBlock.Category.init(rawValue:)))
        guard !categories.isEmpty else { return }

        sponsorTask = Task { [weak self] in
            let found = await SponsorBlock.segments(videoId: videoId, categories: categories)
            guard !Task.isCancelled, let self else { return }
            await MainActor.run {
                // Still the same song by the time the answer arrives?
                guard self.current?.videoId == videoId else { return }
                self.sponsorSegments = found
            }
        }
    }

    /// Jump past a marked stretch the moment playback reaches it.
    private func considerSponsorSkip() {
        guard !sponsorSegments.isEmpty, isPlaying, !isSeeking else { return }
        guard let segment = SponsorBlock.segment(in: sponsorSegments, at: currentTime) else { return }
        if let last = lastSponsorSkip, last.end == segment.end,
           Date().timeIntervalSince(last.at) < 2 { return }
        lastSponsorSkip = (segment.end, Date())
        sponsorSkipped += segment.end - currentTime
        seekSilently(to: segment.end)
    }

    /// The clock stopped at the end and nothing came to say so.
    ///
    /// Advancing the queue hangs entirely off AVPlayerItemDidPlayToEndTime, and
    /// that notification does not always arrive. The end time is set from the
    /// catalogue's own approxDurationMs, which is approximate: when it runs a
    /// fraction past where the audio actually stops, the stream ends first, the
    /// player sits waiting for data rather than pausing, and no notification is
    /// posted at all. The song then rests at its final second with the pause
    /// button still showing, for as long as anybody is willing to look at it.
    ///
    /// So the clock itself is watched. Sitting within a second of the end,
    /// not moving, for two seconds together, is the end of the song whatever
    /// the player believes.
    private func considerStuckAtEnd() {
        guard duration > 0, !crossfading, !endHandled else {
            stuckSince = nil
            return
        }
        guard currentTime >= duration - 1.0 else {
            stuckSince = nil
            lastTickTime = currentTime
            return
        }
        if abs(currentTime - lastTickTime) > 0.05 {
            lastTickTime = currentTime
            stuckSince = Date()
            return
        }
        guard let since = stuckSince else {
            stuckSince = Date()
            return
        }
        if Date().timeIntervalSince(since) >= 2 {
            stuckSince = nil
            trackEnded()
        }
    }

    /// Where the clock last was, and when it stopped moving there.
    private var lastTickTime: Double = 0
    private var stuckSince: Date?

    private func trackEnded() {
        // A crossfade is already advancing the queue; the outgoing item hitting
        // its end must not advance it a second time.
        guard !crossfading, !endHandled else { return }
        endHandled = true
        if let finished = current { noteRadioAnchor(finished) }
        if sleepAtEndOfSong {
            sleepAtEndOfSong = false
            stopForSleep()
            return
        }
        if let left = sleepSongsRemaining {
            let next = left - 1
            if next <= 0 {
                sleepSongsRemaining = nil
                stopForSleep()
                return
            }
            sleepSongsRemaining = next
        }
        // A broadcast does not end. When the playlist it was handed runs out the
        // player treats that as the song finishing and walks on to the next one,
        // which is a station turning itself into a song. Ask for the playlist
        // again instead — but only once in a while, so a station that is off the
        // air cannot loop here.
        if let id = current?.videoId, liveBroadcasts.contains(id), allowLiveRestart(id) {
            endHandled = false
            loadCurrent()
            return
        }

        if repeatMode == .one {
            // One of the few times asked for has just been used up. Counting it
            // here can put the repeat mode back, and this last round still plays
            // — which is exactly "a few more times, then carry on".
            countRepeat()
            endHandled = false
            seek(to: 0)
            avPlayer?.play()
            isPlaying = true
            updateNowPlaying()
            return
        }
        // Gapless: the next track is already built and buffered, so hand over
        // rather than loading, which is where the silence comes from.
        if adoptPreparedPlayer() { return }

        if !next(auto: true) {
            // Queue's empty. Autoplay keeps going with songs related to the last
 // one — the auto radio queue — otherwise settle on paused at
            // the end instead of showing "playing" forever.
            if PlaybackPrefs.shared.autoplay, PlaybackPrefs.shared.autoRadioQueue,
               let last = current, !last.videoId.isEmpty {
                extendWithRadio(from: last)
                return
            }
            avPlayer?.pause()
            isPlaying = false
            currentTime = duration
            updateNowPlaying()
        }
    }

    /// Start a radio from a song: it plays, and what follows is songs like it.
    ///
    /// The queue becomes this song and then its neighbours, rather than being
    /// appended to — "start radio" on a song in the middle of an album means
    /// leave the album behind, not play the rest of it first.
    ///
    /// The neighbours are the song's own radio (RDAMVM), as a tap in Search
    /// gives, and its later pages carry the queue on. It used to be the song's
    /// Related page, where a handful of the next songs were remixes, covers and
    /// talent-show clips of the very song that had just played.
    func startRadio(from track: Track) {
        // An imported file has no catalogue id, so there is no radio to build
        // from it — asking would only spin the loading state on a doomed call.
        guard !LocalMusic.isLocal(track.videoId), !track.videoId.isEmpty else { return }
        // Set before the song starts: the carry-on, asked as it loads, waits for
        // this radio instead of asking for the same one.
        queueLoading = true
        play([track], startAt: 0)
        let token = QueueTap.current
        Task { @MainActor in
            defer { self.queueLoading = false }
            let page = await self.radioFirstPage(for: track)
            guard !self.isLateAnswer(token, for: track.videoId) else { return }
            guard !page.tracks.isEmpty, self.current?.videoId == track.videoId else { return }
            self.adoptRadio(seed: track, continuation: page.continuation)
            let add = self.radioSongsToAdd(page.tracks, seed: track, refill: false)
            VideoArtLog.note("start radio \(track.videoId): \(page.tracks.count) found, \(add.count) added")
            guard !add.isEmpty else { return }
            self.queue.append(contentsOf: add)
            self.originalQueue = self.queue
            self.saveQueue()
        }
    }

    /// Siri and the widget: a song known only by its id plays with its radio
    /// behind it. The one request names the song too, so its title and cover
    /// come back with the radio.
    func playRadio(videoId: String, openPlayer: Bool) {
        guard !videoId.isEmpty, !LocalMusic.isLocal(videoId) else { return }
        Task { @MainActor in
            let page = await YouTube.radioPage(playlistId: "RDAMVM" + videoId, videoId: videoId)
            let track = page.seed ?? Track(videoId: videoId, title: "Song",
                                           artist: "", thumbnail: "", duration: 0)
            // The radio is already in hand: the carry-on, asked as the song
            // loads, must not fetch it a second time.
            self.queueLoading = true
            self.play([track], startAt: 0)
            self.queueLoading = false
            if openPlayer { self.openFullPlayer() }
            let add = self.radioSongsToAdd(page.tracks, seed: track, refill: false)
            guard !add.isEmpty else {
                // Nothing came with it: the carry-on starts this song's radio,
                // with the Related page as its fallback, before the song ends.
                self.maybeContinueWithSimilar()
                return
            }
            self.adoptRadio(seed: track, continuation: page.continuation)
            self.queue.append(contentsOf: add)
            self.originalQueue = self.queue
            self.saveQueue()
            self.prefetchNext()
        }
    }

    /// The queue ran out: more of its radio comes in and playing carries on —
    /// the next page of the radio already filling it, or a radio from the song
    /// it was started from or one played through. It used to be the songs on
    /// the last song's Related page, which drifted further with every round.
    private func extendWithRadio(from track: Track) {
        isLoading = true
        fetchRadioSongs { add in
            // Another song tapped meanwhile is playing: this must not move it on.
            guard let add else { return }
            guard !add.isEmpty else {
                VideoArtLog.note("queue ended after \(track.videoId): no more songs to carry on with")
                self.isLoading = false
                self.avPlayer?.pause()
                self.isPlaying = false
                self.currentTime = self.duration
                self.updateNowPlaying()
                return
            }
            self.queue.append(contentsOf: add)
            self.originalQueue.append(contentsOf: add)
            self.saveQueue()
            self.endHandled = false
            _ = self.next(auto: true)
        }
    }

    // MARK: - Load / stream

    private func loadCurrent() {
        guard let track = current else { return }
        // A pick that has had its turn is no longer waiting.
        pendingPlayNextIds.removeAll { $0 == track.videoId }
        if !crossfading { cancelCrossfade() }
        discardPrepared()
        // The song that was playing stops now, not when the new link arrives.
        // Resolving a stream takes a moment, and waiting for it left the old song
        // playing over a tap that looked as though it had done nothing at all —
        // and if the new link never came, it simply played on. A crossfade is
        // exempt: there the outgoing song is meant to still be heard.
        if !crossfading { avPlayer?.pause() }
        // Last.fm: announce the song now, and arm the scrobble for later.
        scrobbleStart = Date()
        scrobbled = false
        Task { await LastFM.shared.nowPlaying(track) }
        Task { await ListenBrainz.shared.nowPlaying(track) }
        // The position goes back to nought BEFORE the new length is set. They
        // live in different objects, so each one draws the screen on its own:
        // setting the length first drew the new song's length against the old
        // song's position — a bar that leapt to wherever the last song had got
        // to and fell back. That is the bounce on every skip.
        currentTime = 0
        duration = track.duration
        VideoArtLog.note("load: \(track.title) from nothing, at 0 of \(Int(duration))s")
        // Only now that the position is reset — saving earlier stored the
        // previous song's position against this song's index.
        saveQueue()
        maybeContinueWithSimilar()
        isLoading = true
        endHandled = false
        lastError = nil
        artwork = nil
        artworkImage = nil
        artColor = Blaze.amber
        loadArtwork(track.thumbnailURL)
        updateNowPlaying()

        let videoId = track.videoId
        countPlay(track)
        refreshSponsorSegments(for: videoId)
        warmVideoArt(for: track)
        Task { @MainActor in ListenTogether.shared.broadcastTrack(track, position: 0) }

        // Playing on a TV or speaker: it gets the song's link and fetches it itself.
        if isCastingNow {
            castCurrent(track, at: takeJoinAt())
            return
        }

        // Your own files first — they have no network path at all — then a
        // deliberate download, then the automatic cache of things you've played.
        if let own = LocalMusic.shared.localAudioURL(for: videoId) {
            let dur = LocalMusic.shared.duration(for: videoId) ?? track.duration
            duration = dur
            noteLength(dur, for: videoId)
            isLoading = false
            playStream(own, realDuration: dur, resumeAt: takeJoinAt())
            warmLyrics(for: track, duration: dur)
            prefetchNext()
            return
        }
        if let local = Downloads.shared.localAudioURL(for: videoId) {
            let dur = Downloads.shared.duration(for: videoId) ?? track.duration
            duration = dur
            noteLength(dur, for: videoId)
            isLoading = false
            playStream(local, realDuration: dur, resumeAt: takeJoinAt())
            warmLyrics(for: track, duration: dur)
            prefetchNext()
            return
        }
        // The kept copy only with the length recorded when it was fetched. The
        // queue's figure won't do: it can be missing, or wrong, and a cached song
        // played to a wrong length runs on in silence until it is reached.
        if let real = AudioCache.shared.duration(for: videoId),
           let cached = AudioCache.shared.cachedURL(for: videoId) {
            duration = real
            noteLength(real, for: videoId)
            isLoading = false
            playStream(cached, realDuration: real, resumeAt: takeJoinAt())
            warmLyrics(for: track, duration: real)
            prefetchNext()
            return
        }

        Task {
            let stream = await YouTube.streamURL(for: videoId, giveUpAfter: YouTube.streamLookupTimeout,
                                                 lastResort: true)
            await MainActor.run {
                guard self.current?.videoId == videoId else { return }
                guard let stream else {
                    // The player still holds the song before this one. Left
                    // there, pressing play — on the lock screen, in the mini
                    // player, anywhere — starts THAT song again while the screen
                    // shows the one that failed, which is how a tap came to play
                    // something nobody chose.
                    self.discardPlayer()
                    self.songFailed("Couldn't load this track. Try again.", auto: true)
                    return
                }
                self.currentTime = 0
                self.duration = stream.duration
                if !YouTube.isLive(videoId) {
                    self.noteLength(stream.duration, for: videoId)
                    AudioCache.shared.noteLength(stream.duration, for: videoId)
                }
                if YouTube.isLive(videoId) {
                    // A station: no length, nothing to keep on disk, no words to
                    // look up, and nothing after it to prepare — it does not end,
                    // so a link fetched for the next song would only go stale.
                    self.liveBroadcasts.insert(videoId)
                    self.playStream(stream.url, realDuration: 0, resumeAt: 0)
                    return
                }
                self.liveBroadcasts.remove(videoId)
                self.playStream(stream.url, realDuration: stream.duration, resumeAt: self.takeJoinAt())
                // Keep a copy so the next play needs no network.
                let cacheable = Track(videoId: track.videoId, title: track.title,
                                      artist: track.artist, thumbnail: track.thumbnail,
                                      duration: stream.duration, artistId: track.artistId)
                AudioCache.shared.cache(cacheable)
                self.warmLyrics(for: track, duration: stream.duration)
                self.prefetchNext()
            }
        }
    }

    private func prefetchNext() {
        let n = index + 1
        guard queue.indices.contains(n) else { return }
        let next = queue[n]
        let vid = next.videoId
        Task.detached { _ = await YouTube.streamURL(for: vid) }
        // Warm the next song's lyrics too, so they're ready the moment it starts.
        Task.detached {
            await LyricsCache.shared.warm(videoId: vid, title: next.title,
                                          artist: next.artist, duration: next.duration)
        }
        // And its cover at the size the player draws it. The skip is instant
        // now, and the one thing that still arrived late was the picture: the
        // old cover stayed up until the new one had downloaded, which was
        // about when the clock started.
        Task.detached { await ImageCache.prefetch(next.artURL(size: 1080)) }
    }

    /// Fetch the current song's lyrics in the background, so the lyrics pane
    /// opens already populated instead of starting a five-provider search.
    private func warmLyrics(for track: Track, duration: Double) {
        let vid = track.videoId
        guard !vid.isEmpty else { return }
        Task.detached {
            await LyricsCache.shared.warm(videoId: vid, title: track.title,
                                          artist: track.artist, duration: duration)
        }
    }

    /// How many times the current song has had its link replaced.
    ///
    /// Bounded, because a link that keeps being refused must not become an
    /// endless round of requests — three goes, then it is a real failure.
    /// Where to start the next song, when a room says the rest of it is
    /// already part-way through, and whether the room is paused there. Both are
    /// cleared as soon as they are used.
    private var joinAt: Double = 0
    private var joinPaused = false

    private var reopenCount = 0
    private var reopenFor: String?

    /// Songs that failed one after another, with none playing in between.
    private var failedInARow = 0
    /// When the app last started afresh without being closed. Once a minute
    /// at most: a song that will not play is not helped by doing it again.
    private var lastFreshStart = Date.distantPast
    /// When the app went into the background, so its return knows how long.
    private var backgroundedAt: Date?

    /// A song would not play. Move on, as the setting says — but not forever.
    ///
    /// Skipping was written for one bad song. When the fault was the app's own
    /// — hours in the background left it with a stale visitor id and dead
    /// connections — every song failed the same way, and it skipped through
    /// the whole queue, song after song, until the app was closed and opened
    /// again. So the first failure starts afresh, as opening the app does, and
    /// tries the same song once more: the one somebody tapped is the one that
    /// plays. A run of failures after that stops on a song and says so, rather
    /// than spending the queue on a connection that is not there.
    private func songFailed(_ message: String, auto: Bool) {
        isLoading = false
        lastError = message
        failedInARow += 1
        VideoArtLog.note("song failed (\(failedInARow) in a row): \(current?.title ?? "?") — \(message)")
        if Date().timeIntervalSince(lastFreshStart) > 60 {
            freshStart()
            loadCurrent()
            return
        }
        if failedInARow >= 4 {
            discardPlayer()
            lastError = "Nothing would play. Check your connection, then try again."
            return
        }
        guard PlaybackPrefs.shared.autoSkipOnError else { return }
        if auto {
            guard index + 1 < queue.count else { return }
            _ = next(auto: true)
        } else {
            _ = next()
        }
    }

    /// What opening the app gives playback, without closing it: the network
    /// side afresh, and the audio session set up again.
    private func freshStart() {
        lastFreshStart = Date()
        YouTube.freshStart()
        configureSession()
    }

    /// Everything audio was rebuilt by the phone: set the session up again,
    /// let go of every player made before, and carry on from the same second.
    private func mediaServicesWereReset() {
        VideoArtLog.note("media services were reset: session and players rebuilt")
        let position = currentTime
        let wasPlaying = isPlaying
        configureSession()
        cancelCrossfade()
        discardPrepared()
        discardPlayer()
        guard let track = current else { return }
        // Picked up by the next load, the same way a restored session is.
        resumeVideoId = track.videoId
        resumePosition = position
        currentTime = position
        guard wasPlaying else { return }
        playWhenReady = true
        loadCurrent()
    }

    /// Fetch a fresh link and carry on where the last one stopped.
    ///
    /// Returns whether it is being attempted, so the caller knows not to report
    /// a failure yet.
    @discardableResult
    func reopen() -> Bool {
        guard let track = current else { return false }
        if reopenFor != track.videoId {
            reopenFor = track.videoId
            reopenCount = 0
        }
        guard reopenCount < 3 else { return false }
        reopenCount += 1

        let resumeFrom = avPlayer?.currentTime().seconds ?? 0
        let videoId = track.videoId

        Task {
            guard let fresh = await YouTube.streamURL(for: videoId, lastResort: true) else {
                // No source would give another link: say so and move on, rather
                // than sit on the song that failed with nothing happening.
                await MainActor.run {
                    guard self.current?.videoId == videoId else { return }
                    self.songFailed("Couldn't load this track. Try again.", auto: false)
                }
                return
            }
            await MainActor.run {
                guard self.current?.videoId == videoId else { return }
                self.playStream(fresh.url, realDuration: fresh.duration, resumeAt: resumeFrom)
            }
        }
        return true
    }

    private func playStream(_ url: URL, realDuration: Double, resumeAt: Double = 0) {
        removeTimeObserver()
        statusObs = nil

        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: YouTube.visionUA])
        let item = AVPlayerItem(asset: asset)

        // The equaliser rides on an audio tap attached to the item. It's
        // installed for every track whether or not the EQ is on — the DSP
        // simply passes audio through when it's off — so toggling it never
        // rebuilds the audio graph mid-song.
        Task { @MainActor [weak item] in
            guard let mix = await EqualizerTap.audioMix(for: asset) else { return }
            item?.audioMix = mix
        }
        if realDuration > 0 {
            item.forwardPlaybackEndTime = CMTime(seconds: realDuration, preferredTimescale: 600)
        }
        statusObs = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard let self else { return }
            DispatchQueue.main.async {
                switch item.status {
                case .readyToPlay:
                    self.isLoading = false
                    self.failedInARow = 0
                case .failed:
                    // What the phone's player said, and what the server said to
                    // it, for the log a report carries.
                    let e = item.error as NSError?
                    let under = e?.userInfo[NSUnderlyingErrorKey] as? NSError
                    let http = item.errorLog()?.events.last.map { " HTTP \($0.errorStatusCode)" } ?? ""
                    VideoArtLog.note("audio item failed: \(e?.domain ?? "?") \(e?.code ?? 0)"
                        + (under.map { " / \($0.domain) \($0.code)" } ?? "") + http)
                    // A refused link is the ordinary failure here, not a broken
                    // song — so fetch another and carry on from the same second
                    // before giving up on it. Long recordings are the ones this
                    // saves: they are the only ones that outlast one connection.
                    // The source that gave the refused link is asked last next
                    // time, so the new link comes from a different one.
                    if let url = (item.asset as? AVURLAsset)?.url {
                        YouTube.streamFailed(url)
                        // A damaged saved copy goes before the fresh fetch (DamagedCopy.swift).
                        self.dropDamagedCopy(at: url, error: item.error as NSError?)
                    }
                    if self.reopen() { return }
                    self.songFailed(item.error?.localizedDescription ?? "Playback failed", auto: false)
                default: break
                }
            }
        }

        // Nothing here ever gave up.
        //
        // The status handler answers `.readyToPlay` and `.failed` and ignores
        // everything else, so an item that simply never becomes ready leaves
        // the app waiting for it forever: no sound, no error, no message, the
        // clock at 0:00. That is what a long recording looks like today, and
        // whatever is really wrong with those, waiting in silence is the wrong
        // way to fail. This says so, and says what the item was doing when it
        // gave up, because that is the evidence the next fix needs.
        let watched = item
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard let self, self.avPlayer?.currentItem === watched,
                  watched.status != .readyToPlay, self.currentTime < 1
            else { return }
            self.isLoading = false
            let reason = watched.error?.localizedDescription
                ?? "the stream never became ready"
            self.lastError = "This track wouldn't start — \(reason). "
                + "Long recordings are known to do this; please report it."
        }

        // Playback speed keeps pitch by default (spectral is the good algorithm;
 // varispeed is the chipmunk one).
        item.audioTimePitchAlgorithm = PlaybackPrefs.shared.preservePitch
            ? .timeDomain : .varispeed

        let p = AVPlayer(playerItem: item)
        avPlayer = p
        // A reopened stream picks up where the refused one stopped. Starting a
        // twenty-minute recording again from the top would be a worse failure
        // than the one being repaired.
        if resumeAt > 1 {
            p.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600),
                   toleranceBefore: .zero, toleranceAfter: .zero)
        }
        // A room can hand us a song it is not currently playing.
        let paused = joinPaused
        joinPaused = false
        applyAudioPrefs()
        // The single source of truth for the transport: whatever the player is
        // actually doing. Anything that pauses us — an interruption, a route
        // change, a stall — now moves the icon too.
        attachObservers(to: p)
        // Not left "playing" in silence on a dead connection (SilentWait.swift).
        watchSilentStart(on: p)
        // A session restored from disk resumes at its saved position, paused —
        // opening the app should never start music on its own.
        let target = current?.videoId == resumeVideoId ? resumePosition : 0
        resumePosition = 0
        resumeVideoId = nil
        if target > 1, realDuration > target {
            let wanted = playWhenReady && !paused
            playWhenReady = false
            p.seek(to: CMTime(seconds: target, preferredTimescale: 600)) { [weak self] _ in
                guard let self else { return }
                self.currentTime = target
                guard wanted else { return }
                self.configureSession()
                p.play()
                p.rate = Float(PlaybackPrefs.shared.speed)
            }
            isPlaying = wanted
            updateNowPlaying()
            return
        }
        playWhenReady = false
        if paused {
            // Joined a room that is holding on this song. Load it, show it,
            // and wait for the host rather than starting on our own.
            isPlaying = false
            updateNowPlaying()
            return
        }
        // The session may have been let go while the app sat in the
        // background — another app's sound, a call that did not hand it back.
        configureSession()
        p.play()
        // Rate has to be set after play(), which resets it to 1.
        p.rate = Float(PlaybackPrefs.shared.speed)
        isPlaying = true
        updateNowPlaying()
    }

    // MARK: - Gapless

    /// Build the next track's player early, so it can start the instant this
    /// one ends or is skipped. Crossfade overlaps the two with a player of its
    /// own at the song's end; this one still serves a skip by hand.
    ///
    /// Built as soon as this song is safely ahead — twenty seconds in hand, or
    /// the whole file — rather than in its last ten seconds: that is what the
    /// Android player does with the next item, and it is why a skip there is
    /// instant. The prepared player fetches thirty seconds and then stops.
    private func considerGapless() {
        let prefs = PlaybackPrefs.shared
        guard !crossfading, isPlaying, repeatMode != .one, duration > 0 else { return }
        let next = index + 1
        guard queue.indices.contains(next), preparedIndex != next else { return }
        let remaining = duration - currentTime
        guard remaining <= 10 || bufferedAhead >= 20 || bufferedAhead >= remaining - 1 else { return }
        if prefs.crossfade, remaining <= prefs.crossfadeDuration + 1 { return }

        preparedIndex = next
        preparedVideoId = queue[next].videoId
        let track = queue[next]
        Task { @MainActor in
            guard let resolved = await self.resolved(for: track),
                  self.preparedIndex == next, self.preparedVideoId == track.videoId else { return }
            let asset = AVURLAsset(url: resolved.url,
                                   options: [AVURLAssetHTTPUserAgentKey: YouTube.visionUA])
            let item = AVPlayerItem(asset: asset)
            if resolved.duration > 0 {
                item.forwardPlaybackEndTime = CMTime(seconds: resolved.duration,
                                                     preferredTimescale: 600)
            }
            item.audioTimePitchAlgorithm = PlaybackPrefs.shared.preservePitch
                ? .timeDomain : .varispeed
            // The equaliser's tap, as on every other item. Without it the
            // song handed over this way played flat — the one song in the
            // queue the equaliser could not reach.
            Task { @MainActor [weak item] in
                guard let mix = await EqualizerTap.audioMix(for: asset) else { return }
                item?.audioMix = mix
            }
            // Ask for real buffer before this is handed over. Preparing early
            // is only worth anything if there is something in it by the time
            // the last song ends.
            item.preferredForwardBufferDuration = 30
            let player = AVPlayer(playerItem: item)
            player.volume = self.avPlayer?.volume ?? 1
            // Buffer without making a sound.
            player.pause()
            self.preparedPlayer = player
            self.preparedDuration = resolved.duration
        }
    }

    /// Swap to the pre-built player. Returns false when nothing was ready, so
    /// the caller falls back to a normal load.
    private func adoptPreparedPlayer(byHand: Bool = false) -> Bool {
        // At the song's own end the handover is what the gapless setting
        // means, and crossfade has its own; a skip by hand is just a skip,
        // and takes the ready player whatever the settings say.
        guard byHand || (PlaybackPrefs.shared.gapless && !PlaybackPrefs.shared.crossfade),
              let prepared = preparedPlayer,
              let target = preparedIndex,
              target == index + 1, queue.indices.contains(target),
              queue[target].videoId == preparedVideoId,
              prepared.currentItem?.status != .failed
        else { return false }

        if !crossfading { cancelCrossfade() }
        avPlayer?.pause()
        removeTimeObserver()
        statusObs = nil
        rateObs = nil

        preparedPlayer = nil
        preparedIndex = nil
        preparedVideoId = nil
        // The bar's two numbers first, before the song changes under them:
        // nought, and the new length. Nothing that draws between here and
        // the end of this handover can then show the last song's position
        // against this song's length.
        currentTime = 0
        duration = preparedDuration > 0 ? preparedDuration : queue[target].duration
        avPlayer = prepared
        index = target
        prepared.play()
        prepared.rate = Float(PlaybackPrefs.shared.speed)
        adoptPlayingTrack(realDuration: preparedDuration)
        preparedDuration = 0
        VideoArtLog.note("skip: handed over to \(queue[target].title) at 0 of \(Int(duration))s")
        return true
    }

    private func discardPrepared() {
        preparedPlayer?.pause()
        preparedPlayer = nil
        preparedIndex = nil
        preparedVideoId = nil
        preparedDuration = 0
    }

    // MARK: - Crossfade

    /// Begin blending into the next song once the current one is inside the
    /// configured window. Only for a real next track — a radio continuation or
    /// the end of the queue falls through to the normal handler.
    private func considerCrossfade() {
        let prefs = PlaybackPrefs.shared
        guard prefs.crossfade, !crossfading, isPlaying,
              repeatMode != .one, duration > 0,
              queue.indices.contains(index + 1)
        else { return }
        let window = prefs.crossfadeDuration
        guard duration - currentTime <= window, duration - currentTime > 0.2 else { return }

        crossfading = true
        let upcoming = queue[index + 1]
        Task { @MainActor in
            guard let resolved = await self.resolved(for: upcoming) else {
                self.crossfading = false
                return
            }
            self.startCrossfade(to: resolved.url, over: window,
                                realDuration: resolved.duration)
        }
    }

    /// The playable URL for a track and its REAL duration: your own files, then
    /// a download, then the cache, then the network. Both halves matter — see
    /// `preparedDuration`.
    private func resolved(for track: Track) async -> (url: URL, duration: Double)? {
        if let own = LocalMusic.shared.localAudioURL(for: track.videoId) {
            return (own, LocalMusic.shared.duration(for: track.videoId) ?? track.duration)
        }
        if let local = Downloads.shared.localAudioURL(for: track.videoId) {
            return (local, Downloads.shared.duration(for: track.videoId) ?? track.duration)
        }
        if let real = AudioCache.shared.duration(for: track.videoId),
           let cached = AudioCache.shared.cachedURL(for: track.videoId) {
            return (cached, real)
        }
        guard let stream = await YouTube.streamURL(for: track.videoId) else { return nil }
        return (stream.url, stream.duration)
    }

    private func startCrossfade(to url: URL, over seconds: Double, realDuration: Double) {
        guard let outgoing = avPlayer else { crossfading = false; return }

        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPUserAgentKey: YouTube.visionUA])
        let item = AVPlayerItem(asset: asset)
        if realDuration > 0 {
            item.forwardPlaybackEndTime = CMTime(seconds: realDuration, preferredTimescale: 600)
        }
        // The audio tap, as on every other item: without it the song faded in
        // played the rest of its length with no equaliser and no 3D sound.
        Task { @MainActor [weak item] in
            guard let mix = await EqualizerTap.audioMix(for: asset) else { return }
            item?.audioMix = mix
        }
        fadeDuration = realDuration
        let incoming = AVPlayer(playerItem: item)
        incoming.volume = 0
        fadePlayer = incoming
        incoming.play()
        incoming.rate = Float(PlaybackPrefs.shared.speed)

        let startVolume = outgoing.volume
        let steps = max(Int(seconds * 20), 1)
        var step = 0
        fadeTimer?.invalidate()
        fadeTimer = Timer.scheduledTimer(withTimeInterval: seconds / Double(steps),
                                         repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            step += 1
            let t = Float(min(Double(step) / Double(steps), 1))
            outgoing.volume = startVolume * (1 - t)
            incoming.volume = startVolume * t
            guard step >= steps else { return }
            timer.invalidate()
            self.finishCrossfade(volume: startVolume)
        }
    }

    /// Hand over to the faded-in player. Deliberately does NOT call
    /// `loadCurrent()` — that would build a third player and restart the song
    /// we've just spent the whole fade blending into. Everything except the
    /// audio is refreshed here instead.
    private func finishCrossfade(volume: Float) {
        fadeTimer?.invalidate()
        fadeTimer = nil
        guard let incoming = fadePlayer, index < queue.count - 1 else {
            cancelCrossfade()
            return
        }

        avPlayer?.pause()
        removeTimeObserver()
        statusObs = nil
        rateObs = nil

        avPlayer = incoming
        incoming.volume = volume
        fadePlayer = nil
        crossfading = false

        // Faded out at its end: played through.
        if let finished = current { noteRadioAnchor(finished) }
        index += 1
        adoptPlayingTrack(realDuration: fadeDuration)
        fadeDuration = 0
    }

    /// Refresh everything the UI and the system need for the track that is
    /// already playing on the adopted player.
    private func adoptPlayingTrack(realDuration: Double) {
        guard let track = current, let player = avPlayer else { return }

        // Everything a song loaded the long way gets. These were missed on a
        // handover: no sponsor segments, no picture warmed, a "play next"
        // pick left waiting for a turn it had just had.
        pendingPlayNextIds.removeAll { $0 == track.videoId }
        refreshSponsorSegments(for: track.videoId)
        warmVideoArt(for: track)
        if LocalMusic.shared.localAudioURL(for: track.videoId) == nil,
           Downloads.shared.localAudioURL(for: track.videoId) == nil,
           AudioCache.shared.cachedURL(for: track.videoId) == nil {
            // Keep a copy, as a song loaded the long way is kept.
            AudioCache.shared.cache(Track(videoId: track.videoId, title: track.title,
                                          artist: track.artist, thumbnail: track.thumbnail,
                                          duration: realDuration > 0 ? realDuration : track.duration,
                                          artistId: track.artistId))
        }

        scrobbleStart = Date()
        scrobbled = false
        Task { await LastFM.shared.nowPlaying(track) }
        Task { await ListenBrainz.shared.nowPlaying(track) }

        endHandled = false
        isLoading = false
        lastError = nil
        artwork = nil
        artworkImage = nil
        artColor = Blaze.amber
        loadArtwork(track.thumbnailURL)

        // The position goes back to nought BEFORE the new length is set, as a
        // load does it: the other way round drew the last song's position
        // against this song's length for a frame — a bar that leapt and fell
        // back on every skip, now that a skip is instant. The observer brings
        // the real position a quarter of a second later.
        //
        // Never `player.currentItem.duration` — that is precisely the doubled
        // figure this whole dance exists to avoid.
        currentTime = 0
        duration = realDuration > 0 ? realDuration : track.duration
        if !isCurrentLive { noteLength(realDuration, for: track.videoId) }
        isPlaying = true

        countPlay(track)
        saveQueue()
        maybeContinueWithSimilar()
        updateNowPlaying()
        warmLyrics(for: track, duration: duration)
        prefetchNext()
        Task { @MainActor in ListenTogether.shared.broadcastTrack(track, position: 0) }

        attachObservers(to: player)
    }

    /// The time and rate observers, shared by a freshly built player and one
    /// adopted from a crossfade.
    private func attachObservers(to player: AVPlayer) {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main,
        ) { [weak self] time in
            guard let self, player === self.avPlayer, !self.isSeeking, time.isNumeric else { return }
            self.bufferedAhead = Self.bufferedAhead(of: player.currentItem, at: time)
            self.currentTime = time.seconds.isFinite ? time.seconds : 0

            // The length as the audio itself reports it.
            //
            // Until now this was only ever taken from what somebody said it
            // would be — the figure in the listing, or the one the stream
            // resolver returned — and when neither carried one it stayed at
            // zero for the whole song. Nothing about playback minds: the audio
            // plays, the position counts, the words scroll. But progress is
            // position over length, and with a length of zero every progress
            // bar in the application sits at the far left for ever and no end
            // time can be shown. The item knows, once it is ready; ask it.
            //
            // Only when we have none. Overriding a length we already knew, on
            // the grounds that the item disagreed, made a four-minute song
            // report eight: a stream fetched in ranges, or one still filling the
            // cache, can have AVPlayer estimate a length that is simply wrong,
            // and that estimate then became the truth the whole screen was drawn
            // from. The listing's figure is the better one when it exists; this
            // is for when it does not.
            //
            // Not for a live broadcast, where zero is deliberate — a station has
            // no end to be a fraction of.
            if !self.isCurrentLive, self.duration <= 0, let item = player.currentItem {
                let real = item.duration.seconds
                if real.isFinite, real > 1 {
                    // Shown, never kept: for this audio it can be twice the truth,
                    // and a kept figure is later trusted as the song's real end.
                    self.duration = real
                }
            }
            self.considerSponsorSkip()
            self.considerScrobble()
            self.considerCrossfade()
            self.considerGapless()
            self.considerStuckAtEnd()
        }
        // `.initial` reads the truth at the moment this player takes over.
        // Without it, attaching to a player that is already playing produces no
        // callback at all — KVO fires on change — so the transport was left
        // reading whatever the last writer happened to set.
        rateObs = player.observe(\.timeControlStatus,
                                 options: [.new, .initial]) { [weak self] observed, _ in
            DispatchQueue.main.async {
                // A player we have already handed over from fires one last
                // callback as it stops. Clearing this observation cannot cancel
                // a block that is already on its way to the main queue, so it
                // arrives after the next song has started and reports the dead
                // player's pause as ours. That is what left the button reading
                // paused over music that was audibly playing — and, because
                // preparing the next song is guarded on the transport, what
                // then stopped anything being prepared at all.
                guard let self, observed === self.avPlayer else { return }
                let playing = observed.timeControlStatus != .paused
                if self.isPlaying != playing {
                    self.isPlaying = playing
                    self.updateNowPlaying()
                }
            }
        }
    }

    private func cancelCrossfade() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        fadePlayer?.pause()
        fadePlayer = nil
        crossfading = false
    }

    /// When the current song started, and whether it's already been scrobbled.
    private var scrobbleStart = Date()
    private var scrobbled = false

 /// Last.fm's rule: songs of at least
    /// 30 s, scrobbled at half their length or four minutes in, whichever first.
    private func considerScrobble() {
        guard !scrobbled, let track = current,
              duration >= LastFMRules.minDuration else { return }
        let threshold = min(duration * LastFMRules.scrobbleFraction, LastFMRules.scrobbleCap)
        guard currentTime >= threshold else { return }
        scrobbled = true
        let started = scrobbleStart
        Task { await LastFM.shared.scrobble(track, startedAt: started) }
        Task { await ListenBrainz.shared.scrobble(track, startedAt: started) }
    }

    /// The playing song's loudness, if YouTube told us when resolving the stream.
    private var currentLoudnessDb: Double? {
        current.flatMap { YouTube.loudnessDb(for: $0.videoId) }
    }

    /// Speed, pitch handling and per-song volume, re-applied whenever the
    /// settings change or a new item starts.
    func applyAudioPrefs() {
        let prefs = PlaybackPrefs.shared
        avPlayer?.currentItem?.audioTimePitchAlgorithm =
            prefs.preservePitch ? .timeDomain : .varispeed
        if isPlaying { avPlayer?.rate = Float(prefs.speed) }
        // Volume normalisation: YouTube hands us the track's loudness, so trim
        // the player's gain toward the target instead of leaving loud masters
        // twice as loud as quiet ones.
        if prefs.normalizeVolume, let loudness = currentLoudnessDb {
            let trim = prefs.loudnessTarget - loudness
            avPlayer?.volume = Float(pow(10, min(trim, 0) / 20))
        } else {
            avPlayer?.volume = 1
        }
    }

    func toggle() {
        if isCastingNow {
            castToggle()
            return
        }
        // A session restored from disk has a queue but nothing loaded yet;
        // pressing play should start it rather than silently do nothing.
        guard let avPlayer else {
            // Nothing loaded yet (a session restored from disk). Load it AND
            // play — without the intent flag this only loaded, and it took a
            // second press to actually start.
            if hasTrack {
                playWhenReady = true
                loadCurrent()
            }
            return
        }
        if isPlaying {
            avPlayer.pause()
        } else {
            avPlayer.play()
            avPlayer.rate = Float(PlaybackPrefs.shared.speed)
            // A press of play is a fresh try: watched afresh (SilentWait.swift).
            watchSilentStart(on: avPlayer)
        }
        isPlaying.toggle()
        updateNowPlaying()
        let position = currentTime
        let playing = isPlaying
        Task { @MainActor in
            if playing { ListenTogether.shared.broadcastPlay(position: position) }
            else { ListenTogether.shared.broadcastPause(position: position) }
        }
    }

    /// Jump forward or back from where we are, staying inside the song.
    ///
    /// Clamped at both ends: seeking past the end would finish the song, which
    /// is not what a skip key means, and seeking before zero is nothing at all.
    func seek(by delta: Double) {
        guard duration > 0 else { return }
        let target = min(max(currentTime + delta, 0), max(duration - 0.5, 0))
        seek(to: target / duration)
    }

    func seek(to fraction: Double) {
        if isCastingNow {
            guard duration > 0 else { return }
            let target = fraction * duration
            currentTime = target
            Task { @MainActor in CastSession.shared.seek(to: target) }
            updateNowPlaying()
            return
        }
        guard duration > 0, let avPlayer else { return }
        let target = fraction * duration
        isSeeking = true
        currentTime = target
        updateNowPlaying()
        avPlayer.seek(
            to: CMTime(seconds: target, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero,
        ) { [weak self] _ in
            self?.isSeeking = false
        }
        Task { @MainActor in ListenTogether.shared.broadcastSeek(position: target) }
    }

    // MARK: - Session / remote / now-playing

    private func configureSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default)
        try? s.setActive(true)
    }

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        // Next and previous on the lock screen, in the Dynamic Island and in
        // Control Centre, as Android has them. iOS shows its jump-by-seconds
        // keys instead of these whenever those are switched on, so they stay
        // off: the jump distance from settings is for the player's own buttons.
        c.skipBackwardCommand.isEnabled = false
        c.skipForwardCommand.isEnabled = false
        c.nextTrackCommand.isEnabled = true
        c.previousTrackCommand.isEnabled = true
        c.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        c.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in self?.toggle(); return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in self?.prev(); return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard
                let self,
                let e = event as? MPChangePlaybackPositionCommandEvent,
                self.duration > 0
            else { return .commandFailed }
            self.seek(to: e.positionTime / self.duration)
            return .success
        }
    }

    private func resume() {
        if isCastingNow {
            if !isPlaying { castToggle() }
            return
        }
        guard let avPlayer else {
            // Nothing loaded — a restored session, or a song that failed. Start
            // it the way the play button in the app does rather than telling the
            // lock screen it is playing over silence.
            if hasTrack {
                failedInARow = 0
                playWhenReady = true
                loadCurrent()
            }
            return
        }
        configureSession()
        avPlayer.play()
        isPlaying = true
        updateNowPlaying()
    }

    // MARK: - Casting to a TV or speaker

    /// Where the phone carries on from after a cast ends, taken by the next load.
    private var castResumeAt: Double?
    private var castClock: Timer?

    /// Whether songs are going to a TV or speaker rather than this phone.
    var isCastingNow: Bool { CastSession.isConnectedNow }

    /// Connected to a TV or speaker: the song playing here moves there, from the same second.
    func castStarted() {
        let at = currentTime
        let wasPlaying = isPlaying || avPlayer == nil
        discardPrepared()
        cancelCrossfade()
        removeTimeObserver()
        statusObs = nil
        rateObs = nil
        avPlayer?.pause()
        avPlayer?.replaceCurrentItem(with: nil)
        avPlayer = nil
        guard let track = current else { return }
        if wasPlaying {
            castCurrent(track, at: at)
        } else {
            // Paused here: it waits there, at the same second, for play.
            currentTime = at
            castResumeAt = at
            isPlaying = false
            startCastClock()
        }
    }

    /// The cast has ended: the song comes back to this phone, paused where it had got to.
    func castStopped(at position: Double) {
        stopCastClock()
        let at = position.isFinite ? max(position, 0) : currentTime
        isPlaying = false
        isLoading = false
        currentTime = at
        castResumeAt = at
        saveQueue()
        updateNowPlaying()
    }

    private func castCurrent(_ track: Track, at start: Double) {
        avPlayer?.pause()
        let videoId = track.videoId
        if LocalMusic.shared.localAudioURL(for: videoId) != nil {
            isLoading = false
            isPlaying = false
            Task { @MainActor in
                CastSession.shared.problem = "Songs from this phone's own files can't be sent to a TV or speaker."
            }
            return
        }
        currentTime = start
        isLoading = true
        isPlaying = true
        updateNowPlaying()
        startCastClock()
        warmLyrics(for: track, duration: track.duration)
        let title = track.title
        let artist = track.artist
        let artwork = track.artURL(size: 1080)
        let length = track.duration
        Task { @MainActor in
            await CastSession.shared.load(
                videoId: videoId, title: title, artist: artist, artwork: artwork,
                duration: length, startAt: start,
            ) {
                let stream = await YouTube.streamURL(for: videoId)
                // Songs from a radio queue can come without a length; the stream knows it, and without
                // it the time and the bar stood at 0:00 on the phone and the lock screen.
                if let seconds = stream?.duration, seconds > 0 {
                    await MainActor.run { [weak self] in self?.castLength(seconds, for: videoId) }
                }
                return stream?.url
            }
        }
    }

    /// The length of the song being cast, once known.
    private func castLength(_ seconds: Double, for videoId: String) {
        guard isCastingNow, current?.videoId == videoId, abs(duration - seconds) > 1 else { return }
        VideoArtLog.note("cast: \(videoId) length \(Int(seconds))s from the stream (had \(Int(duration))s)")
        duration = seconds
        updateNowPlaying()
    }

    private func castToggle() {
        guard let track = current else { return }
        if isPlaying {
            Task { @MainActor in CastSession.shared.pause() }
            isPlaying = false
        } else if let at = castResumeAt {
            // Nothing sent there yet: this play sends it.
            castResumeAt = nil
            castCurrent(track, at: at)
            return
        } else {
            Task { @MainActor in CastSession.shared.resume() }
            isPlaying = true
        }
        updateNowPlaying()
    }

    /// The song finished on the device: on to the next, as when one ends here.
    private func castSongEnded() {
        if repeatMode == .one, let track = current {
            countRepeat()
            castCurrent(track, at: 0)
            return
        }
        endHandled = false
        trackEnded()
    }

    /// The device stopped by itself, or the connection was lost.
    private func castStoppedThere() {
        if isCastingNow {
            isPlaying = false
            updateNowPlaying()
        } else {
            castStopped(at: currentTime)
        }
    }

    /// While casting, the position, play state and loading follow what the device says.
    private func startCastClock() {
        guard castClock == nil else { return }
        castClock = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                let session = CastSession.shared
                guard session.isConnected || session.reconnecting else {
                    self.stopCastClock()
                    return
                }
                guard session.isConnected else { return }
                guard self.castResumeAt == nil else { return }
                if session.mediaLength > 0, abs(self.duration - session.mediaLength) > 1 {
                    self.duration = session.mediaLength
                    self.updateNowPlaying()
                }
                let position = session.currentPosition
                self.currentTime = self.duration > 0 ? min(position, self.duration) : position
                if self.isLoading != session.loading {
                    self.isLoading = session.loading
                    // The lock screen counts on by itself from what it was last told: tell it again once the
                    // song has really started there, or it runs ahead by however long the loading took.
                    if !session.loading { self.updateNowPlaying() }
                }
                if !session.loading, self.isPlaying != session.playing {
                    self.isPlaying = session.playing
                    self.updateNowPlaying()
                }
            }
        }
    }

    private func stopCastClock() {
        castClock?.invalidate()
        castClock = nil
    }

    private func pause() {
        if isCastingNow {
            if isPlaying { castToggle() }
            return
        }
        avPlayer?.pause()
        isPlaying = false
        updateNowPlaying()
    }

    private func loadArtwork(_ url: URL?) {
        guard let url else { return }
        // Downloaded art is a local file:// URL — load it directly.
        if url.isFileURL {
            guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else { return }
            artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            artworkImage = img
            artColor = img.gradientSeed
            AppTheme.shared.setArtworkSeed(img.gradientSeed)
            updateNowPlaying()
            return
        }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let self, let data, let img = UIImage(data: data) else { return }
            let art = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            let seed = img.gradientSeed
            DispatchQueue.main.async {
                self.artwork = art
                self.artworkImage = img
                self.artColor = seed
                AppTheme.shared.setArtworkSeed(seed)
                self.updateNowPlaying()
            }
        }.resume()
    }

    /// The song and length the lock screen was last told, so the report notes each once.
    private var lastLockScreen = ""

    private func updateNowPlaying() {
        guard let track = current else { return }
        let length = duration.isFinite && duration > 0 ? duration : 0
        let at = currentTime.isFinite ? max(currentTime, 0) : 0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist.isEmpty ? "Blazify" : track.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: NSNumber(value: length > 0 ? min(at, length) : at),
            MPNowPlayingInfoPropertyPlaybackRate: NSNumber(value: isPlaying ? 1.0 : 0.0),
            MPNowPlayingInfoPropertyDefaultPlaybackRate: NSNumber(value: 1.0),
            MPNowPlayingInfoPropertyMediaType: NSNumber(value: MPNowPlayingInfoMediaType.audio.rawValue),
            MPNowPlayingInfoPropertyIsLiveStream: NSNumber(value: isCurrentLive),
        ]
        // No length at all rather than a zero one: the lock screen draws a bar from it.
        if length > 0 { info[MPMediaItemPropertyPlaybackDuration] = NSNumber(value: length) }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        // One line per song and length, for the problem report.
        let said = "\(track.videoId)|\(Int(length))"
        if said != lastLockScreen {
            lastLockScreen = said
            VideoArtLog.note("lock screen: \(track.title), length \(Int(length))s, at \(Int(at))s, \(isPlaying ? "playing" : "paused")")
        }
    }

    /// Lets go of the player entirely: nothing to resume, nothing to hear.
    ///
    /// Pausing is not enough when the song it belongs to is gone — a pause can
    /// be undone by any play button on the phone, and it would start the wrong
    /// song.
    func discardPlayer() {
        removeTimeObserver()
        statusObs = nil
        rateObs = nil
        avPlayer?.pause()
        avPlayer?.replaceCurrentItem(with: nil)
        avPlayer = nil
        isPlaying = false
        currentTime = 0
        updateNowPlaying()
    }

    private func removeTimeObserver() {
        if let timeObserver { avPlayer?.removeTimeObserver(timeObserver) }
        timeObserver = nil
    }
}



/// The 4 Hz playback position, isolated so only views that actually draw time
/// (sliders, rings, lyrics) re-render with it.
final class PlaybackClock: ObservableObject {
    @Published var currentTime = 0.0
}
