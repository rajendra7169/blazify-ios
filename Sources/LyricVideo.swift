import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Lyrics as a video: what one video shows and how each look draws a frame of it.
///
/// Every look draws on a 1080 × 1920 canvas with its origin at the top left; the
/// encoder scales that to the size it writes. A frame is a pure function of the time,
/// so the preview, the stills on the look cards and the encoder all draw the same thing.
/// The same looks, numbers and timings as the Android app.

// MARK: - What the lyrics screen hands over

/// One word of a line on the video's clock, in seconds.
struct VideoWord: Equatable {
    let text: String
    let start: Double
    let end: Double
}

/// One line of the video: its words, and when it is sung on the video's clock.
struct VideoLine: Equatable {
    let text: String
    let start: Double
    let end: Double
    let words: [VideoWord]
}

/// The song, its lyrics and the lines picked on the lyrics screen.
struct LyricVideoRequest: Identifiable {
    let id = UUID()
    let videoId: String
    let title: String
    let artist: String
    let artURL: URL?
    /// Seconds; 0 when unknown.
    let duration: Double
    let lines: [LyricLine]
    let selected: [Int]
    /// Opened straight from the lyrics screen: starts on choosing the part of the song.
    var direct = false
    /// The lyrics came without times, and `lines` carry times spread over the song by
    /// `LyricClip.estimated`.
    var estimated = false
    /// Pauses the song playing in the app, so Listen is heard on its own.
    var pauseSong: (() -> Void)? = nil
}

/// The looks a lyric video can take; Your style is the person's photos and text animation.
enum LyricVideoLook: String, CaseIterable, Identifiable {
    case cover, photos, poster, paper, custom

    var id: String { rawValue }

    var name: String {
        switch self {
        case .cover: return String(localized: "Cover")
        case .photos: return String(localized: "Photos")
        case .poster: return String(localized: "Poster")
        case .paper: return String(localized: "Paper")
        case .custom: return String(localized: "Your style")
        }
    }
}

/// The stretch of the song a lyric video covers and the lines it shows. Seconds.
struct LyricClip: Equatable {
    let start: Double
    let end: Double
    let lines: [Int]

    var seconds: Double { end - start }

    /// The video starts this long before the first line, so it lands on a moving picture.
    static let lead = 0.7
    static let tail = 0.7
    static let minLength = 6.0
    static let maxLength = 30.0
    /// A line counts as still being sung this long at most: past it is music before the next.
    static let sungMax = 8.0

    static func usable(_ line: LyricLine) -> Bool {
        line.text.contains { $0.isLetter || $0.isNumber }
    }

    /// True when the lyrics carry times, so a video can follow them.
    static func synced(_ lines: [LyricLine]) -> Bool {
        lines.filter { $0.time > 0 }.count >= 4
    }

    /// When line `i` stops being sung: the next line that starts later, else four seconds on.
    static func lineEnd(_ lines: [LyricLine], _ i: Int) -> Double {
        let next = lines[(i + 1)...].first { $0.time > lines[i].time }?.time
        return next ?? (lines[i].time + 4)
    }

    /// From the first picked line to the end of the last, with the lines in between, kept to
    /// 6–30 s: a longer pick loses lines from the end, a shorter one runs on into the music.
    /// Nil when the lyrics have no times or nothing usable was picked.
    static func of(_ lines: [LyricLine], selected: [Int], duration: Double, length: Double = 0) -> LyricClip? {
        guard synced(lines) else { return nil }
        let picked = selected.filter { lines.indices.contains($0) }.sorted()
        guard let first = picked.first, let last = picked.last else { return nil }
        var shown = (first...last).filter { usable(lines[$0]) }
        guard let firstShown = shown.first else { return nil }
        // A line timed past the song's end is not a real time (plain lyrics get stand-ins).
        if duration > 0, lines[firstShown].time >= duration { return nil }
        let start = max(lines[firstShown].time - lead, 0)
        // A set length: from the first picked line on, with every line that starts in it.
        if length > 0 {
            var end = start + length
            if duration > 0 { end = min(end, duration) }
            let firstTime = lines[firstShown].time
            let all = lines.indices.filter { i in
                i >= firstShown && usable(lines[i]) && lines[i].time >= firstTime && lines[i].time < end - 1
            }
            if all.isEmpty || end - start < 2 { return nil }
            return LyricClip(start: start, end: end, lines: all)
        }
        var end = lineEnd(lines, shown.last!) + tail
        if end - start > maxLength {
            shown = shown.filter { lines[$0].time < start + maxLength - 1.5 }
            guard let lastShown = shown.last else { return nil }
            end = min(lineEnd(lines, lastShown) + tail, start + maxLength)
        }
        if end - start < minLength { end = start + minLength }
        if duration > 0, end > duration { end = max(duration, lines[shown.last!].time + 1) }
        return LyricClip(start: start, end: end, lines: shown)
    }

