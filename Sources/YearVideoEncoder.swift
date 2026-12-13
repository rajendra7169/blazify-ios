import AVFoundation
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Writes the video: each frame drawn with CoreGraphics straight into the H.264 encoder's own
/// buffer, stamped with its exact time (so drawing speed never changes the video's speed), and
/// the soundtrack handed to the AAC encoder alongside, half a second ahead of the pictures, into
/// one MP4.
final class YVEncoder {
    private let out: URL

    init(_ out: URL) {
        self.out = out
    }

    struct Failed: Error {
        let why: String
    }

    func encode(_ scene: YearScene, pcm: [Int16], width: Int = 1080, height: Int = 1920,
                bitrate: Int = 8_000_000, progress: @escaping (CGFloat) -> Void) async throws {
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
        guard writer.canAdd(video), writer.canAdd(audio) else { throw Failed(why: "writer refused a track") }
        writer.add(video)
        writer.add(audio)
        guard writer.startWriting() else { throw writer.error ?? Failed(why: "writer would not start") }
        writer.startSession(atSourceTime: .zero)

        do {
            let format = try Self.pcmFormat()
            let rate = YVAudio.rate
            let totalAudio = pcm.count / 2
            var audioPos = 0
            let frames = Int(YVTimeline.total) * YVTimeline.fps
            for n in 0..<frames {
                try Task.checkCancellation()
                let t = CGFloat(n) / CGFloat(YVTimeline.fps)
                // The sound runs half a second ahead, so the writer never waits on it.
                while audioPos < totalAudio && CGFloat(audioPos) / CGFloat(rate) < t + 0.5 {
                    try await Self.ready(audio, writer)
                    let count = min(rate / 10, totalAudio - audioPos)
                    let sb = try Self.audioBuffer(pcm, audioPos, count, format)
                    guard audio.append(sb) else { throw writer.error ?? Failed(why: "audio refused") }
                    audioPos += count
                }
                try await Self.ready(video, writer)
                guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? Failed(why: "no pixel buffers") }
                var made: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &made)
                guard let buffer = made else { throw Failed(why: "no pixel buffer") }
                Self.draw(scene, t, into: buffer, width: width, height: height)
                let at = CMTime(value: CMTimeValue(n), timescale: CMTimeScale(YVTimeline.fps))
                guard adaptor.append(buffer, withPresentationTime: at) else {
                    throw writer.error ?? Failed(why: "frame refused")
                }
                if n % 6 == 0 { progress(CGFloat(n) / CGFloat(frames)) }
            }
            while audioPos < totalAudio {
                try await Self.ready(audio, writer)
                let count = min(rate / 10, totalAudio - audioPos)
                guard audio.append(try Self.audioBuffer(pcm, audioPos, count, format)) else {
                    throw writer.error ?? Failed(why: "audio refused")
                }
                audioPos += count
            }
            video.markAsFinished()
            audio.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? Failed(why: "writer did not finish") }
            progress(1)
        } catch {
            writer.cancelWriting()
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
