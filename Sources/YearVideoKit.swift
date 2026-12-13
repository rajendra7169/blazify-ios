import CoreText
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The Year in Music video's shared parts: its clock, its easings, the words and pictures it is
/// made of, and the few drawing tools all three looks use. The same clock, moves and numbers as
/// the Android app, so a video from an iPhone and one from an Android phone cut on the same beats.
///
/// Everything is drawn on a 1080×1920 canvas with the origin top left; the encoder scales that
/// to the size it writes. Colours are 0xAARRGGBB, as on Android, so the looks port number for
/// number.

// MARK: - Clock

/// 30 s at 30 frames. 0–2 s opening · 2–5 s minutes · then the top five from #5 to #1, each cut
/// landing on the first word of its chorus line · 26 s the five covers collect · 28.5 s the still
/// end card.
enum YVTimeline {
    static let fps = 30
    static let total: CGFloat = 30
    static let stats: CGFloat = 2
    static let song: [CGFloat] = [5, 9, 13, 17, 21]
    static let collect: CGFloat = 26
    static let end: CGFloat = 28.5
    static let w: CGFloat = 1080
    static let h: CGFloat = 1920

    /// The camera starts moving a little before the line, so the cut itself lands on the word.
    static func moveStart(_ k: Int) -> CGFloat { song[k] - (k == 4 ? 0.40 : 0.35) }

    static func moveDur(_ k: Int) -> CGFloat { k == 4 ? 0.75 : 0.65 }

    static func songEnd(_ k: Int) -> CGFloat { k < 4 ? moveStart(k + 1) : collect }

    /// When each song's chorus is heard: #5 from the very start, the rest from their cut.
    static func audioStart(_ k: Int) -> CGFloat { k == 0 ? 0 : moveStart(k) }

    static func audioEnd(_ k: Int) -> CGFloat { k < 4 ? moveStart(k + 1) : total }
}

/// A cubic-bezier easing, solved by bisection: plain, exact enough, and never unstable at the ends.
struct YVBezier {
    private let ax, bx, cx, ay, by, cy: CGFloat

    init(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
        let cx = 3 * x1
        let bx = 3 * (x2 - x1) - cx
        let cy = 3 * y1
        let by = 3 * (y2 - y1) - cy
        self.cx = cx
        self.bx = bx
        self.ax = 1 - cx - bx
        self.cy = cy
        self.by = by
        self.ay = 1 - cy - by
    }

    func callAsFunction(_ x: CGFloat) -> CGFloat {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        var lo: CGFloat = 0
        var hi: CGFloat = 1
        for _ in 0..<22 {
            let m = (lo + hi) / 2
            if ((ax * m + bx) * m + cx) * m < x { lo = m } else { hi = m }
        }
        let u = (lo + hi) / 2
        return ((ay * u + by) * u + cy) * u
    }
}

enum YVEase {
    /// Entrances, reveals, count-ups: lands fast, settles long.
    static let expo = YVBezier(0.16, 1, 0.3, 1)
    /// Text landing (emphasized decelerate).
    static let decel = YVBezier(0.05, 0.7, 0.1, 1)
    /// Quick exits (emphasized accelerate).
    static let accel = YVBezier(0.3, 0, 0.8, 0.15)
    /// Neon camera glides.
    static let quint = YVBezier(0.83, 0, 0.17, 1)
    /// Vinyl and Paper camera moves, slow drifts.
    static let sine = YVBezier(0.65, 0, 0.35, 1)
}

/// One step of a keyed value: from whatever it was, to `to`, starting at `start`.
struct YVMove {
    let start: CGFloat
    let to: CGFloat
    let dur: CGFloat
    let ease: YVBezier
}

/// Text that lands (rising `dy`) and leaves (up 32, fast).
struct YVLanding {
    var alpha: CGFloat = 0
    var dy: CGFloat = 0
}

/// The small sums every look shares.
enum YV {
    static func clamp01(_ x: CGFloat) -> CGFloat { min(max(x, 0), 1) }

    static func seg(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { clamp01((t - a) / (b - a)) }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ p: CGFloat) -> CGFloat { a + (b - a) * p }

    /// Eased progress of a `dur`-second move that starts at `start`.
    static func an(_ t: CGFloat, _ start: CGFloat, _ dur: CGFloat, _ e: YVBezier) -> CGFloat {
        e(seg(t, start, start + dur))
    }