    /// Plain lyrics (most Nepali and Hindi songs have only these) carry no times, so their lines
    /// are spread evenly over the song, from just after the intro to just before the end. The
    /// words then follow the song roughly rather than to the beat, and the person can move the
    /// part until they match. Nil for a song too short or with too few lines to spread.
    static func estimated(_ lines: [LyricLine], duration: Double) -> [LyricLine]? {
        guard duration >= 30 else { return nil }
        let count = lines.filter { usable($0) }.count
        guard count >= 4 else { return nil }
        let from = duration * 0.08
        let step = duration * 0.84 / Double(count)
        var k = 0
        return lines.map { line in
            // A line with no words takes the time of the next sung one, so times never go back.
            let time = from + step * Double(k)
            if usable(line) { k += 1 }
            return LyricLine(time: time, text: line.text)
        }
    }

    /// A part of the song the person marked by time, with every line sung in it: a line
    /// already going at the start counts, one starting in the last second does not.
    /// Nil when no words fall in it.
    static func range(_ lines: [LyricLine], from: Double, to: Double, duration: Double) -> LyricClip? {
        guard synced(lines) else { return nil }
        let start = max(from, 0)
        let end = duration > 0 ? min(to, duration) : to
        guard end - start >= 2 else { return nil }
        let shown = lines.indices.filter { i in
            let line = lines[i]
            return usable(line) && (duration <= 0 || line.time < duration) && line.time < end - 1
                && min(lineEnd(lines, i), line.time + sungMax) > start + 1
        }
        guard !shown.isEmpty else { return nil }
        return LyricClip(start: start, end: end, lines: shown)
    }

    /// The lines on the video's clock, each word with its time: the lyrics' own word
    /// stamps when they match the line, otherwise the line's time spread over its words.
    /// `shift` moves the words earlier (positive) or later against the sound; `texts` are
    /// lines whose words were fixed, by the lyric's index.
    func videoLines(_ lines: [LyricLine], shift: Double = 0, texts: [Int: String] = [:]) -> [VideoLine] {
        let length = seconds
        let base = start + shift
        return self.lines.map { i in
            let line = lines[i]
            let s = max(line.time - base, 0)
            let next = lines[(i + 1)...].first { $0.time > line.time }?.time
            let e = max(min(next.map { $0 - base } ?? s + 4, length - 0.2), s + 0.4)
            let fixed = texts[i]
            let text = (fixed ?? line.text).trimmingCharacters(in: .whitespacesAndNewlines)
            // Fixed words lose the provider's word stamps; the line's time is spread over them.
            let source = fixed == nil ? line : LyricLine(time: line.time, text: text)
            return VideoLine(text: text, start: s, end: e,
                             words: LyricClip.words(text, line: source, start: s, end: e, base: base))
        }
    }

    /// Each whitespace word of `text` with its time. Word stamps from the provider are
    /// often syllables, so they are walked letter by letter onto the words they spell.
    static func words(_ text: String, line: LyricLine, start: Double, end: Double,
                      base: Double) -> [VideoWord] {
        let tokens = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty else { return [] }
        let timed = line.words.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        let letters = tokens.map { $0.count }
        if !timed.isEmpty,
           timed.reduce(0, { $0 + $1.text.filter { !$0.isWhitespace }.count }) == letters.reduce(0, +) {
            var out: [VideoWord] = []
            var w = 0, used = 0
            for (k, token) in tokens.enumerated() {
                var need = letters[k]
                var first: Double?
                var last = 0.0
                while need > 0, w < timed.count {
                    let size = timed[w].text.filter { !$0.isWhitespace }.count
                    if first == nil { first = timed[w].start - base }
                    last = timed[w].end - base
                    let take = min(size - used, need)
                    need -= take
                    used += take
                    if used >= size { w += 1; used = 0 }
                }
                let s = first ?? start
                out.append(VideoWord(text: token, start: s, end: max(last, s + 0.05)))
            }
            return out
        }
        // No word timings: the line's time spread over its words by length, sung in 85 % of it.
        let total = max(letters.reduce(0) { $0 + $1 + 1 }, 1)
        let sung = min(max((end - start) * 0.85, 0.4), 6)
        var acc = 0
        return tokens.enumerated().map { k, token in
            let a = start + sung * Double(acc) / Double(total)
            acc += letters[k] + 1
            return VideoWord(text: token, start: a, end: start + sung * Double(acc) / Double(total))
        }
    }
}

/// Everything one lyric video shows. Times are on the video's clock: 0 is the first frame,
/// `seconds` the last.
final class LyricVideoData {
    let videoId: String
    let title: String
    let artist: String
    let cover: UIImage
    /// The cover blurred and darkened to fill the frame, made once and shared.
    let backdrop: UIImage
    /// Taken from the cover.
    let color: UIColor
    let lines: [VideoLine]
    let seconds: Double
    /// Where the clip starts and ends in the song, for the player-style bar.
    let songStart: Double
    let songEnd: Double
    let songDuration: Double
    let logo: UIImage
    let logoWhite: UIImage
    /// Which lyric each line is, for fixing its words.
    let entryIndex: [Int]
    /// The cover filling a tall frame, for Photos before any photo is added.
    let coverFill: UIImage

