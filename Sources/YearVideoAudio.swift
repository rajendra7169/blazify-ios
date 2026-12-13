import AVFoundation
import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The soundtrack: each top song's real chorus, cut so the line starts exactly on its scene's cut,
/// levelled to the same loudness and crossfaded (equal power, 300 ms) into the next. 48 kHz stereo.
///
/// Songs come from the same places playback looks: an imported file, a download, the copy the
/// player kept, and only then YouTube, so songs listened to a lot usually need no network at all.
final class YVAudio {
    static let rate = YVMix.rate
    private static let maxBytes = 60 * 1024 * 1024
    private static let fade: CGFloat = 0.15 // half of the 300 ms crossfade

    private let dir: URL

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 8
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    init(dir: URL) {
        self.dir = dir
    }

    struct Failed: Error {
        let why: String
    }

    /// Returns the mixed PCM (interleaved stereo) and how many songs could not be fetched.
    func build(_ songs: [YVSong], progress: @escaping (CGFloat) -> Void) async -> ([Int16], Int) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var clips = [[Float]?](repeating: nil, count: songs.count)
        await withTaskGroup(of: (Int, [Float]?).self) { group in
            for (k, song) in songs.enumerated() {
                group.addTask {
                    do {
                        return (k, try await self.clip(song, k))
                    } catch {
                        VideoArtLog.note("year video: no sound for \(song.id): \(error)")
                        return (k, nil)
                    }
                }
            }
            var done = 0
            for await (k, pcm) in group {
                clips[k] = pcm
                done += 1
                progress(CGFloat(done) / CGFloat(max(songs.count, 1)))
            }
        }
        return (Self.mix(clips), clips.filter { $0 == nil }.count)
    }

    // MARK: Fetching

    /// A copy already on the phone: imported, downloaded or kept by the player.
    @MainActor
    private static func kept(_ id: String) -> URL? {
        LocalMusic.shared.localAudioURL(for: id)
            ?? Downloads.shared.localAudioURL(for: id)
            ?? AudioCache.shared.cachedURL(for: id)
    }

    /// The song's file: the one on the phone when there is one, else fetched once into our folder.
    private func source(_ id: String) async throws -> URL {
        if let local = await MainActor.run(body: { YVAudio.kept(id) }) { return local }
        let safe = String(String.UnicodeScalarView(id.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_"
        }))
        let file = dir.appendingPathComponent("\(safe).m4a")
        if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 { return file }
        guard let stream = await YouTube.streamURL(for: id) else { throw Failed(why: "no stream") }
        let data = try await fetch(stream.url)
        try data.write(to: file, options: .atomic)
        return file
    }

    /// googlevideo throttles a plain sequential GET to about playback speed, so the file comes
    /// down as parallel byte ranges, as downloads do.
    private func fetch(_ url: URL) async throws -> Data {
        let chunk = 512 * 1024
        let (head, total) = try await Self.range(url, 0, chunk - 1)
        guard total > head.count else { return head }
        guard total < Self.maxBytes else { throw Failed(why: "too big") }
        var parts: [Int: Data] = [0: head]
        let chunks = (total + chunk - 1) / chunk
        try await withThrowingTaskGroup(of: (Int, Data).self) { group in
            for index in 1..<chunks {
                let from = index * chunk
                let to = min(from + chunk, total) - 1
                group.addTask { (index, try await Self.range(url, from, to).0) }
            }
            for try await (index, part) in group { parts[index] = part }
        }
        var out = Data(capacity: total)
        for index in 0..<chunks { out.append(parts[index] ?? Data()) }
        return out
    }

    private static func range(_ url: URL, _ from: Int, _ to: Int) async throws -> (Data, Int) {
        try Task.checkCancellation()
        var req = URLRequest(url: url)
        req.setValue(YouTube.visionUA, forHTTPHeaderField: "User-Agent")
        req.setValue("bytes=\(from)-\(to)", forHTTPHeaderField: "Range")
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failed(why: "HTTP \(http.statusCode)")
        }
        var total = data.count
        if let http = response as? HTTPURLResponse,
           let header = http.value(forHTTPHeaderField: "Content-Range"),
           let tail = header.split(separator: "/").last, let parsed = Int(tail) {
            total = parsed
        }
        return (data, total)
    }

    // MARK: Decoding

    /// Decodes the part of the song heard in the video, as 48 kHz stereo floats.
    private func clip(_ song: YVSong, _ k: Int) async throws -> [Float] {
        let fetchStart = Date()
        let file = try await source(song.id)
        let kb = ((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1024
        YVTimes.note("song \(k + 1) fetched in \(YVTimes.ms(fetchStart)) ms (\(kb) KB)")
        let a = YVTimeline.audioStart(k) - (k == 0 ? 0 : Self.fade)
        let b = YVTimeline.audioEnd(k) + (k < 4 ? Self.fade : 0)
        // Song position at video time T: the chorus line sits exactly on the scene's cut.
        let startSec = Double(song.chorusMs) / 1000 + Double(a - YVTimeline.song[k])
        let endSec = Double(song.chorusMs) / 1000 + Double(b - YVTimeline.song[k])
        let frames = Int((b - a) * CGFloat(Self.rate))
        var out = [Float](repeating: 0, count: frames * 2)

        let asset = AVURLAsset(url: file)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw Failed(why: "no audio track")
        }
        let reader = try AVAssetReader(asset: asset)
        // The reader hands back 48 kHz stereo floats whatever the file holds.
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Self.rate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw Failed(why: "reader refused the track") }
        reader.add(output)
        let from = max(0, startSec - 0.05)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 48_000),
                                       end: CMTime(seconds: endSec + 0.2, preferredTimescale: 48_000))
        guard reader.startReading() else { throw reader.error ?? Failed(why: "reader would not start") }
        defer { reader.cancelReading() }

        // Decoded audio, counted sample by sample from the first buffer's time. Working out each
        // sample's slot from rounded timestamps instead dropped and doubled samples, which on
        // Android sounded like hiss over the songs.
        var anchor = -1.0
        var pcm = [Float]()
        pcm.reserveCapacity(Self.rate * 2 * 8)
        var count = 0
        while let sb = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let block = CMSampleBufferGetDataBuffer(sb) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            let n = length / 8
            if n <= 0 { continue }
            if anchor < 0 { anchor = CMSampleBufferGetPresentationTimeStamp(sb).seconds }
            var buf = [Float](repeating: 0, count: n * 2)
            let status = buf.withUnsafeMutableBytes { raw -> OSStatus in
                guard let base = raw.baseAddress else { return -1 }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: n * 8, destination: base)
            }
            if status != noErr { buf = [Float](repeating: 0, count: n * 2) }
            pcm.append(contentsOf: buf)
            count += n
            // Enough decoded past the end of the clip.
            if anchor + Double(count) / Double(Self.rate) > endSec + 0.05 { break }
        }
        if anchor >= 0 {
            YVMix.place(pcm, count: count, rate: Self.rate, from: (startSec - anchor) * Double(Self.rate),
                        into: &out, frames: frames)
        }
        Self.level(&out)
        return out
    }

    /// Brings every clip to about the same loudness, so a quiet ballad does not vanish after a loud one.
    private static func level(_ x: inout [Float]) {
        var sum = 0.0
        for v in x { sum += Double(v * v) }
        let rms = Float((sum / Double(max(x.count, 1))).squareRoot())
        if rms < 1e-4 { return }
        let g = min(max(0.16 / rms, 0.5), 2.5)
        for i in x.indices { x[i] *= g }
    }

    private static func mix(_ clips: [[Float]?]) -> [Int16] {
        let total = Int(YVTimeline.total * CGFloat(rate))
        var mix = [Float](repeating: 0, count: total * 2)
        for (k, c) in clips.enumerated() {
            guard let c else { continue }
            let a = YVTimeline.audioStart(k) - (k == 0 ? 0 : fade)
            let b = YVTimeline.audioEnd(k) + (k < 4 ? fade : 0)
            let first = Int(a * CGFloat(rate))
            let n = c.count / 2
            for j in 0..<n {
                let i = first + j
                if i < 0 || i >= total { continue }
                let t = CGFloat(i) / CGFloat(rate)
                var g: CGFloat = 1
                // Equal-power fades: in over the first 300 ms, out over the last 300 ms.
                if k == 0 {
                    g *= sin(.pi / 2 * YV.seg(t, 0, 0.2))
                } else {
                    g *= sin(.pi / 2 * YV.seg(t, a, a + 2 * fade))
                }
                if k < 4 { g *= cos(.pi / 2 * YV.seg(t, b - 2 * fade, b)) }
                mix[i * 2] += c[j * 2] * Float(g)
                mix[i * 2 + 1] += c[j * 2 + 1] * Float(g)
            }
        }
        var out = [Int16](repeating: 0, count: total * 2)
        for i in 0..<total {
            let t = CGFloat(i) / CGFloat(rate)
            // Dip 6 dB under the finale, fade out over the last 0.9 s.
            let g = Float(YV.lerp(1, 0.5, YV.seg(t, YVTimeline.collect, YVTimeline.collect + 0.5))
                * (1 - YV.seg(t, 29.1, YVTimeline.total)))
            for ch in 0...1 {
                let v = YVMix.limit(mix[i * 2 + ch] * g)
                out[i * 2 + ch] = Int16(max(-32767, min(32767, v * 32767)))
            }
        }
        return out
    }
}