    /// A value that moves through `moves` in order; a move only starts once the one before it is done.
    static func keyed(_ t: CGFloat, _ initial: CGFloat, _ moves: [YVMove]) -> CGFloat {
        var v = initial
        for m in moves {
            if t <= m.start { break }
            let p = m.ease(seg(t, m.start, m.start + m.dur))
            v = lerp(v, m.to, p)
            if p < 1 { break }
        }
        return v
    }

    /// The rank odometer: 0 before #5 lands, 1 for #5 … 5 for #1.
    static func rankIndex(_ t: CGFloat) -> CGFloat {
        keyed(t, 0, (0..<5).map { k in
            YVMove(start: YVTimeline.song[k] - 0.19, to: CGFloat(k + 1), dur: 0.38, ease: YVEase.expo)
        })
    }

    static func land(_ t: CGFloat, _ tin: CGFloat, _ tout: CGFloat?, dy: CGFloat = 40) -> YVLanding {
        let pi = an(t, tin, 0.45, YVEase.decel)
        let po: CGFloat = tout.map { an(t, $0, 0.18, YVEase.accel) } ?? 0
        return YVLanding(alpha: pi * (1 - po), dy: (1 - pi) * dy - po * 32)
    }

    static func mix(_ a: UInt32, _ b: UInt32, _ p: CGFloat) -> UInt32 {
        let q = clamp01(p)
        func ch(_ s: UInt32) -> UInt32 {
            let x = CGFloat((a >> s) & 0xff)
            let y = CGFloat((b >> s) & 0xff)
            return UInt32(max(0, min(255, Int(x + (y - x) * q)))) & 0xff
        }
        return 0xff00_0000 | (ch(16) << 16) | (ch(8) << 8) | ch(0)
    }

    static func alpha(_ c: UInt32, _ a: CGFloat) -> UInt32 {
        (UInt32(clamp01(a) * 255) << 24) | (c & 0x00ff_ffff)
    }

    static func ui(_ c: UInt32) -> UIColor {
        UIColor(red: CGFloat((c >> 16) & 0xff) / 255, green: CGFloat((c >> 8) & 0xff) / 255,
                blue: CGFloat(c & 0xff) / 255, alpha: CGFloat((c >> 24) & 0xff) / 255)
    }

    static func cg(_ c: UInt32) -> CGColor { ui(c).cgColor }

    /// 12,345 — grouped the same way in every language, as the Android video does.
    static func fmt(_ n: Int) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func gradient(_ colors: [UInt32], _ stops: [CGFloat]) -> CGGradient? {
        CGGradient(colorsSpace: sRGB, colors: colors.map { cg($0) } as CFArray, locations: stops)
    }

    /// Draws a picture made at scale 1, sized in canvas units. A plain renderer, no screen scale.
    static func bake(_ w: CGFloat, _ h: CGFloat, opaque: Bool = false,
                     _ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: CGSize(width: max(w, 1), height: max(h, 1)), format: format)
            .image { draw($0.cgContext) }
    }
}

// MARK: - What the video shows

enum YearVideoTheme: String, CaseIterable, Identifiable {
    case vinyl, neon, paper
    var id: String { rawValue }
}

/// One word of a lyric line: its characters (UTF-16 offsets) and when it is sung, on the video's clock.
struct YVWord {
    let from: Int
    let to: Int
    let start: CGFloat
    let end: CGFloat
}

struct YVLine {
    let text: String
    let start: CGFloat
    let end: CGFloat
    let words: [YVWord]
}

final class YVSong {
    let id: String
    /// "05" … "01".
    let rank: String
    let title: String
    let artist: String
    let cover: UIImage
    let photo: UIImage?
    /// Taken from the cover; each look mixes it into its own colours.
    let color: UInt32
    let plays: Int
    /// The chorus lines shown in this song's scene; empty when the song has no synced lyrics.
    let lines: [YVLine]
    /// Where in the song the video is at the moment its scene starts (the chorus line), in ms.
    let chorusMs: Int
    let durationMs: Int

    init(id: String, rank: String, title: String, artist: String, cover: UIImage, photo: UIImage?,
         color: UInt32, plays: Int, lines: [YVLine], chorusMs: Int, durationMs: Int) {
        self.id = id
        self.rank = rank
        self.title = title
        self.artist = artist
        self.cover = cover
        self.photo = photo
        self.color = color
        self.plays = plays
        self.lines = lines
        self.chorusMs = chorusMs
        self.durationMs = durationMs
    }
}