    init(videoId: String, title: String, artist: String, cover: UIImage, backdrop: UIImage,
         color: UIColor, lines: [VideoLine], seconds: Double, songStart: Double,
         songEnd: Double, songDuration: Double, logo: UIImage, logoWhite: UIImage, entryIndex: [Int] = []) {
        self.videoId = videoId
        self.title = title
        self.artist = artist
        self.cover = cover
        self.backdrop = backdrop
        self.color = color
        self.lines = lines
        self.seconds = seconds
        self.songStart = songStart
        self.songEnd = songEnd
        self.songDuration = songDuration
        self.logo = logo
        self.logoWhite = logoWhite
        self.entryIndex = entryIndex
        coverFill = LyricVideoMaker.crop(cover, width: 540, height: 960)
    }

    /// A moment partway through the first line, where every look has something to show.
    /// Partway through the first line that stays a while, and never before it (and the song's
    /// name and the mark) have fully come in.
    var stillTime: Double {
        let j = lyricLeadLine(lines, seconds)
        guard j >= 0 else { return seconds / 2 }
        let first = lines[j]
        let t = max(first.start + (first.end - first.start) * 0.6, lyricInAt(lines, j) + 0.5)
        return min(max(t, 0), seconds)
    }
}

// MARK: - Motion

enum LV {
    static let W: CGFloat = 1080
    static let H: CGFloat = 1920
    static let fps = 30

    static func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }

    /// How far `t` is between `a` and `b`, 0…1.
    static func seg(_ t: Double, _ a: Double, _ b: Double) -> Double {
        b <= a ? (t >= b ? 1 : 0) : clamp01((t - a) / (b - a))
    }

    /// A motion of `dur` seconds starting at `start`, eased.
    static func an(_ t: Double, _ start: Double, _ dur: Double,
                   _ ease: (Double) -> Double = Ease.decel) -> Double {
        ease(clamp01((t - start) / max(dur, 0.0001)))
    }

    static func lerp(_ a: Double, _ b: Double, _ f: Double) -> Double { a + (b - a) * f }

    enum Ease {
        static func decel(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) }
        static func accel(_ x: Double) -> Double { x * x }
        static func expo(_ x: Double) -> Double { x >= 1 ? 1 : 1 - pow(2, -10 * x) }
    }

    static func time(_ seconds: Double) -> String {
        let s = max(Int(seconds), 0)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func mix(_ a: UIColor, _ b: UIColor, _ f: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * f, green: g1 + (g2 - g1) * f,
                       blue: b1 + (b2 - b1) * f, alpha: a1 + (a2 - a1) * f)
    }

    static func rounded(_ image: UIImage, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { _ in
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerRadius: r).addClip()
            image.draw(in: aspectFill(image.size, in: CGRect(x: 0, y: 0, width: w, height: h)))
        }
    }

    static func aspectFill(_ size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let k = max(rect.width / size.width, rect.height / size.height)
        let w = size.width * k, h = size.height * k
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    static func fill(_ c: CGContext, _ rect: CGRect, _ color: UIColor) {
        c.setFillColor(color.cgColor)
        c.fill(rect)
    }
}

/// Fonts the looks use. System faces only, so every script falls back cleanly.
enum VideoFonts {
    static func sans(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        UIFont.systemFont(ofSize: size, weight: weight)
    }

    static func condensed(_ size: CGFloat) -> UIFont {
        UIFont.systemFont(ofSize: size, weight: .black, width: .compressed)
    }

    static func serif(_ size: CGFloat, italic: Bool = false) -> UIFont {
        var d = UIFont.systemFont(ofSize: size, weight: .regular).fontDescriptor
        d = d.withDesign(.serif) ?? d
        if italic, let i = d.withSymbolicTraits(.traitItalic) { d = i }
        return UIFont(descriptor: d, size: size)
    }

