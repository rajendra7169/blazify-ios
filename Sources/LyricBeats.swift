import AVFoundation
import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// A beat in the clip: when (seconds on the video's clock) and how strong, 0 to 1.
struct LyricBeat: Equatable {
    let t: Double
    let strength: Double
}

/// Finds the beats of a clip already in hand: the kick (bass through a 150 Hz low-pass) and
/// the whole sound, each compared with the 300 ms before it, and the clearest jumps kept at
/// least a quarter of a second apart. Seeing the whole clip at once means no warm-up at its
/// start. The same steps as the Android app.
enum LyricBeats {
    private static let hopS = 0.01

    /// `mono` is the clip's sound, one channel, at `rate` samples a second.
    static func find(_ mono: [Float], rate: Double) -> [LyricBeat] {
        let hop = Int(rate * hopS)
        guard hop > 0 else { return [] }
        let n = mono.count / hop
        guard n >= 40 else { return [] }
        var lowEnv = [Float](repeating: 0, count: n)
        var allEnv = [Float](repeating: 0, count: n)
        let a = Float(1 - exp(-2 * Double.pi * 150 / rate))
        var low: Float = 0
        for i in 0..<n {
            var ls: Float = 0, asum: Float = 0
            for f in (i * hop)..<((i + 1) * hop) {
                let v = mono[f]
                low += a * (v - low)
                ls += low * low
                asum += v * v
            }
            lowEnv[i] = (ls / Float(hop)).squareRoot()
            allEnv[i] = (asum / Float(hop)).squareRoot()
        }
        let lowOn = onsets(lowEnv)
        let allOn = onsets(allEnv)
        let on = (0..<n).map { lowOn[$0] * 0.7 + allOn[$0] * 0.3 }

        let mean = on.reduce(0, +) / Float(n)
        let sd = (on.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(n)).squareRoot()
        let threshold = mean + 0.6 * sd
        guard let top = on.max(), top > 0 else { return [] }
        var out: [LyricBeat] = []
        let reach = 12   // 120 ms each side
        for i in 1..<(n - 1) {
            let v = on[i]
            if v < threshold { continue }
            var peak = true
            for j in max(0, i - reach)...min(n - 1, i + reach) where on[j] > v || (on[j] == v && j < i) {
                peak = false
                break
            }
            if !peak { continue }
            let t = Double(i) * hopS
            if let last = out.last, t - last.t < 0.25 { continue }
            out.append(LyricBeat(t: t, strength: Double(min(max(v / top, 0), 1))))
        }
        return out
    }

    /// How much each moment jumps above the 300 ms before it, scaled 0 to 1.
    private static func onsets(_ env: [Float]) -> [Float] {
        var out = [Float](repeating: 0, count: env.count)
        let back = 30
        var sum: Float = 0
        for i in env.indices {
            let count = min(i, back)
            let avg = count == 0 ? env[i] : sum / Float(count)
            out[i] = max(env[i] - avg, 0)
            sum += env[i]
            if i >= back { sum -= env[i - back] }
        }
        guard let m = out.max(), m > 0 else { return out }
        return out.map { $0 / m }
    }

    /// The song's sound from `from` for `seconds`, mixed to one channel at 22 050 Hz.
    static func read(_ song: URL, from: Double, seconds: Double) async throws -> (samples: [Float], rate: Double) {
        let rate = 22_050.0
        let asset = AVURLAsset(url: song)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return ([], rate) }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600),
                                       duration: CMTime(seconds: seconds, preferredTimescale: 600))
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        guard reader.canAdd(output) else { return ([], rate) }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? LyricVideoError.noSound }
        var samples: [Float] = []
        samples.reserveCapacity(Int(rate * seconds))
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            chunk.withUnsafeMutableBytes { raw in
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
            }
            samples.append(contentsOf: chunk)
        }
        return (samples, rate)
    }
}