/// Every word the video shows, read in the app's language.
struct YVStrings {
    let introYour: String
    let introInMusic: String
    let minutesLabel: String
    let days: String
    let songsPlayed: String
    let artists: String
    let topSong: String
    let plays: (Int) -> String
    let playsShort: (Int) -> String
    let artistOfYear: String
    let artistOfYearLine: (String) -> String
    let title: String
    let folio: String
    let numbers: String
    let contents: String
    let number: (String) -> String
    let inThisIssue: String
    let issueFor: String
    let noLyrics: (Int) -> String
    let recap: String
}

final class YearVideoData {
    let year: Int
    let minutes: Int
    let songsPlayed: Int
    let artistCount: Int
    let topArtist: String?
    /// Index 0 is #5, index 4 is #1: the order the video plays them.
    let songs: [YVSong]
    let strings: YVStrings
    let logo: UIImage
    let logoWhite: UIImage

    init(year: Int, minutes: Int, songsPlayed: Int, artistCount: Int, topArtist: String?,
         songs: [YVSong], strings: YVStrings, logo: UIImage, logoWhite: UIImage) {
        self.year = year
        self.minutes = minutes
        self.songsPlayed = songsPlayed
        self.artistCount = artistCount
        self.topArtist = topArtist
        self.songs = songs
        self.strings = strings
        self.logo = logo
        self.logoWhite = logoWhite
    }
}

// MARK: - Fonts

/// The bundled fonts (SIL OFL, Latin subsets in Resources/YearVideoFonts). Other scripts fall
/// back to the system's, the way text always does on iOS.
final class YVFonts {
    static let shared = YVFonts()

    let fraunces: CTFontDescriptor?
    let frauncesItalic: CTFontDescriptor?
    let dmSans: CTFontDescriptor?
    let bigShoulders: CTFontDescriptor?
    let mono: CTFontDescriptor?
    let serif: CTFontDescriptor?
    let serifItalic: CTFontDescriptor?

    private init() {
        fraunces = YVFonts.load("fraunces")
        frauncesItalic = YVFonts.load("fraunces_italic")
        dmSans = YVFonts.load("dm_sans")
        bigShoulders = YVFonts.load("big_shoulders")
        mono = YVFonts.load("jetbrains_mono")
        serif = YVFonts.load("instrument_serif")
        serifItalic = YVFonts.load("instrument_serif_italic")
    }

    /// Read straight from the file, so nothing is registered with the system.
    private static func load(_ name: String) -> CTFontDescriptor? {
        let url = Bundle.main.url(forResource: name, withExtension: "ttf")
            ?? Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "YearVideoFonts")
        guard let url,
              let list = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        else { return nil }
        return list.first
    }

    /// `weight` sets the variable fonts' wght axis (400 regular … 900 black).
    func font(_ d: CTFontDescriptor?, _ size: CGFloat, weight: CGFloat? = nil, tnum: Bool = false) -> UIFont {
        guard var desc = d else {
            let w: UIFont.Weight = (weight ?? 400) >= 650 ? .bold : (weight ?? 400) >= 500 ? .medium : .regular
            return tnum ? UIFont.monospacedDigitSystemFont(ofSize: size, weight: w)
                : UIFont.systemFont(ofSize: size, weight: w)
        }
        if let weight {
            // 'wght'
            desc = CTFontDescriptorCreateCopyWithVariation(desc, NSNumber(value: 0x7767_6874) as CFNumber, weight)
        }
        if tnum {
            let feature: [String: Any] = [kCTFontOpenTypeFeatureTag as String: "tnum",
                                          kCTFontOpenTypeFeatureValue as String: 1]
            let attrs = [kCTFontFeatureSettingsAttribute as String: [feature]] as CFDictionary
            desc = CTFontDescriptorCreateCopyWithAttributes(desc, attrs)
        }
        let ct = CTFontCreateWithFontDescriptor(desc, size, nil)
        // CTFont and UIFont are the same object (toll-free bridged).
        return unsafeBitCast(ct, to: UIFont.self)
    }
}

/// A font, a colour and letter spacing: what Android calls a paint.
struct YVPaint {
    var font: UIFont
    var color: UInt32
    /// Letter spacing in points (Android gives it in ems).
    var kern: CGFloat = 0

