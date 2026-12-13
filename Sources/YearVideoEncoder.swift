import AVFoundation
import CoreImage
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Writes the video: each frame drawn with CoreGraphics straight into the H.264 encoder's own
/// buffer, stamped with its exact time (so drawing speed never changes the video's speed), and
/// the soundtrack handed to the AAC encoder alongside, half a second ahead of the pictures, into
/// one MP4.
///
/// Frames are drawn by several workers at once, each with its own copy of the scene (a scene keeps
/// laid-out text and caches that are not safe to share), while this one task hands them to the
/// writer in order. Whoever is free draws the next frame, so fast cores draw more than slow ones.
final class YVEncoder {
    private let out: URL

    init(_ out: URL) {
        self.out = out
    }

    struct Failed: Error {
        let why: String
    }

    /// `height` lines or the next size down: 1080p, 720p, 544x960. Sides in steps of 16, which
    /// every encoder takes (540 is not); 1080 is the one exception, the standard size every H.264
    /// encoder is built for.
    static func size(_ height: Int) -> (w: Int, h: Int, bitrate: Int) {
        let sizes = [(w: 1080, h: 1920, bitrate: 8_000_000), (w: 720, h: 1280, bitrate: 5_000_000),
                     (w: 544, h: 960, bitrate: 3_000_000)]
        return sizes.first { $0.h <= height } ?? sizes[sizes.count - 1]
    }

    func encode(newScene: @escaping () -> YearScene, pcm: [Int16], workers: Int, lines: Int,
                progress: @escaping (CGFloat) -> Void, onFrame: @escaping (UIImage) -> Void = { _ in }) async throws {
        let (width, height, bitrate) = Self.size(lines)
        try? FileManager.default.removeItem(at: out)
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                // A key frame every 2 s: the same picture, a lighter file.
                AVVideoMaxKeyFrameIntervalKey: YVTimeline.fps * 2,
                AVVideoExpectedSourceFrameRateKey: YVTimeline.fps,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ] as [String: Any],
        ])
        video.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: YVAudio.rate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000,
        ])
        audio.expectsMediaDataInRealTime = false
        // A failure while setting up lets go of the writer and its file too, so the next try
        // starts clean.
        do {
            guard writer.canAdd(video), writer.canAdd(audio) else { throw Failed(why: "writer refused a track") }
            writer.add(video)
            writer.add(audio)
            guard writer.startWriting() else { throw writer.error ?? Failed(why: "writer would not start") }
        } catch {
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: out)
            throw error
        }
        writer.startSession(atSourceTime: .zero)

        let frames = Int(YVTimeline.total) * YVTimeline.fps
        let count = max(workers, 1)
        // Room for every worker's frame and two more, so the frame waited on always has a buffer.
        let pipe = YVFramePipe(limit: count + 2)
        defer { pipe.stop() }
        let started = Date()
        do {
            guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? Failed(why: "no pixel buffers") }
            for _ in 0..<count {
                DispatchQueue.global(qos: .userInitiated).async {
                    let scene = newScene()
                    while let n = pipe.claim(total: frames) {
                        var made: CVPixelBuffer?
                        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &made)
                        guard let buffer = made else {
                            pipe.fail()
                            return
                        }
                        let t0 = Date()
                        Self.draw(scene, CGFloat(n) / CGFloat(YVTimeline.fps), into: buffer, width: width, height: height)
                        pipe.put(n, buffer, drawn: Date().timeIntervalSince(t0))
                    }
                }
            }

            let format = try Self.pcmFormat()
            let rate = YVAudio.rate
            let totalAudio = pcm.count / 2
            var audioPos = 0
            var waited = 0.0
            let preview = CIContext(options: [.cacheIntermediates: false])
            for n in 0..<frames {
                try Task.checkCancellation()
                let t = CGFloat(n) / CGFloat(YVTimeline.fps)
                // The sound runs half a second ahead, so the writer never waits on it.
                while audioPos < totalAudio && CGFloat(audioPos) / CGFloat(rate) < t + 0.5 {
                    try await Self.ready(audio, writer)
                    let step = min(rate / 10, totalAudio - audioPos)
                    let sb = try Self.audioBuffer(pcm, audioPos, step, format)
                    guard audio.append(sb) else { throw writer.error ?? Failed(why: "audio refused") }
                    audioPos += step
                }
                // In order: wait for this frame, whoever drew it.
                let w0 = Date()
                var buffer = pipe.take(n)
                while buffer == nil {
                    if pipe.failed { throw Failed(why: "no pixel buffer") }
                    try Task.checkCancellation()
                    try await Task.sleep(nanoseconds: 1_000_000)
                    buffer = pipe.take(n)
                }
                waited += Date().timeIntervalSince(w0)
                guard let frame = buffer else { continue }
                try await Self.ready(video, writer)
                // Twice a second, a small copy for the screen to show the video taking shape.
                if n % 15 == 0 {
                    let ci = CIImage(cvPixelBuffer: frame).transformed(by: CGAffineTransform(scaleX: 0.25, y: 0.25))
                    if let cg = preview.createCGImage(ci, from: ci.extent) { onFrame(UIImage(cgImage: cg)) }
                }
                let at = CMTime(value: CMTimeValue(n), timescale: CMTimeScale(YVTimeline.fps))
                guard adaptor.append(frame, withPresentationTime: at) else {
                    throw writer.error ?? Failed(why: "frame refused")
                }
                pipe.done()
                if n % 6 == 0 { progress(CGFloat(n) / CGFloat(frames)) }
            }
            while audioPos < totalAudio {
                try await Self.ready(audio, writer)
                let step = min(rate / 10, totalAudio - audioPos)
                guard audio.append(try Self.audioBuffer(pcm, audioPos, step, format)) else {
                    throw writer.error ?? Failed(why: "audio refused")
                }
                audioPos += step
            }
            video.markAsFinished()
            audio.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? Failed(why: "writer did not finish") }
            progress(1)
            let all = Date().timeIntervalSince(started)
            YVTimes.note("frames \(width)x\(height), \(count) workers: \(Int(all * 1000)) ms in all; drawing "
                + "\(Int(pipe.drawSeconds * 1000) / frames) ms a frame, waiting for frames \(Int(waited * 1000)) ms")
        } catch {
            pipe.stop()
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: out)
            throw error
        }
    }

    /// A frame of the scene, drawn on the 1080×1920 canvas scaled to the buffer.
    static func draw(_ scene: YearScene, _ t: CGFloat, into buffer: CVPixelBuffer, width: Int, height: Int) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                  space: YV.sRGB,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return }
        // Top-left origin, as UIKit draws.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.scaleBy(x: CGFloat(width) / YVTimeline.w, y: CGFloat(height) / YVTimeline.h)
        ctx.interpolationQuality = .medium
        UIGraphicsPushContext(ctx)
        scene.draw(ctx, t)
        UIGraphicsPopContext()
    }

    private static func ready(_ input: AVAssetWriterInput, _ writer: AVAssetWriter) async throws {
        while !input.isReadyForMoreMediaData {
            if writer.status == .failed { throw writer.error ?? Failed(why: "writer failed") }
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    private static func pcmFormat() throws -> CMAudioFormatDescription {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: Float64(YVAudio.rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2,
            mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0,
                                                    layout: nil, magicCookieSize: 0, magicCookie: nil,
                                                    extensions: nil, formatDescriptionOut: &format)
        guard status == noErr, let format else { throw Failed(why: "no audio format") }
        return format
    }

    /// `count` stereo frames of the soundtrack from frame `start`, stamped with their time.
    private static func audioBuffer(_ pcm: [Int16], _ start: Int, _ count: Int,
                                    _ format: CMAudioFormatDescription) throws -> CMSampleBuffer {
        let bytes = count * 4
        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
                                                        blockLength: bytes, blockAllocator: kCFAllocatorDefault,
                                                        customBlockSource: nil, offsetToData: 0, dataLength: bytes,
                                                        flags: 0, blockBufferOut: &block)
        guard status == noErr, let block else { throw Failed(why: "no audio block") }
        status = pcm.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base + start * 4, blockBuffer: block,
                                                 offsetIntoDestination: 0, dataLength: bytes)
        }
        guard status == noErr else { throw Failed(why: "audio copy failed") }
        var sample: CMSampleBuffer?
        status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
            sampleCount: count, presentationTimeStamp: CMTime(value: CMTimeValue(start), timescale: CMTimeScale(YVAudio.rate)),
            packetDescriptions: nil, sampleBufferOut: &sample)
        guard status == noErr, let sample else { throw Failed(why: "no audio sample") }
        return sample
    }
}

