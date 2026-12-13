import AVFoundation
import CoreImage
import CryptoKit
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Builds a lyric video on the phone: each frame drawn by the look, written to an H.264
/// file, then the song's own sound for the clip laid under it. Nothing leaves the phone
/// except the one fetch of the song when no copy of it is kept.
enum LyricVideoMaker {
    enum Phase { case song, drawing }

    /// The output size: 720 × 1280, vertical.
    static let outWidth = 720
    static let outHeight = 1280

    private static var dir: URL {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("lyricvideo", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private static var audioDir: URL {
        let d = dir.appendingPathComponent("audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // MARK: Loading

    /// The clip, the cover and its colour, ready for every look. Nil when the lyrics have no
    /// times or nothing usable was picked.
    /// The video's data for these edits; the cover and its colour are fetched once.
    static func load(_ r: LyricVideoRequest, edits: ClipEdits = ClipEdits()) async -> LyricVideoData? {
        let picked: LyricClip?
        if let range = edits.range {
            picked = LyricClip.range(r.lines, from: range.from, to: range.to, duration: r.duration)
        } else {
            picked = LyricClip.of(r.lines, selected: r.selected, duration: r.duration,
                                  length: edits.length.seconds)
        }
        guard let clip = picked else { return nil }
        let kept = lock.withLock { art }
        let a: Art
        if let kept, kept.id == r.videoId {
            a = kept
        } else {
            let cover = await image(r.artURL) ?? placeholder()
            a = Art(id: r.videoId, cover: cover, backdrop: blurred(cover), color: averageColor(cover))
            lock.withLock { art = a }
        }
        return LyricVideoData(
            videoId: r.videoId, title: r.title, artist: r.artist, cover: a.cover, backdrop: a.backdrop,
            color: a.color, lines: clip.videoLines(r.lines, shift: edits.shift, texts: edits.texts),
            seconds: clip.seconds, songStart: clip.start, songEnd: clip.end, songDuration: r.duration,
            logo: UIImage(named: "blaze_logo") ?? UIImage(),
            logoWhite: UIImage(named: "blaze_logo_white") ?? UIImage(),
            entryIndex: clip.lines)
    }

    private struct Art {
        let id: String
        let cover: UIImage
        let backdrop: UIImage
        let color: UIColor
    }

    private static var art: Art?

    /// Colours that suit the photos, or the cover when there are none.
    static func colours(_ data: LyricVideoData, _ photos: PhotoSet) async -> [UInt32] {
        let pictures = photos.isEmpty ? [data.cover] : photos.images
        return await Task.detached(priority: .utility) { LyricColours.swatches(pictures) }.value
    }

    private static func image(_ url: URL?) async -> UIImage? {
        guard let url else { return nil }
        if url.isFileURL { return UIImage(contentsOfFile: url.path) }
        var text = url.absoluteString
        text = text.replacingOccurrences(of: #"=w\d+-h\d+"#, with: "=w800-h800", options: .regularExpression)
        text = text.replacingOccurrences(of: #"=s\d+"#, with: "=s800", options: .regularExpression)
        guard let big = URL(string: text),
              let (data, _) = try? await URLSession.shared.data(from: big) else { return nil }
        return UIImage(data: data)
    }

    private static func placeholder() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 800, height: 800), format: format).image { ctx in
            UIColor(red: 0.165, green: 0.102, blue: 0.047, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 800))
        }
    }

    private static let ci = CIContext(options: nil)

    /// The cover's colour, pushed towards a vivid tone the way a palette's vibrant swatch is.
    static func averageColor(_ image: UIImage) -> UIColor {
        guard let input = CIImage(image: image),
              let filter = CIFilter(name: "CIAreaAverage",
                                    parameters: [kCIInputImageKey: input,
                                                 kCIInputExtentKey: CIVector(cgRect: input.extent)]),
              let out = filter.outputImage else { return UIColor(red: 1, green: 0.655, blue: 0.149, alpha: 1) }
        var px = [UInt8](repeating: 0, count: 4)
        ci.render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                  format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let c = UIColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.12 { return UIColor(red: 1, green: 0.655, blue: 0.149, alpha: 1) }
        return UIColor(hue: h, saturation: min(s * 1.6, 1), brightness: max(b, 0.7), alpha: 1)
    }

    /// The cover cropped to the frame, blurred soft and darkened, at half size.
    static func blurred(_ image: UIImage) -> UIImage {
        let w: CGFloat = 540, h: CGFloat = 960
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let crop = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { _ in
            image.draw(in: LV.aspectFill(image.size, in: CGRect(x: 0, y: 0, width: w, height: h)))
        }
        guard let input = CIImage(image: crop) else { return crop }
        let blurred = input.clampedToExtent()
            .applyingGaussianBlur(sigma: 18)
            .cropped(to: input.extent)
            .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.12,
                                                            kCIInputSaturationKey: 1.15])
        guard let cg = ci.createCGImage(blurred, from: input.extent) else { return crop }
        return UIImage(cgImage: cg)
    }