    func attrs(alpha: CGFloat = 1, align: NSTextAlignment? = nil, spacing: CGFloat? = nil,
               truncate: Bool = false) -> [NSAttributedString.Key: Any] {
        var out: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: YV.ui(YV.alpha(color, CGFloat((color >> 24) & 0xff) / 255 * YV.clamp01(alpha))),
        ]
        if kern != 0 { out[.kern] = kern }
        if align != nil || spacing != nil || truncate {
            let p = NSMutableParagraphStyle()
            p.alignment = align ?? .left
            if let spacing { p.lineHeightMultiple = spacing }
            p.lineBreakMode = truncate ? .byTruncatingTail : .byWordWrapping
            out[.paragraphStyle] = p
        }
        return out
    }

    func width(_ s: String) -> CGFloat {
        NSAttributedString(string: s, attributes: attrs()).size().width
    }

    func sized(_ size: CGFloat) -> YVPaint {
        var p = self
        p.font = font.withSize(size)
        if kern != 0 { p.kern = kern / font.pointSize * size }
        return p
    }
}

func yvPaint(_ d: CTFontDescriptor?, _ size: CGFloat, _ color: UInt32, _ weight: CGFloat? = nil,
             tracking: CGFloat = 0, tnum: Bool = false) -> YVPaint {
    YVPaint(font: YVFonts.shared.font(d, size, weight: weight, tnum: tnum), color: color, kern: tracking * size)
}

// MARK: - Text

/// Text laid out once at a width (TextKit), drawn top-left at a point, with each character's
/// place known so sung words can be lit one by one. Kept to the thread that made it.
final class YVText {
    let text: String
    private let storage: NSTextStorage
    private let manager: NSLayoutManager
    private let container: NSTextContainer
    private let glyphs: NSRange
    let height: CGFloat

    init(_ text: String, _ p: YVPaint, width: CGFloat, align: NSTextAlignment = .left,
         spacing: CGFloat = 1, maxLines: Int = 0) {
        let store = NSTextStorage(string: text, attributes: p.attrs(align: align, spacing: spacing,
                                                                     truncate: maxLines > 0))
        let box = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        box.lineFragmentPadding = 0
        box.maximumNumberOfLines = maxLines
        box.lineBreakMode = maxLines > 0 ? .byTruncatingTail : .byWordWrapping
        let layout = NSLayoutManager()
        layout.addTextContainer(box)
        store.addLayoutManager(layout)
        self.text = text
        storage = store
        container = box
        manager = layout
        glyphs = layout.glyphRange(for: box)
        height = layout.usedRect(for: box).height
    }

    var isEmpty: Bool { text.isEmpty }

    func draw(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, alpha: CGFloat = 1) {
        if alpha <= 0.004 || text.isEmpty { return }
        c.saveGState()
        c.setAlpha(YV.clamp01(alpha))
        manager.drawGlyphs(forGlyphRange: glyphs, at: CGPoint(x: x, y: y))
        c.restoreGState()
    }

    /// Where characters `from..<to` sit, one rectangle per line they cover.
    func rects(_ from: Int, _ to: Int) -> [CGRect] {
        let length = (text as NSString).length
        let a = max(0, min(from, length))
        let b = max(a, min(to, length))
        guard b > a else { return [] }
        let range = manager.glyphRange(forCharacterRange: NSRange(location: a, length: b - a),
                                       actualCharacterRange: nil)
        var out: [CGRect] = []
        manager.enumerateEnclosingRects(forGlyphRange: range,
                                        withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                        in: container) { rect, _ in out.append(rect) }
        return out
    }
}

extension CGContext {
    /// One line of text with its baseline at `baseline`, as Android's drawText.
    func yvText(_ s: String, _ x: CGFloat, _ baseline: CGFloat, _ p: YVPaint, alpha: CGFloat = 1) {
        if alpha <= 0.004 || s.isEmpty { return }
        NSAttributedString(string: s, attributes: p.attrs(alpha: alpha))
            .draw(at: CGPoint(x: x, y: baseline - p.font.ascender))
    }

    func yvImage(_ img: UIImage, _ x: CGFloat, _ y: CGFloat, alpha: CGFloat = 1,
                 w: CGFloat? = nil, h: CGFloat? = nil) {
        if alpha <= 0.004 { return }
        img.draw(in: CGRect(x: x, y: y, width: w ?? img.size.width, height: h ?? img.size.height),
                 blendMode: .normal, alpha: YV.clamp01(alpha))
    }

    func yvFill(_ r: CGRect, _ color: UInt32) {
        setFillColor(YV.cg(color))
        fill(r)
    }