    static func mono(_ size: CGFloat) -> UIFont {
        UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

// MARK: - Text

/// A paragraph laid out word by word, so every word knows its own box. Each word draws
/// its own letters, shaped as one piece, so a lit word never catches marks of its
/// neighbours.
final class TextBox {
    struct Piece {
        let text: String
        let rect: CGRect
        /// Which word of the line this piece belongs to.
        let word: Int
    }

    let font: UIFont
    let pieces: [Piece]
    let height: CGFloat
    let width: CGFloat
    let lineHeight: CGFloat

    init(_ words: [String], font: UIFont, width: CGFloat, align: NSTextAlignment = .left,
         spacing: CGFloat = 1.1, maxLines: Int = 4) {
        self.font = font
        self.width = width
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let space = (" " as NSString).size(withAttributes: attrs).width
        let lh = ceil(font.lineHeight * spacing)
        lineHeight = lh

        // A word wider than the line (or a line with no spaces) is broken by character.
        var chunks: [(String, CGFloat, Int)] = []
        for (k, word) in words.enumerated() {
            let w = (word as NSString).size(withAttributes: attrs).width
            if w <= width {
                chunks.append((word, w, k))
                continue
            }
            var part = ""
            for ch in word {
                let next = part + String(ch)
                if (next as NSString).size(withAttributes: attrs).width > width, !part.isEmpty {
                    chunks.append((part, (part as NSString).size(withAttributes: attrs).width, k))
                    part = String(ch)
                } else {
                    part = next
                }
            }
            if !part.isEmpty {
                chunks.append((part, (part as NSString).size(withAttributes: attrs).width, k))
            }
        }

        var rows: [[(String, CGFloat, Int)]] = [[]]
        var rowWidth: CGFloat = 0
        for chunk in chunks {
            let add = rows[rows.count - 1].isEmpty ? chunk.1 : space + chunk.1
            if rowWidth + add > width, !rows[rows.count - 1].isEmpty {
                if rows.count == maxLines { break }
                rows.append([chunk])
                rowWidth = chunk.1
            } else {
                rows[rows.count - 1].append(chunk)
                rowWidth += add
            }
        }

        var out: [Piece] = []
        for (r, row) in rows.enumerated() {
            let total = row.reduce(0) { $0 + $1.1 } + space * CGFloat(max(row.count - 1, 0))
            var x: CGFloat
            switch align {
            case .center: x = (width - total) / 2
            case .right: x = width - total
            default: x = 0
            }
            for chunk in row {
                out.append(Piece(text: chunk.0,
                                 rect: CGRect(x: x, y: CGFloat(r) * lh, width: chunk.1, height: lh),
                                 word: chunk.2))
                x += chunk.1 + space
            }
        }
        pieces = out
        height = CGFloat(rows.count) * lh
    }

    convenience init(text: String, font: UIFont, width: CGFloat, align: NSTextAlignment = .left,
                     spacing: CGFloat = 1.1, maxLines: Int = 4) {
        self.init(text.split(whereSeparator: { $0.isWhitespace }).map(String.init),
                  font: font, width: width, align: align, spacing: spacing, maxLines: maxLines)
    }

    /// Draws every piece, or only those `only` lets through, at `origin`. A stroke, when
    /// given, goes round each piece first (its colour, and its width as a share of the size).
    func draw(at origin: CGPoint, color: UIColor, alpha: CGFloat,
              shadow: NSShadow? = nil, stroke: (UIColor, CGFloat)? = nil,
              only: ((Piece) -> CGFloat?)? = nil) {
        guard alpha > 0.004 else { return }
        let pad = (lineHeight - font.lineHeight) / 2
        for p in pieces {
            var a = alpha
            if let only {
                guard let f = only(p), f > 0.004 else { continue }
                a *= f
            }
            let at = CGPoint(x: origin.x + p.rect.minX, y: origin.y + p.rect.minY + pad)
            if let stroke {
                (p.text as NSString).draw(at: at, withAttributes: [
                    .font: font, .strokeColor: stroke.0.withAlphaComponent(stroke.0.cgColor.alpha * a),
                    .strokeWidth: stroke.1 * 100,
                ])
            }
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: color.withAlphaComponent(color.cgColor.alpha * a),
            ]
            if let shadow { attrs[.shadow] = shadow }
            (p.text as NSString).draw(at: at, withAttributes: attrs)
        }
    }

    /// Each row's left, right, top and bottom, for boxes behind the words.
    var rows: [CGRect] {
        var out: [CGFloat: CGRect] = [:]
        for p in pieces { out[p.rect.minY] = out[p.rect.minY].map { $0.union(p.rect) } ?? p.rect }
        return out.values.sorted { $0.minY < $1.minY }
    }
}

/// A sung line: the words dim until they are heard, then lit; or, for the paper look, a
/// marker stroke growing under each word as it is sung.
final class LyricBlock {
    enum Mode { case fade, marker }

    let line: VideoLine
    let box: TextBox

    init(_ line: VideoLine, font: UIFont, width: CGFloat, align: NSTextAlignment = .left,
         spacing: CGFloat = 1.1) {
        self.line = line
        box = TextBox(line.words.isEmpty ? [line.text] : line.words.map(\.text),
                      font: font, width: width, align: align, spacing: spacing, maxLines: 3)
    }

    var height: CGFloat { box.height }