    // MARK: Photos

    /// The person's photos, each cropped to fill the video's frame at the size it is made, so
    /// a frame never scales a 12-megapixel picture. Photos already cropped are kept, not redone.
    static func photos(_ picked: [(id: String, data: Data)], adding to: PhotoSet) async -> PhotoSet {
        await Task.detached(priority: .userInitiated) { () -> PhotoSet in
            var ids = to.ids
            var images = to.images
            for item in picked where !ids.contains(item.id) && ids.count < PhotoSet.maxPhotos {
                guard let image = UIImage(data: item.data) else { continue }
                ids.append(item.id)
                images.append(crop(image, width: CGFloat(outWidth), height: CGFloat(outHeight)))
            }
            return PhotoSet(ids: ids, images: images)
        }.value
    }

    static func crop(_ image: UIImage, width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            image.draw(in: LV.aspectFill(image.size, in: CGRect(x: 0, y: 0, width: width, height: height)))
        }
    }

    // MARK: Making

    /// Makes the MP4 with the song's sound, or hands back the one already made from the same
    /// lines and look.
    static func make(_ data: LyricVideoData, spec: LyricSpec,
                     progress: @escaping (Phase, Double) -> Void,
                     preview: @escaping (UIImage) -> Void = { _ in }) async throws -> URL {
        if let done = ready(data, spec: spec) { return done }
        progress(.song, 0)
        var song = try await songFile(data.videoId)
        var found: [LyricBeat]
        do {
            found = try await beatsOf(data, song: song)
        } catch {
            // The copy on the phone could not be read: fetch the song afresh and read again.
            song = try await songFile(data.videoId, fresh: true)
            found = (try? await beatsOf(data, song: song)) ?? []
        }
        progress(.song, 1)
        try Task.checkCancellation()
        let out = file(data, spec: spec)
        let picture = dir.appendingPathComponent(out.lastPathComponent + ".picture.mp4")
        try? FileManager.default.removeItem(at: picture)
        try await encode(scene: LyricScenes.make(spec, data, beats: found), seconds: data.seconds, to: picture,
                         frameH: spec.frameH,
                         progress: { progress(.drawing, $0) }, preview: preview)
        try Task.checkCancellation()
        let part = dir.appendingPathComponent(out.lastPathComponent + ".part.mp4")
        try? FileManager.default.removeItem(at: part)
        do {
            try await mux(picture: picture, song: song, from: data.songStart, seconds: data.seconds, to: part)
        } catch {
            try await mux(picture: picture, song: try await songFile(data.videoId, fresh: true),
                          from: data.songStart, seconds: data.seconds, to: part)
        }
        try? FileManager.default.removeItem(at: picture)
        try? FileManager.default.removeItem(at: out)
        try FileManager.default.moveItem(at: part, to: out)
        try? key(data, spec: spec).write(to: keyFile(out), atomically: true, encoding: .utf8)
        tidy()
        return out
    }

    static func ready(_ data: LyricVideoData, spec: LyricSpec) -> URL? {
        let out = file(data, spec: spec)
        guard let k = try? String(contentsOf: keyFile(out), encoding: .utf8), k == key(data, spec: spec),
              let size = (try? FileManager.default.attributesOfItem(atPath: out.path))?[.size] as? Int,
              size > 0 else { return nil }
        return out
    }

    /// The same video with no sound, for posting with the app's own copy of the song (it then
    /// joins that song's page, and is never muted): only the picture is copied.
    static func withoutSound(_ video: URL) async throws -> URL {
        let out = dir.appendingPathComponent(video.deletingPathExtension().lastPathComponent + "-nosound.mp4")
        if FileManager.default.fileExists(atPath: out.path) { return out }
        let asset = AVURLAsset(url: video)
        let comp = AVMutableComposition()
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              let into = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw LyricVideoError.failed }
        let range = try await track.load(.timeRange)
        try into.insertTimeRange(range, of: track, at: .zero)
        try await export(comp, to: out)
        return out
    }

    /// Drops the fetched songs but the newest few, and the videos but the newest nine.
    static func tidy() {
        let fm = FileManager.default
        func newest(_ urls: [URL]) -> [URL] {
            urls.sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return a > b
            }
        }
        let videos = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]))?
            .filter { $0.pathExtension == "mp4" && !$0.lastPathComponent.contains("-nosound") } ?? []
        for v in newest(videos).dropFirst(9) {
            try? fm.removeItem(at: v)
            try? fm.removeItem(at: keyFile(v))
        }
        let songs = (try? fm.contentsOfDirectory(at: audioDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for s in newest(songs).dropFirst(3) { try? fm.removeItem(at: s) }
    }

    private static func file(_ data: LyricVideoData, spec: LyricSpec) -> URL {
        let safe = String(data.title.filter { $0.isLetter || $0.isNumber || $0 == " " }
            .trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "-").prefix(40))
        return dir.appendingPathComponent("Blazify-\(safe.isEmpty ? "song" : safe)-\(spec.id).mp4")
    }

    private static func keyFile(_ out: URL) -> URL {
        out.deletingLastPathComponent().appendingPathComponent(out.lastPathComponent + ".key")
    }

    /// Everything that changes the picture or sound, hashed: the same key means the same video.
    private static func key(_ data: LyricVideoData, spec: LyricSpec) -> String {
        var text = "7|\(spec.id)|\(outHeight)|\(data.videoId)|\(data.songStart)-\(data.songEnd)|\(data.title)|\(data.artist)|"
        for line in data.lines { text += "\(line.text)@\(line.start);" }
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Beats

    private static let lock = NSLock()
    private static var beatCache: (key: String, beats: [LyricBeat])?

    private static func clipKey(_ data: LyricVideoData) -> String {
        "\(data.videoId)@\(data.songStart)-\(data.songEnd)"
    }

    /// The beats of this clip if its sound is in hand already, else none yet.
    static func beats(_ data: LyricVideoData) -> [LyricBeat] {
        let key = clipKey(data)
        return lock.withLock { () -> [LyricBeat] in
            guard let cached = beatCache, cached.key == key else { return [] }
            return cached.beats
        }
    }

    /// A scene drawn with whatever beats are known, for the previews.
    static func scene(_ data: LyricVideoData, _ spec: LyricSpec) -> LyricScene {
        LyricScenes.make(spec, data, beats: beats(data))
    }

    /// Gets the song's sound and finds its beats while the person is still choosing, so the
    /// previews change photos on the beat and Make has the sound waiting.
    @discardableResult
    static func prepare(_ data: LyricVideoData) async throws -> [LyricBeat] {
        do {
            return try await beatsOf(data, song: try await songFile(data.videoId))
        } catch {
            // A kept copy with a hole in it: once more, from the song's address.
            return try await beatsOf(data, song: try await songFile(data.videoId, fresh: true))
        }
    }

    /// The song's sound to listen to the chosen part from: the one in hand, or fetched like
    /// Make would.
    static func listenFile(_ data: LyricVideoData) async throws -> URL {
        try await songFile(data.videoId)
    }

    private static func beatsOf(_ data: LyricVideoData, song: URL) async throws -> [LyricBeat] {
        let key = clipKey(data)
        let cached = lock.withLock { beatCache }
        if let cached, cached.key == key { return cached.beats }
        let sound = try await LyricBeats.read(song, from: data.songStart, seconds: data.seconds)
        let found = LyricBeats.find(sound.samples, rate: sound.rate)
        lock.withLock { beatCache = (key, found) }
        return found
    }

    // MARK: Sound

    /// The song as a file on the phone: a download, a kept copy, an imported file, or
    /// fetched once now and kept for the other looks.
    private static func songFile(_ id: String, fresh: Bool = false) async throws -> URL {
        let fetched = audioDir.appendingPathComponent("\(id).m4a")
        if fresh {
            try? FileManager.default.removeItem(at: fetched)
            return try await download(id, to: fetched)
        }
        let kept: URL? = await MainActor.run {
            Downloads.shared.localAudioURL(for: id)
                ?? AudioCache.shared.cachedURL(for: id)
                ?? LocalMusic.shared.localAudioURL(for: id)
        }
        if let kept { return kept }
        if FileManager.default.fileExists(atPath: fetched.path) { return fetched }
        return try await download(id, to: fetched)
    }

    private static func download(_ id: String, to fetched: URL) async throws -> URL {
        guard let stream = await YouTube.streamURL(for: id) else { throw LyricVideoError.noSound }
        var req = URLRequest(url: stream.url)
        req.setValue(YouTube.visionUA, forHTTPHeaderField: "User-Agent")
        let (tmp, response) = try await URLSession.shared.download(for: req)
        guard (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { throw LyricVideoError.noSound }
        try? FileManager.default.removeItem(at: fetched)
        try FileManager.default.moveItem(at: tmp, to: fetched)
        return fetched
    }

    /// The drawn picture with the song's sound from `from` for `seconds` under it.
    private static func mux(picture: URL, song: URL, from: Double, seconds: Double, to out: URL) async throws {
        let video = AVURLAsset(url: picture)
        let audio = AVURLAsset(url: song)
        let comp = AVMutableComposition()
        guard let vTrack = try await video.loadTracks(withMediaType: .video).first,
              let vInto = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw LyricVideoError.failed }
        let length = CMTime(seconds: seconds, preferredTimescale: 600)
        try vInto.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: vTrack, at: .zero)
        if let aTrack = try await audio.loadTracks(withMediaType: .audio).first,
           let aInto = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let start = CMTime(seconds: from, preferredTimescale: 600)
            try aInto.insertTimeRange(CMTimeRange(start: start, duration: length), of: aTrack, at: .zero)
        } else {
            throw LyricVideoError.noSound
        }
        try await export(comp, to: out)
    }

    private static func export(_ asset: AVAsset, to out: URL) async throws {
        try? FileManager.default.removeItem(at: out)
        // Passthrough copies both tracks as they are; a song whose sound cannot be copied
        // into an MP4 as it is gets encoded instead.
        for preset in [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality] {
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            session.outputURL = out
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = true
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { done.resume() }
            }
            if session.status == .completed { return }
            try? FileManager.default.removeItem(at: out)
        }
        throw LyricVideoError.failed
    }

    // MARK: Picture

    /// Draws every frame of the scene and writes them as H.264 at 30 fps.
    static func encode(scene: LyricScene, seconds: Double, to out: URL, frameH: CGFloat = LV.H,
                       progress: @escaping (Double) -> Void,
                       preview: @escaping (UIImage) -> Void) async throws {
        // A feed or square frame keeps the width; the height follows, even for the encoder.
        let outHeight = Int((CGFloat(outWidth) * frameH / LV.W / 2).rounded()) * 2
        let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: outWidth,
            AVVideoHeightKey: outHeight,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 6_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: outWidth,
                kCVPixelBufferHeightKey as String: outHeight,
            ])
        guard writer.canAdd(input) else { throw LyricVideoError.failed }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? LyricVideoError.failed }
        writer.startSession(atSourceTime: .zero)

        let frames = max(Int((seconds * Double(LV.fps)).rounded()), 1)
        let k = CGFloat(outWidth) / LV.W
        let space = CGColorSpaceCreateDeviceRGB()
        do {
            for i in 0..<frames {
                try Task.checkCancellation()
                while !input.isReadyForMoreMediaData {
                    try await Task.sleep(nanoseconds: 2_000_000)
                }
                guard let pool = adaptor.pixelBufferPool else { throw LyricVideoError.failed }
                var made: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                guard let buffer = made else { throw LyricVideoError.failed }
                let t = Double(i) / Double(LV.fps)
                CVPixelBufferLockBaseAddress(buffer, [])
                if let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: outWidth, height: outHeight,
                                     bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                     space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                         | CGBitmapInfo.byteOrder32Little.rawValue) {
                    // UIKit's way up: the origin at the top left.
                    c.translateBy(x: 0, y: CGFloat(outHeight))
                    c.scaleBy(x: k, y: -k)
                    c.setFillColor(UIColor.black.cgColor)
                    c.fill(CGRect(x: 0, y: 0, width: LV.W, height: frameH))
                    UIGraphicsPushContext(c)
                    scene.draw(c, t)
                    UIGraphicsPopContext()
                }
                CVPixelBufferUnlockBaseAddress(buffer, [])
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i),
                                                                          timescale: CMTimeScale(LV.fps))) else {
                    throw writer.error ?? LyricVideoError.failed
                }
                progress(Double(i + 1) / Double(frames))
                if i % 15 == 0 { preview(LyricScenes.still(scene, t, height: 480)) }
            }
        } catch {
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            writer.finishWriting { done.resume() }
        }
        guard writer.status == .completed else { throw writer.error ?? LyricVideoError.failed }
    }
}

enum LyricVideoError: Error {
    case failed
    case noSound
}