    /// A soft shadow under what is drawn next. Blur is in canvas units; CoreGraphics takes it
    /// in device pixels, so it is scaled by the current zoom.
    func yvShadow(_ blur: CGFloat, _ color: UInt32, dx: CGFloat = 0, dy: CGFloat = 0) {
        let s = max(abs(ctm.a), abs(ctm.b), 0.0001)
        setShadow(offset: CGSize(width: dx * s, height: dy * s), blur: blur * s, color: YV.cg(color))
    }

    func yvRadial(_ g: CGGradient?, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
        guard let g else { return }
        drawRadialGradient(g, startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                           endCenter: CGPoint(x: cx, y: cy), endRadius: r,
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func yvLinear(_ g: CGGradient?, _ y0: CGFloat, _ y1: CGFloat) {
        guard let g else { return }
        drawLinearGradient(g, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Rank numbers rolling like an odometer inside a window `cellH` tall.
    func yvOdometer(_ cells: [String], _ index: CGFloat, _ x: CGFloat, _ y: CGFloat, _ cellH: CGFloat,
                    _ p: YVPaint, _ width: CGFloat, rightAlign: Bool = false,
                    colorOf: ((Int) -> UInt32)? = nil, baseline: CGFloat? = nil, alpha: CGFloat = 1) {
        saveGState()
        clip(to: CGRect(x: x, y: y, width: width, height: cellH))
        let first = max(0, min(Int(index), cells.count - 1))
        for i in first...min(first + 1, cells.count - 1) {
            let s = cells[i]
            if s.isEmpty { continue }
            var q = p
            q.color = colorOf?(i) ?? p.color
            let tx = rightAlign ? x + width - q.width(s) : x
            yvText(s, tx, y + (CGFloat(i) - index) * cellH + (baseline ?? cellH * 0.8), q, alpha: alpha)
        }
        restoreGState()
    }
}

/// A chorus line, laid out once. Sung words go to full strength word by word (`fade`), or get a
/// marker stroke growing under them (`marker`, the Paper look).
final class YVLyricBlock {
    enum Mode { case fade, marker }

    let line: YVLine
    let layout: YVText
    private let bounds: [[CGRect]]

    init(_ line: YVLine, _ p: YVPaint, width: CGFloat, align: NSTextAlignment = .left, spacing: CGFloat = 1.1) {
        let l = YVText(line.text, p, width: width, align: align, spacing: spacing, maxLines: 3)
        self.line = line
        layout = l
        bounds = line.words.map { l.rects($0.from, $0.to) }
    }

    func draw(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ t: CGFloat, alpha: CGFloat, mode: Mode,
              marker: UInt32 = 0) {
        if alpha <= 0.004 { return }
        c.saveGState()
        c.translateBy(x: x, y: y)
        if mode == .marker {
            for (i, w) in line.words.enumerated() {
                let f = YV.seg(t, w.start, w.end)
                if f <= 0 { continue }
                for r in bounds[i] {
                    let h = r.height
                    let a = CGFloat((marker >> 24) & 0xff) / 255 * alpha
                    c.yvFill(CGRect(x: r.minX, y: r.minY + h * 0.52, width: (r.width + 6) * f,
                                    height: h * 0.42), YV.alpha(marker, a))
                }
            }
            layout.draw(c, 0, 0, alpha: alpha)
            c.restoreGState()
            return
        }
        layout.draw(c, 0, 0, alpha: alpha * 0.35)
        for (i, w) in line.words.enumerated() {
            let f = YV.seg(t, w.start, w.end)
            if f <= 0 { continue }
            for r in bounds[i] {
                c.saveGState()
                c.clip(to: CGRect(x: r.minX - 2, y: r.minY, width: r.width + 6, height: r.height))
                layout.draw(c, 0, 0, alpha: alpha * f)
                c.restoreGState()
            }
        }
        c.restoreGState()
    }
}

/// The lines of one song's chorus: one on screen at a time, the next pushing the last up and out
/// in 220 ms. The first lands with the song's title, 0.3 s after the cut.
final class YVLyricStack {
    let blocks: [YVLyricBlock]
    private let k: Int

    init(_ lines: [YVLine], _ p: YVPaint, width: CGFloat, k: Int, align: NSTextAlignment = .left,
         spacing: CGFloat = 1.1) {
        blocks = lines.map { YVLyricBlock($0, p, width: width, align: align, spacing: spacing) }
        self.k = k
    }

    var isEmpty: Bool { blocks.isEmpty }

    /// The strongest line's alpha, for things that should follow the lyric (Paper's quote mark).
    func visibility(_ t: CGFloat) -> CGFloat {
        blocks.indices.map { alphaOf($0, t).0 }.max() ?? 0
    }

    private func alphaOf(_ j: Int, _ t: CGFloat) -> (CGFloat, CGFloat) {
        let b = blocks[j]
        let tin = j == 0 ? YVTimeline.song[k] + 0.3 : b.line.start - 0.15
        let last = j == blocks.count - 1
        let tout = !last ? blocks[j + 1].line.start - 0.15 : YVTimeline.songEnd(k)
        let pi = j == 0 ? YV.an(t, tin, 0.45, YVEase.decel) : YV.an(t, tin, 0.22, YVEase.decel)
        let po = !last ? YV.an(t, tout, 0.22, YVEase.accel) : YV.an(t, tout, 0.18, YVEase.accel)
        return (pi * (1 - po), (1 - pi) * 32 - po * 32)
    }

    func draw(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ t: CGFloat, mode: YVLyricBlock.Mode,
              marker: UInt32 = 0) {
        for (j, b) in blocks.enumerated() {
            let (a, dy) = alphaOf(j, t)
            if a > 0.004 { b.draw(c, x, y + dy, t, alpha: a, mode: mode, marker: marker) }
        }
    }
}

/// Still print/film grain: one tile, its offset changing every other frame (a 15 fps "boil").
final class YVGrain {
    private let tile: CGImage?

    init(seed: UInt64 = 7) {
        var state = seed &* 6_364_136_223_846_793_005 &+ 1
        func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state >> 33
        }
        var px = [UInt8](repeating: 0, count: 256 * 256 * 4)
        for i in 0..<(256 * 256) {
            let a = 60 + Int(next() % 80)
            let v = Int(next() % 256)
            // Premultiplied RGBA.
            let pv = UInt8(v * a / 255)
            px[i * 4] = pv
            px[i * 4 + 1] = pv
            px[i * 4 + 2] = pv
            px[i * 4 + 3] = UInt8(a)
        }
        let provider = CGDataProvider(data: Data(px) as CFData)
        tile = provider.flatMap {
            CGImage(width: 256, height: 256, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 256 * 4,
                    space: YV.sRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }

    func draw(_ c: CGContext, _ t: CGFloat, alpha: CGFloat, multiply: Bool = false) {
        guard let tile else { return }
        let f = Int(t * 15)
        c.saveGState()
        c.setAlpha(alpha)
        if multiply { c.setBlendMode(.multiply) }
        c.clip(to: CGRect(x: 0, y: 0, width: YVTimeline.w, height: YVTimeline.h))
        c.draw(tile, in: CGRect(x: CGFloat((f * 37) % 64) - 64, y: CGFloat((f * 53) % 64) - 64,
                                width: 256, height: 256), byTiling: true)
        c.restoreGState()
    }
}

/// The small Blazify flame and name at the bottom: the one fade in the whole video, at the end.
final class YVWordmark {
    private let logo: UIImage
    private let text: YVPaint
    private let w: CGFloat

    init(_ logo: UIImage, color: UInt32) {
        let p = yvPaint(YVFonts.shared.dmSans, 36, color, 700)
        self.logo = logo
        text = p
        w = p.width("Blazify")
    }

    func draw(_ c: CGContext, _ t: CGFloat) {
        let p = YV.an(t, YVTimeline.end, 0.4, YVEase.decel)
        if p <= 0 { return }
        let total = 44 + 14 + w
        let x = (YVTimeline.w - total) / 2
        let y = 1548 + (1 - p) * 12
        c.yvImage(logo, x, y, alpha: p, w: 44, h: 44)
        c.yvText("Blazify", x + 58, y + 36, text, alpha: p)
    }
}

// MARK: - Pictures, made once before the first frame

/// Android's 4×5 colour matrix, rows R, G, B, A; offsets in 0…255.
struct YVColorMatrix {
    var m: [CGFloat]

    static let identity = YVColorMatrix(m: [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0])

    static func saturation(_ s: CGFloat) -> YVColorMatrix {
        let r: CGFloat = 0.213 * (1 - s)
        let g: CGFloat = 0.715 * (1 - s)
        let b: CGFloat = 0.072 * (1 - s)
        return YVColorMatrix(m: [r + s, g, b, 0, 0, r, g + s, b, 0, 0, r, g, b + s, 0, 0, 0, 0, 0, 1, 0])
    }

    static func scale(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> YVColorMatrix {
        YVColorMatrix(m: [r, 0, 0, 0, 0, 0, g, 0, 0, 0, 0, 0, b, 0, 0, 0, 0, 0, 1, 0])
    }

    /// This, then `next` (Android's postConcat).
    func then(_ next: YVColorMatrix) -> YVColorMatrix {
        var out = [CGFloat](repeating: 0, count: 20)
        let a = next.m
        let b = m
        for row in 0..<4 {
            for col in 0..<5 {
                var v: CGFloat = 0
                for k in 0..<4 { v += a[row * 5 + k] * b[k * 5 + col] }
                if col == 4 { v += a[row * 5 + 4] }
                out[row * 5 + col] = v
            }
        }
        return YVColorMatrix(m: out)
    }

    /// Grey, with contrast around the middle.
    static func grayscale(_ contrast: CGFloat = 1.15, brightness: CGFloat = 1) -> YVColorMatrix {
        let t = (-0.5 * contrast + 0.5) * 255
        let k = contrast * brightness
        return saturation(0).then(YVColorMatrix(m: [k, 0, 0, 0, t, 0, k, 0, 0, t, 0, 0, k, 0, t, 0, 0, 0, 1, 0]))
    }
}

extension UIImage {
    /// Fills `w`×`h`, cropping the middle.
    func yvScaledCrop(_ w: CGFloat, _ h: CGFloat) -> UIImage {
        let s = max(w / max(size.width, 1), h / max(size.height, 1))
        let dw = size.width * s
        let dh = size.height * s
        return YV.bake(w, h) { _ in
            self.draw(in: CGRect(x: (w - dw) / 2, y: (h - dh) / 2, width: dw, height: dh))
        }
    }

    /// Corners baked into the pixels, so frames never clip live.
    func yvRounded(_ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> UIImage {
        let src = yvScaledCrop(w, h)
        return YV.bake(w, h) { c in
            c.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h), cornerWidth: min(r, w / 2),
                             cornerHeight: min(r, h / 2), transform: nil))
            c.clip()
            src.draw(at: .zero)
        }
    }

    func yvCircle(_ size: CGFloat) -> UIImage { yvRounded(size, size, size / 2) }

    /// Each pixel through a colour matrix.
    func yvFiltered(_ cm: YVColorMatrix) -> UIImage {
        let w = Int(size.width)
        let h = Int(size.height)
        guard w > 0, h > 0, let src = cgImage ?? yvScaledCrop(size.width, size.height).cgImage,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: YV.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return self }
        ctx.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        let m = cm.m.map { Float($0) }
        for i in 0..<(w * h) {
            let o = i * 4
            let a = Float(p[o + 3])
            if a == 0 { continue }
            // Un-premultiply, apply, premultiply again.
            let r = Float(p[o]) * 255 / a
            let g = Float(p[o + 1]) * 255 / a
            let b = Float(p[o + 2]) * 255 / a
            func ch(_ row: Int) -> Float {
                let k: Int = row * 5
                let rg: Float = m[k] * r + m[k + 1] * g
                let ba: Float = m[k + 2] * b + m[k + 3] * a
                let sum: Float = rg + ba + m[k + 4]
                return min(255, max(0, sum))
            }
            let na = ch(3)
            p[o] = UInt8(ch(0) * na / 255)
            p[o + 1] = UInt8(ch(1) * na / 255)
            p[o + 2] = UInt8(ch(2) * na / 255)
            p[o + 3] = UInt8(na)
        }
        guard let out = ctx.makeImage() else { return self }
        return UIImage(cgImage: out)
    }

    /// A cheap, smooth blur: shrink a lot, grow back with filtering.
    func yvSoftBlur(_ factor: Int) -> UIImage {
        let w = size.width
        let h = size.height
        let small = YV.bake(max(1, (w / CGFloat(factor)).rounded()), max(1, (h / CGFloat(factor)).rounded())) { c in
            c.interpolationQuality = .high
            self.draw(in: CGRect(x: 0, y: 0, width: max(1, (w / CGFloat(factor)).rounded()),
                                 height: max(1, (h / CGFloat(factor)).rounded())))
        }
        let half = CGFloat(max(1, factor / 2))
        let mid = YV.bake(max(1, (w / half).rounded()), max(1, (h / half).rounded())) { c in
            c.interpolationQuality = .high
            small.draw(in: CGRect(x: 0, y: 0, width: max(1, (w / half).rounded()), height: max(1, (h / half).rounded())))
        }
        return YV.bake(w, h) { c in
            c.interpolationQuality = .high
            mid.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }
}

/// Neon text: a near-white tube with two soft halos, baked once. Returns the picture and its padding.
func yvGlowText(_ text: String, _ p: YVPaint, glow: UInt32, strength: CGFloat = 1) -> (UIImage, CGFloat) {
    let pad = 40 * strength
    let w = max(1, (p.width(text) + pad * 2).rounded(.up))
    let lineH = p.font.ascender - p.font.descender
    let h = max(1, (lineH + pad * 2).rounded(.up))
    let img = YV.bake(w, h) { c in
        let base = p.font.ascender + pad
        var halo = p
        halo.color = YV.alpha(glow, 0.35)
        c.saveGState()
        c.yvShadow(24 * strength, YV.alpha(glow, 0.9))
        c.yvText(text, pad, base, halo)
        c.restoreGState()
        halo.color = YV.alpha(glow, 0.7)
        c.saveGState()
        c.yvShadow(6 * strength, YV.alpha(glow, 0.9))
        c.yvText(text, pad, base, halo)
        c.restoreGState()
        var core = p
        core.color = YV.mix(0xffff_ffff, glow, 0.45)
        c.yvText(text, pad, base, core)
    }
    return (img, pad)
}

/// A rounded rectangle's outline that can be drawn part way round, like Android's PathMeasure:
/// clockwise from the top-left corner's end.
final class YVOutline {
    private var points: [CGPoint] = []
    private var lengths: [CGFloat] = []
    var length: CGFloat { lengths.last ?? 0 }

    init(_ r: CGRect, radius: CGFloat) {
        let rad = min(radius, r.width / 2, r.height / 2)
        func arc(_ cx: CGFloat, _ cy: CGFloat, _ a0: CGFloat) {
            for i in 0...8 {
                let a = a0 + CGFloat(i) / 8 * .pi / 2
                points.append(CGPoint(x: cx + cos(a) * rad, y: cy + sin(a) * rad))
            }
        }
        points.append(CGPoint(x: r.minX + rad, y: r.minY))
        points.append(CGPoint(x: r.maxX - rad, y: r.minY))
        arc(r.maxX - rad, r.minY + rad, -.pi / 2)
        points.append(CGPoint(x: r.maxX, y: r.maxY - rad))
        arc(r.maxX - rad, r.maxY - rad, 0)
        points.append(CGPoint(x: r.minX + rad, y: r.maxY))
        arc(r.minX + rad, r.maxY - rad, .pi / 2)
        points.append(CGPoint(x: r.minX, y: r.minY + rad))
        arc(r.minX + rad, r.minY + rad, .pi)
        var total: CGFloat = 0
        lengths.append(0)
        for i in 1..<points.count {
            total += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
            lengths.append(total)
        }
    }

    private func point(at d: CGFloat) -> CGPoint {
        let d = min(max(d, 0), length)
        var i = 1
        while i < lengths.count - 1 && lengths[i] < d { i += 1 }
        let span = max(lengths[i] - lengths[i - 1], 0.0001)
        let f = (d - lengths[i - 1]) / span
        return CGPoint(x: YV.lerp(points[i - 1].x, points[i].x, f), y: YV.lerp(points[i - 1].y, points[i].y, f))
    }

    /// The part of the outline from `a` to `b` along it.
    func segment(_ a: CGFloat, _ b: CGFloat) -> CGPath {
        let path = CGMutablePath()
        guard b > a else { return path }
        path.move(to: point(at: a))
        for i in lengths.indices where lengths[i] > a && lengths[i] < b { path.addLine(to: points[i]) }
        path.addLine(to: point(at: b))
        return path
    }
}

// MARK: - A look

protocol YearScene: AnyObject {
    func draw(_ c: CGContext, _ t: CGFloat)
}

extension YearScene {
    /// One frame of a look as a picture, for the look picker.
    func still(_ t: CGFloat, width: CGFloat) -> UIImage {
        let h = (width * 16 / 9).rounded()
        return YV.bake(width, h, opaque: true) { c in
            c.scaleBy(x: width / YVTimeline.w, y: h / YVTimeline.h)
            self.draw(c, t)
        }
    }
}

func yearScene(_ theme: YearVideoTheme, _ data: YearVideoData) -> YearScene {
    switch theme {
    case .vinyl: return YVVinylScene(data)
    case .neon: return YVNeonScene(data)
    case .paper: return YVPaperScene(data)
    }
}