    func draw(_ c: CGContext, x: CGFloat, y: CGFloat, t: Double, alpha: CGFloat,
              mode: Mode, color: UIColor = .white, marker: UIColor = .clear) {
        guard alpha > 0.004 else { return }
        let origin = CGPoint(x: x, y: y)
        let words = line.words
        func sung(_ p: TextBox.Piece) -> Double {
            guard words.indices.contains(p.word) else { return t >= line.start ? 1 : 0 }
            return LV.seg(t, words[p.word].start, words[p.word].end)
        }
        if mode == .marker {
            for p in box.pieces {
                let f = sung(p)
                guard f > 0 else { continue }
                let h = p.rect.height
                c.setFillColor(marker.withAlphaComponent(marker.cgColor.alpha * alpha).cgColor)
                c.fill(CGRect(x: x + p.rect.minX, y: y + p.rect.minY + h * 0.52,
                              width: (p.rect.width + 6) * f, height: h * 0.42))
            }
            box.draw(at: origin, color: color, alpha: alpha)
            return
        }
        box.draw(at: origin, color: color, alpha: alpha) { p in 0.35 + 0.65 * sung(p) }
    }
}

// MARK: - Scenes

/// One look: draws the frame at `t` seconds into a context whose origin is the top left
/// of the 1080 × 1920 canvas, with UIKit's drawing context already pushed.
protocol LyricScene: AnyObject {
    func draw(_ c: CGContext, _ t: Double)
    /// The frame's height on the 1080-wide drawing.
    var frameH: CGFloat { get }
}

extension LyricScene {
    var frameH: CGFloat { LV.H }
}

enum LyricScenes {
    static func make(_ spec: LyricSpec, _ d: LyricVideoData, beats: [LyricBeat] = []) -> LyricScene {
        switch spec.look {
        case .cover: return CoverLyricScene(d)
        case .poster: return PosterLyricScene(d)
        case .paper: return PaperLyricScene(d)
        case .custom: return StyleLyricScene(d, photos: spec.photos.images, look: spec.text, beats: beats)
        case .photos:
            let pictures = spec.photos.images.isEmpty ? [d.coverFill] : spec.photos.images
            return StyleLyricScene(d, photos: pictures, look: spec.text, beats: beats, bare: true, even: true)
        }
    }

    /// A still of the scene at `t`, `height` pixels tall for a tall frame (others keep the width).
    static func still(_ scene: LyricScene, _ t: Double, height: CGFloat) -> UIImage {
        let k = height / LV.H
        let h = scene.frameH * k
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: LV.W * k, height: h), format: format)
            .image { ctx in
                // Wiped first: a fade between photos draws see-through.
                ctx.cgContext.setFillColor(UIColor.black.cgColor)
                ctx.cgContext.fill(CGRect(x: 0, y: 0, width: LV.W * k, height: h))
                ctx.cgContext.scaleBy(x: k, y: k)
                scene.draw(ctx.cgContext, t)
            }
    }
}

/// When line `j` comes in and goes out. A line leaves before the next one comes in, so
/// two lines never sit half-faded on top of each other.
func lyricInAt(_ lines: [VideoLine], _ j: Int) -> Double {
    max(j == 0 ? 0.15 : 0, lines[j].start - 0.12)
}

func lyricOutAt(_ lines: [VideoLine], _ j: Int, _ seconds: Double) -> Double {
    j < lines.count - 1 ? lines[j + 1].start - 0.12 - lyricOutS : seconds - 0.3
}

let lyricOutS = 0.2

/// The line stills and the live preview are taken from: the first one that stays on screen a
/// while, or -1 when there are none. A part chosen on the song can begin with a line already
/// being sung; that line started before the video (its start is below 0) and is gone in a
/// moment, and a still taken from it fell on the first frame, before the words, the song's name
/// and Blazify's mark have come in.
func lyricLeadLine(_ lines: [VideoLine], _ seconds: Double) -> Int {
    guard !lines.isEmpty else { return -1 }
    func shown(_ j: Int) -> Double { lyricOutAt(lines, j, seconds) - lyricInAt(lines, j) }
    return lines.indices.first { shown($0) >= 0.8 } ?? lines.indices.max { shown($0) < shown($1) } ?? 0
}

/// The Blazify flame and name, small, in a corner the looks leave free.
final class LyricMark {
    private let logo: UIImage
    private let font = VideoFonts.sans(34, .bold)
    private let color: UIColor
    private let textWidth: CGFloat

    init(_ logo: UIImage, color: UIColor) {
        self.logo = logo
        self.color = color
        textWidth = ("Blazify" as NSString).size(withAttributes: [.font: font]).width
    }

    var width: CGFloat { 42 + 12 + textWidth }

    func draw(x: CGFloat, y: CGFloat, alpha: Double, centred: Bool = false) {
        let a = CGFloat(LV.clamp01(alpha))
        guard a > 0.004 else { return }
        let left = centred ? (LV.W - width) / 2 : x
        logo.draw(in: CGRect(x: left, y: y, width: 42, height: 42), blendMode: .normal, alpha: a)
        ("Blazify" as NSString).draw(at: CGPoint(x: left + 54, y: y + 21 - font.lineHeight / 2),
                                     withAttributes: [.font: font,
                                                      .foregroundColor: color.withAlphaComponent(color.cgColor.alpha * a)])
    }
}

