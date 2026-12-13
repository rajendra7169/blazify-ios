import AVFoundation
import MediaToolbox
import os
import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Hears the beat of what Wrapped is playing, so the pages can move with it.
///
/// It sits in the song's own sound on its way to the speaker (a processing tap on the player's
/// item): no microphone, no permission. The bass is followed on its own, and a kick is a jump in
/// bass energy well above its recent average. Each kick is kept with the song time it will be
/// heard at, so the page pulses as the drum is heard rather than when it was decoded, which is a
/// good half second earlier.
final class WrappedBeatDetector {
    private static let beatSlots = 64
    private static let levelSlots = 256

    // Audio thread only.
    private var rate: Double = 44_100
    private var low: Float = 0
    private var lowSum: Float = 0
    private var allSum: Float = 0
    private var count = 0
    private var avgLow: Float = 0
    private var prevLow: Float = 0
    private var peak: Float = 0.05
    private var lastBeat: Double = -.infinity
    private var nextTime: Double = -1

    // Written by the audio thread, read by the pages, under the lock.
    private var lock = os_unfair_lock_s()
    private var beats = [Double](repeating: 0, count: WrappedBeatDetector.beatSlots)
    private var strengths = [Float](repeating: 0, count: WrappedBeatDetector.beatSlots)
    private var beatHead = 0
    private var levelTimes = [Double](repeating: 0, count: WrappedBeatDetector.levelSlots)
    private var levelValues = [Float](repeating: 0, count: WrappedBeatDetector.levelSlots)
    private var levelHead = 0

    func setRate(_ value: Double) {
        if value > 0 { rate = value }
    }

    /// `frames` samples per channel, the first heard at `time` seconds into the song (nil when
    /// the player did not say; it then follows on from the last buffer).
    func feed(channels: [UnsafePointer<Float>], frames: Int, time: Double?) {
        guard frames > 0, !channels.isEmpty else { return }
        var start = time ?? (nextTime >= 0 ? nextTime : 0)
        // A seek: the kicks heard so far belong to another part of the song.
        if nextTime >= 0, abs(start - nextTime) > 0.25 { reset() }
        if !start.isFinite { start = 0 }
        nextTime = start + Double(frames) / rate

        let a = 1 - Float(exp(-2 * Double.pi * 150 / rate))
        let hop = max(Int(rate / 86), 1) // about 11.6 ms
        let share = 1 / Float(channels.count)
        for f in 0..<frames {
            var mono: Float = 0
            for channel in channels { mono += channel[f] }
            mono *= share
            low += a * (mono - low)
            lowSum += low * low
            allSum += mono * mono
            count += 1
            if count >= hop {
                window(at: start + Double(f) / rate,
                       lowRms: (lowSum / Float(count)).squareRoot(),
                       allRms: (allSum / Float(count)).squareRoot())
                lowSum = 0
                allSum = 0
                count = 0
            }
        }
    }

    private func reset() {
        lastBeat = -.infinity
        os_unfair_lock_lock(&lock)
        beatHead = 0
        levelHead = 0
        os_unfair_lock_unlock(&lock)
    }

    private func window(at time: Double, lowRms: Float, allRms: Float) {
        // Loudness, scaled against the loudest the song has been lately.
        peak = max(allRms, peak * 0.9995, 0.02)
        let level = min(max(allRms / peak, 0), 1)

        // A kick: bass well above its average over the last half second, and rising.
        let rise = lowRms - prevLow
        prevLow = lowRms
        let isBeat = avgLow > 0.002
            && lowRms > avgLow * 1.45
            && rise > avgLow * 0.12
            && time - lastBeat > 0.27
        let strength = isBeat ? min(max((lowRms / avgLow - 1.2) / 1.3, 0.35), 1) : 0
        avgLow += (lowRms - avgLow) * 0.035
        if isBeat { lastBeat = time }

        os_unfair_lock_lock(&lock)
        levelTimes[levelHead % Self.levelSlots] = time
        levelValues[levelHead % Self.levelSlots] = level
        levelHead += 1
        if isBeat {
            beats[beatHead % Self.beatSlots] = time
            strengths[beatHead % Self.beatSlots] = strength
            beatHead += 1
        }
        os_unfair_lock_unlock(&lock)
    }

    /// 1 the moment a kick is heard, falling away over about a fifth of a second.
    func pulse(at now: Double) -> Double {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        let head = beatHead
        var k = 1
        while k <= min(head, Self.beatSlots) {
            let i = (head - k) % Self.beatSlots
            if beats[i] <= now {
                let age = (now - beats[i]) * 1000
                return age > 900 ? 0 : exp(-age / 170) * Double(strengths[i])
            }
            k += 1
        }
        return 0
    }

    /// How loud the song is right now, 0 to 1, against its own loudest.
    func level(at now: Double) -> Double {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        let head = levelHead
        var k = 1
        while k <= min(head, Self.levelSlots) {
            let i = (head - k) % Self.levelSlots
            if levelTimes[i] <= now { return Double(levelValues[i]) }
            k += 1
        }
        return 0
    }
}

/// Puts a `WrappedBeatDetector` in a player item's sound. The sound passes through untouched.
enum WrappedBeatTap {
    static func audioMix(for asset: AVAsset, detector: WrappedBeatDetector) async -> AVAudioMix? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let info = Unmanaged.passRetained(detector).toOpaque()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: info,
            init: beatTapInit,
            finalize: beatTapFinalize,
            prepare: beatTapPrepare,
            unprepare: nil,
            process: beatTapProcess)
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault, &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        guard status == noErr, let tap else {
            Unmanaged<WrappedBeatDetector>.fromOpaque(info).release()
            return nil
        }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }
}