/// The frames between the workers and the writer: a worker claims the next number when there is
/// room, puts the drawn buffer back under its number, and the writer takes them in order.
final class YVFramePipe {
    private let cond = NSCondition()
    private let limit: Int
    private var next = 0
    private var inFlight = 0
    private var drawn: [Int: CVPixelBuffer] = [:]
    private var stopped = false
    private var broken = false
    private var drawTotal = 0.0

    init(limit: Int) {
        self.limit = limit
    }

    /// The next frame to draw, once there is room for it; nil when all are claimed or it stopped.
    func claim(total: Int) -> Int? {
        cond.lock()
        defer { cond.unlock() }
        while inFlight >= limit && !stopped { cond.wait() }
        if stopped || next >= total { return nil }
        inFlight += 1
        next += 1
        return next - 1
    }

    func put(_ n: Int, _ buffer: CVPixelBuffer, drawn seconds: Double) {
        cond.lock()
        drawn[n] = buffer
        drawTotal += seconds
        cond.unlock()
    }

    /// Frame `n` if it is drawn, without waiting.
    func take(_ n: Int) -> CVPixelBuffer? {
        cond.lock()
        defer { cond.unlock() }
        return drawn.removeValue(forKey: n)
    }

    /// A frame handed to the writer: its room goes to the next one.
    func done() {
        cond.lock()
        inFlight -= 1
        cond.broadcast()
        cond.unlock()
    }

    func fail() {
        cond.lock()
        broken = true
        cond.unlock()
        stop()
    }

    func stop() {
        cond.lock()
        stopped = true
        drawn.removeAll()
        cond.broadcast()
        cond.unlock()
    }

    var failed: Bool {
        cond.lock()
        defer { cond.unlock() }
        return broken
    }

    var drawSeconds: Double {
        cond.lock()
        defer { cond.unlock() }
        return drawTotal
    }
}

/// How long each part of making the year video takes, kept with the notes Settings › Report a
/// problem copies out, so a slow phone can be told apart from a slow connection.
enum YVTimes {
    static func ms(_ since: Date) -> Int { Int(Date().timeIntervalSince(since) * 1000) }

    static func note(_ message: String) {
        VideoArtLog.note("year video: \(message)")
    }
}