/// Film grain: a tile of noise drawn faintly over the frame, moved every frame.
final class Grain {
    private static let tile: UIImage = {
        let size = 256
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        var seed: UInt32 = 0x9E3779B9
        for i in 0..<(size * size) {
            seed = seed &* 1664525 &+ 1013904223
            let v = UInt8(truncatingIfNeeded: seed >> 24)
            bytes[i * 4] = v
            bytes[i * 4 + 1] = v
            bytes[i * 4 + 2] = v
            bytes[i * 4 + 3] = 255
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: size * 4, space: space,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false,
                            intent: .defaultIntent)!
        return UIImage(cgImage: image)
    }()

    private let seed: Int

    init(_ seed: Int) { self.seed = seed }

    func draw(_ t: Double, _ alpha: CGFloat) {
        let frame = Int(t * Double(LV.fps)) &+ seed
        let ox = CGFloat((frame &* 73) % 256), oy = CGFloat((frame &* 151) % 256)
        var y = -oy
        while y < LV.H {
            var x = -ox
            while x < LV.W {
                Grain.tile.draw(in: CGRect(x: x, y: y, width: 512, height: 512),
                                blendMode: .overlay, alpha: alpha)
                x += 512
            }
            y += 512
        }
    }
}

/// Cover: the song's own art, blurred, fills the frame and slowly comes closer. The cover
/// and title sit at the top above a player's slim bar, and the lyrics scroll like the
/// player's own: the line being sung bright, its words lighting up as they are heard, the
/// others dim around it.
private final class CoverLyricScene: LyricScene {
    private let d: LyricVideoData
    private let art: UIImage
    private let title: TextBox
    private let artist: TextBox
    private let blocks: [LyricBlock]
    private let tops: [CGFloat]
    private let mark: LyricMark
    private let timeFont = VideoFonts.mono(26)

    init(_ d: LyricVideoData) {
        self.d = d
        art = LV.rounded(d.cover, 300, 300, 26)
        title = TextBox(text: d.title, font: VideoFonts.sans(54, .heavy), width: 600, maxLines: 2)
        artist = TextBox(text: d.artist, font: VideoFonts.sans(38, .medium), width: 600, maxLines: 1)
        blocks = d.lines.map { LyricBlock($0, font: VideoFonts.sans(82, .heavy), width: 900, spacing: 1.08) }
        var acc: CGFloat = 0
        var t: [CGFloat] = []
        for b in blocks { t.append(acc); acc += b.height + 56 }
        tops = t
        mark = LyricMark(d.logoWhite, color: UIColor(white: 1, alpha: 0.9))
    }

    func draw(_ c: CGContext, _ t: Double) {
        // Backdrop, 8 % closer by the end.
        let z = 1 + 0.08 * LV.seg(t, 0, d.seconds)
        let bw = LV.W * z, bh = LV.H * z
        d.backdrop.draw(in: CGRect(x: (LV.W - bw) / 2, y: (LV.H - bh) / 2, width: bw, height: bh))
        let shade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [UIColor(white: 0, alpha: 0.4).cgColor, UIColor(white: 0, alpha: 0.13).cgColor,
                                        UIColor(white: 0, alpha: 0.6).cgColor, UIColor(white: 0, alpha: 0.87).cgColor] as CFArray,
                               locations: [0, 0.3, 0.7, 1])!
        c.drawLinearGradient(shade, start: .zero, end: CGPoint(x: 0, y: LV.H), options: [])

        // Head: cover, title, artist, the bar.
        let hi = LV.an(t, 0, 0.6)
        let a = CGFloat(hi)
        let hy = 150 + (1 - a) * 30
        art.draw(in: CGRect(x: 90, y: hy, width: 300, height: 300), blendMode: .normal, alpha: a)
        let tx: CGFloat = 90 + 300 + 44
        let textTop = hy + (300 - title.height - 12 - artist.height) / 2
        title.draw(at: CGPoint(x: tx, y: textTop), color: .white, alpha: a)
        artist.draw(at: CGPoint(x: tx, y: textTop + title.height + 12),
                    color: UIColor(white: 1, alpha: 0.78), alpha: a * 0.9)
        let by = hy + 300 + 64
        c.setFillColor(UIColor(white: 1, alpha: 0.25 * a).cgColor)
        c.addPath(UIBezierPath(roundedRect: CGRect(x: 90, y: by, width: LV.W - 180, height: 8), cornerRadius: 4).cgPath)
        c.fillPath()
        let now = d.songStart + t
        let f = d.songDuration > 0 ? LV.clamp01(now / d.songDuration) : LV.seg(t, 0, d.seconds)
        c.setFillColor(LV.mix(d.color, .white, 0.35).withAlphaComponent(a).cgColor)
        c.addPath(UIBezierPath(roundedRect: CGRect(x: 90, y: by, width: (LV.W - 180) * f, height: 8), cornerRadius: 4).cgPath)
        c.fillPath()
        let timeAttrs: [NSAttributedString.Key: Any] = [.font: timeFont, .foregroundColor: UIColor(white: 1, alpha: 0.6 * a)]
        (LV.time(now) as NSString).draw(at: CGPoint(x: 90, y: by + 22), withAttributes: timeAttrs)
        if d.songDuration > 0 {
            let r = LV.time(d.songDuration) as NSString
            r.draw(at: CGPoint(x: LV.W - 90 - r.size(withAttributes: timeAttrs).width, y: by + 22),
                   withAttributes: timeAttrs)
        }