private func beatDetector(_ tap: MTAudioProcessingTap) -> WrappedBeatDetector? {
    let storage: UnsafeMutableRawPointer? = MTAudioProcessingTapGetStorage(tap)
    return storage.map { Unmanaged<WrappedBeatDetector>.fromOpaque($0).takeUnretainedValue() }
}

private let beatTapInit: MTAudioProcessingTapInitCallback = { _, clientInfo, tapStorageOut in
    tapStorageOut.pointee = clientInfo
}

private let beatTapFinalize: MTAudioProcessingTapFinalizeCallback = { tap in
    let storage: UnsafeMutableRawPointer? = MTAudioProcessingTapGetStorage(tap)
    if let raw = storage { Unmanaged<WrappedBeatDetector>.fromOpaque(raw).release() }
}

private let beatTapPrepare: MTAudioProcessingTapPrepareCallback = { tap, _, format in
    beatDetector(tap)?.setRate(format.pointee.mSampleRate)
}

private let beatTapProcess: MTAudioProcessingTapProcessCallback = {
    tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in

    var range = CMTimeRange()
    let status = MTAudioProcessingTapGetSourceAudio(
        tap, numberFrames, bufferListInOut, flagsOut, &range, numberFramesOut)
    guard status == noErr, let detector = beatDetector(tap) else { return }

    // AVPlayer hands over non-interleaved Float32, one buffer per channel.
    let list = UnsafeMutableAudioBufferListPointer(bufferListInOut)
    var channels: [UnsafePointer<Float>] = []
    var frames = Int.max
    for buffer in list {
        guard let data = buffer.mData else { continue }
        channels.append(UnsafePointer(data.assumingMemoryBound(to: Float.self)))
        frames = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
    }
    guard !channels.isEmpty, frames != Int.max else { return }
    let start = range.start.seconds
    detector.feed(channels: channels, frames: frames, time: start.isFinite ? start : nil)
}

/// What the music is doing right now, for the pages to move with: `pulse` jumps to 1 on each kick
/// and falls away, `level` follows the loudness. Read only by the small pieces that move, each
/// from its own frame clock, so following the beat never redraws a whole page.
struct WrappedBeatSample {
    var pulse: Double = 0
    var level: Double = 0
}

final class WrappedBeat {
    /// Where the beat comes from: Wrapped's players. Nothing while Wrapped is closed.
    @MainActor var source: (@MainActor () -> WrappedBeatSample)?

    @MainActor private var frame: Date?
    @MainActor private var last = WrappedBeatSample()

    /// The beat at this frame. Every piece drawing the same frame gets the same answer, and the
    /// level is smoothed from frame to frame: quick to rise, slow to fall, like a level meter.
    @MainActor func sample(_ date: Date) -> WrappedBeatSample {
        if date == frame { return last }
        frame = date
        guard let raw = source?() else {
            last = WrappedBeatSample()
            return last
        }
        let target = raw.level
        last.level += (target - last.level) * (target > last.level ? 0.35 : 0.07)
        last.pulse = raw.pulse
        return last
    }
}

private struct WrappedBeatKey: EnvironmentKey {
    static let defaultValue = WrappedBeat()
}

extension EnvironmentValues {
    var wrappedBeat: WrappedBeat {
        get { self[WrappedBeatKey.self] }
        set { self[WrappedBeatKey.self] = newValue }
    }
}

/// Grows a view by `amount` (0.04 = 4 %) on each kick.
struct WrappedBeatScale: ViewModifier {
    let amount: Double
    @Environment(\.wrappedBeat) private var beat

    func body(content: Content) -> some View {
        TimelineView(.animation) { context in
            content.scaleEffect(1 + amount * beat.sample(context.date).pulse)
        }
    }
}

extension View {
    func wrappedBeatScale(_ amount: Double) -> some View {
        modifier(WrappedBeatScale(amount: amount))
    }
}

/// A small equalizer: four bars dancing to the loudness, jumping together on each kick.
struct WrappedBeatBars: View {
    @Environment(\.wrappedBeat) private var beat
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        TimelineView(.animation) { context in
            let now = beat.sample(context.date)
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 600)
            Canvas { ctx, size in
                let bar = size.width / 7
                let level: Double = Double(now.level)
                let pulse: Double = Double(now.pulse)
                for i in 0..<4 {
                    let n: Double = Double(i)
                    let speed: Double = 7 + n * 2.3
                    let phase: Double = t * speed + n * 1.9
                    let wave: Double = 0.5 + 0.5 * sin(phase)
                    let swing: Double = 0.55 + 0.45 * wave
                    let raw: Double = 0.18 + 0.55 * level * swing + 0.35 * pulse
                    let v: Double = min(max(raw, 0.15), 1)
                    let h: CGFloat = size.height * CGFloat(v)
                    let rect = CGRect(x: CGFloat(i) * bar * 2, y: size.height - h, width: bar, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: bar / 2), with: .color(palette.accent))
                }
            }
        }
        .frame(width: 16, height: 14)
        .accessibilityHidden(true)
    }
}

/// True where motion costs more than it gives: phones under 3 GB or with four cores or fewer,
/// Low Power Mode, and Reduce Motion. Things then hold still.
enum WrappedMotion {
    @MainActor static func calm() -> Bool {
        let info = ProcessInfo.processInfo
        return info.physicalMemory < 3 * 1024 * 1024 * 1024
            || info.activeProcessorCount <= 4
            || info.isLowPowerModeEnabled
            || UIAccessibility.isReduceMotionEnabled
    }
}