        // Lyrics: the sung line held at the anchor, the list sliding up to it line by line.
        if !blocks.isEmpty {
            var focus = tops[0]
            for j in blocks.indices.dropFirst() {
                focus += CGFloat(LV.an(t, d.lines[j].start - 0.3, 0.5, LV.Ease.expo)) * (tops[j] - tops[j - 1])
            }
            let current = blocks.indices.last { j in j == 0 || t >= d.lines[j].start - 0.05 } ?? 0
            let anchor: CGFloat = 1000
            let show = LV.an(t, lyricInAt(d.lines, 0), 0.5) * (1 - LV.an(t, d.seconds - 0.35, 0.3, LV.Ease.accel))
            c.saveGState()
            c.clip(to: CGRect(x: 0, y: by + 90, width: LV.W, height: LV.H - 150 - by - 90))
            for (j, b) in blocks.enumerated() {
                let y = anchor + tops[j] - focus
                if y > LV.H || y + b.height < by { continue }
                let near = 1 - LV.clamp01(Double(abs(y - anchor)) / 900)
                let alpha = (j == current ? 1 : 0.38 * near) * show
                b.draw(c, x: 90, y: y, t: j <= current ? t : -1, alpha: CGFloat(alpha), mode: .fade)
            }
            c.restoreGState()
        }
        mark.draw(x: 90, y: LV.H - 120, alpha: 0.9 * hi)
    }
}

/// Poster: one bold colour from the cover and huge condensed type. Each word punches in on
/// its beat, so the line builds as it is sung; then the whole line lifts away for the next.
private final class PosterLyricScene: LyricScene {
    private let d: LyricVideoData
    private let bg: UIColor
    private let ink = UIColor(red: 1, green: 0.97, blue: 0.91, alpha: 1)
    private let boxes: [TextBox]
    private let art: UIImage
    private let title: TextBox
    private let artist: TextBox
    private let mark: LyricMark
    private let grain = Grain(11)

    init(_ d: LyricVideoData) {
        self.d = d
        // The cover's colour made deep and rich, so the light type always reads on it.
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        d.color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        bg = UIColor(hue: h, saturation: max(s, 0.55), brightness: min(max(b, 0.30), 0.46), alpha: 1)
        let font = VideoFonts.condensed(150)
        boxes = d.lines.map { line in
            let upper = line.text.uppercased()
            let words = line.words.isEmpty ? [line.text] : line.words.map(\.text)
            let shown = upper.count == line.text.count ? words.map { $0.uppercased() } : words
            return TextBox(shown, font: font, width: 920, spacing: 0.92, maxLines: 5)
        }
        art = LV.rounded(d.cover, 150, 150, 16)
        title = TextBox(text: d.title, font: VideoFonts.sans(38, .heavy), width: 620, maxLines: 1)
        artist = TextBox(text: d.artist, font: VideoFonts.sans(32, .medium), width: 620, maxLines: 1)
        mark = LyricMark(d.logoWhite, color: ink.withAlphaComponent(0.9))
    }

    func draw(_ c: CGContext, _ t: Double) {
        LV.fill(c, CGRect(x: 0, y: 0, width: LV.W, height: LV.H), bg)
        // A darker band sweeps in behind the type once per line, a beat for the eye.
        for (j, box) in boxes.enumerated() {
            let tin = lyricInAt(d.lines, j)
            let tout = lyricOutAt(d.lines, j, d.seconds)
            if t < tin - 0.1 || t > tout + 0.4 { continue }
            let pin = LV.an(t, tin, 0.35, LV.Ease.expo)
            let pout = LV.an(t, tout, lyricOutS, LV.Ease.accel)
            let top = 640 - box.height / 2 + 260
            LV.fill(c, CGRect(x: 0, y: top - 60, width: LV.W * CGFloat(pin), height: box.height + 120),
                    UIColor(white: 0, alpha: 0.16 * pin * (1 - pout)))
            let words = d.lines[j].words
            let oy = top - CGFloat(pout) * 220
            let a = CGFloat(1 - pout)
            if words.isEmpty {
                box.draw(at: CGPoint(x: 80, y: oy + CGFloat(1 - pin) * 60), color: ink, alpha: a * CGFloat(pin))
                continue
            }
            // Each word: invisible until its beat, then in with a little overshoot.
            for p in box.pieces {
                guard words.indices.contains(p.word) else { continue }
                let w = words[p.word]
                let f = LV.an(t, w.start - 0.06, 0.22, LV.Ease.expo)
                if f <= 0 { continue }
                let s = CGFloat(LV.lerp(0.78, 1, f) + 0.06 * sin(f * .pi))
                let cx = 80 + p.rect.midX, cy = oy + p.rect.midY
                c.saveGState()
                c.translateBy(x: cx, y: cy)
                c.scaleBy(x: s, y: s)
                c.translateBy(x: -cx, y: -cy)
                let one = TextBox([p.text], font: box.font, width: 2000, spacing: 0.92, maxLines: 1)
                one.draw(at: CGPoint(x: 80 + p.rect.minX, y: oy + p.rect.minY), color: ink, alpha: a * CGFloat(f))
                c.restoreGState()
            }
        }
        // Foot: the cover and its name, and Blazify.
        let fi = LV.an(t, 0.1, 0.5)
        art.draw(in: CGRect(x: 80, y: LV.H - 330, width: 150, height: 150), blendMode: .normal, alpha: CGFloat(fi))
        title.draw(at: CGPoint(x: 80 + 150 + 32, y: LV.H - 330 + 30), color: ink, alpha: CGFloat(fi))
        artist.draw(at: CGPoint(x: 80 + 150 + 32, y: LV.H - 330 + 30 + title.height + 8),
                    color: ink.withAlphaComponent(0.75), alpha: CGFloat(fi))
        mark.draw(x: 80, y: 150, alpha: 0.9 * fi)
        grain.draw(t, 0.05)
    }
}

/// Paper: warm paper, the cover as a tilted photo print, and the lyric set in a serif, a
/// marker stroke growing under each word as it is sung, in the cover's colour.
private final class PaperLyricScene: LyricScene {
    private let d: LyricVideoData
    private let paper = UIColor(red: 0.957, green: 0.937, blue: 0.894, alpha: 1)
    private let ink = UIColor(red: 0.114, green: 0.102, blue: 0.086, alpha: 1)
    private let marker: UIColor
    private let print: UIImage
    private let title: TextBox
    private let artist: TextBox
    private let blocks: [LyricBlock]
    private let mark: LyricMark
    private let grain = Grain(5)

    init(_ d: LyricVideoData) {
        self.d = d
        marker = LV.mix(d.color, .white, 0.45).withAlphaComponent(0.85)
        print = LV.rounded(d.cover, 520, 520, 4)
        title = TextBox(text: d.title, font: VideoFonts.serif(64, italic: true), width: 900, align: .center, maxLines: 2)
        artist = TextBox(text: d.artist.uppercased(), font: VideoFonts.mono(26), width: 900, align: .center, maxLines: 1)
        blocks = d.lines.map { LyricBlock($0, font: VideoFonts.serif(96), width: 900, align: .center, spacing: 1.05) }
        mark = LyricMark(d.logo, color: ink.withAlphaComponent(0.85))
    }

    func draw(_ c: CGContext, _ t: Double) {
        LV.fill(c, CGRect(x: 0, y: 0, width: LV.W, height: LV.H), paper)
        let pi = LV.an(t, 0, 0.7)
        let a = CGFloat(pi)
        // The print drops onto the page, turned a little.
        let px = (LV.W - 560) / 2
        let py = 170 + (1 - a) * -40
        c.saveGState()
        c.translateBy(x: LV.W / 2, y: py + 300)
        c.rotate(by: (-4 + (1 - a) * -3) * .pi / 180)
        c.translateBy(x: -LV.W / 2, y: -(py + 300))
        LV.fill(c, CGRect(x: px + 10, y: py + 14, width: 560, height: 640), UIColor(white: 0, alpha: 0.13 * a))
        LV.fill(c, CGRect(x: px, y: py, width: 560, height: 640), UIColor(red: 1, green: 0.99, blue: 0.97, alpha: a))
        print.draw(in: CGRect(x: px + 20, y: py + 20, width: 520, height: 520), blendMode: .normal, alpha: a)
        c.restoreGState()
        title.draw(at: CGPoint(x: 90, y: 900), color: ink, alpha: a)
        artist.draw(at: CGPoint(x: 90, y: 900 + title.height + 18), color: ink.withAlphaComponent(0.7), alpha: a)
        // One line at a time, in from below, out above.
        let base: CGFloat = 1280
        for (j, b) in blocks.enumerated() {
            let tin = lyricInAt(d.lines, j)
            let tout = lyricOutAt(d.lines, j, d.seconds)
            let alpha = LV.an(t, tin, 0.3) * (1 - LV.an(t, tout, lyricOutS, LV.Ease.accel))
            if alpha <= 0.004 { continue }
            let dy = CGFloat((1 - LV.an(t, tin, 0.3)) * 36 - LV.an(t, tout, lyricOutS, LV.Ease.accel) * 36)
            b.draw(c, x: 90, y: base - b.height / 2 + dy, t: t, alpha: CGFloat(alpha),
                   mode: .marker, color: ink, marker: marker)
        }
        mark.draw(x: 0, y: LV.H - 130, alpha: 0.85 * pi, centred: true)
        grain.draw(t, 0.04)
    }
}
