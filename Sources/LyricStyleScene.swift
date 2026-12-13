import CoreImage
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Your style: the person's own photos (or the song's cover when there are none), each held
/// a moment with a slow push or pan and cut on the lines with a quick zoom and flash, and
/// the words moving in the way picked. The same seven animations as the Android app.

/// How the words of Your style move.
enum LyricTextStyle: String, CaseIterable, Identifiable {
    case karaoke, pop, typewriter, blur, rise, neon, oneWord

    var id: String { rawValue }

    var name: String {
        switch self {
        case .karaoke: return String(localized: "Karaoke")
        case .pop: return String(localized: "Pop")
        case .typewriter: return String(localized: "Typewriter")
        case .blur: return String(localized: "Focus")
        case .rise: return String(localized: "Rise")
        case .neon: return String(localized: "Neon")
        case .oneWord: return String(localized: "One word")
        }
    }
}

/// The person's photos, cropped to the video's frame; the same photos make the same key.
final class PhotoSet {
    static let maxPhotos = 10
    static let none = PhotoSet(ids: [], images: [])

    let ids: [String]
    let images: [UIImage]

    init(ids: [String], images: [UIImage]) {
        self.ids = ids
        self.images = images
    }

    var isEmpty: Bool { images.isEmpty }
    var count: Int { images.count }

    var key: String {
        guard !ids.isEmpty else { return "none" }
        var h: UInt64 = 1469598103934665603
        for b in ids.joined(separator: "|").utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return String(h, radix: 16)
    }

    func removing(at i: Int) -> PhotoSet {
        PhotoSet(ids: ids.enumerated().filter { $0.offset != i }.map(\.element),
                 images: images.enumerated().filter { $0.offset != i }.map(\.element))
    }
}

/// Where Your style's words sit and how big: the middle of the lyric as a share of the
/// frame's width and height, and its size against the style's own. The scene keeps it off
/// the edges.
struct TextPlace: Equatable {
    var x: Double = 0.5
    var y: Double = 0.583
    var scale: Double = 1

    static let minScale = 0.6
    static let maxScale = 1.5

    var key: String { String(format: "%.3f-%.3f-%.2f", x, y, scale) }

    /// Sizes in steps of 0.05 between the smallest and biggest allowed, so each makes one video.
    static func sized(_ x: Double) -> Double {
        min(max((x * 20).rounded() / 20, minScale), maxScale)
    }
}

/// One video to make: a look, and for Your style its text animation, photos and text place.
struct LyricSpec: Equatable {
    let look: LyricVideoLook
    var style: LyricTextStyle = .karaoke
    var photos: PhotoSet = .none
    var place = TextPlace()

    var id: String {
        look == .custom ? "custom-\(style.rawValue)-\(photos.key)-\(place.key)" : look.rawValue
    }

    static func == (a: LyricSpec, b: LyricSpec) -> Bool { a.id == b.id }
}

/// Where the middle of the lyric sits unless moved, and how wide its lines may run.
private let textY: CGFloat = 1120
private let textW: CGFloat = 920

/// How close moved words may come to the sides, and to Blazify's mark and the song's name.
private let sideGap: CGFloat = 70
private let topGap: CGFloat = 210
private let bottomGap: CGFloat = 340

/// How long one photo takes to fade into the next, the beat landing near its end.
private let fadeS = 0.32

/// When each photo starts and which it is: about one photo per stretch of the clip (1.3 to
/// 3.2 s each), every change on a beat when the song gives one, best a beat that is also a
/// line's start, the photos taken in turn. One photo, or none, never changes.
func lyricPhotoSchedule(_ lines: [VideoLine], seconds: Double, count: Int,
                        beats: [LyricBeat] = []) -> (cuts: [Double], pick: [Int]) {
    if count <= 1 { return ([0, seconds], [0]) }
    let gap = min(max(seconds / Double(count), 1.3), 3.2)
    let starts = lines.map(\.start)
    var cuts: [Double] = [0]
    while true {
        let last = cuts[cuts.count - 1]
        let lo = last + gap * 0.7
        let hi = last + gap * 1.45
        if lo >= seconds - 0.8 { break }
        let want = last + gap
        let inReach = beats.filter { $0.t >= lo && $0.t <= hi }
        let onLine = inReach.filter { b in starts.contains { abs($0 - b.t) < 0.22 } }
            .max { $0.strength < $1.strength }
        let strong = inReach.max { ($0.strength - abs($0.t - want) * 0.35) < ($1.strength - abs($1.t - want) * 0.35) }
        let line = starts.filter { $0 >= lo && $0 <= hi }.min { abs($0 - want) < abs($1 - want) }
        let cut = onLine?.t ?? strong?.t ?? line ?? want
        if cut >= seconds - 0.8 { break }
        cuts.append(cut)
    }
    cuts.append(seconds)
    return (cuts, (0..<(cuts.count - 1)).map { $0 % count })
}

final class StyleLyricScene: LyricScene {
    private let d: LyricVideoData
    private let photos: [UIImage]
    private let style: LyricTextStyle
    private let accent: UIColor
    private let cuts: [Double]
    private let pick: [Int]
    private let coverArt: UIImage?
    private let footArt: UIImage
    private let title: TextBox
    private let artist: TextBox
    private let mark: LyricMark
    private let font: UIFont
    private let lines: [Line]
    private let beats: [LyricBeat]
    /// Where the words sit; the live preview moves them without making the scene again.
    var place: TextPlace

    /// One line, laid out once, with what its style bakes ahead.
    private final class Line {
        let line: VideoLine
        let box: TextBox
        let pad: CGFloat = 48
        var soft: UIImage?
        var glow: UIImage?
        var words: [String]
        /// The widest row's ink, so moved words keep clear of the sides.
        let inkWidth: CGFloat

        init(_ line: VideoLine, words: [String], font: UIFont) {
            self.line = line
            self.words = words
            box = TextBox(words, font: font, width: textW, align: .center, spacing: 1.06, maxLines: 4)
            var rows: [CGFloat: (CGFloat, CGFloat)] = [:]
            for p in box.pieces {
                let r = rows[p.rect.minY] ?? (p.rect.minX, p.rect.maxX)
                rows[p.rect.minY] = (min(r.0, p.rect.minX), max(r.1, p.rect.maxX))
            }
            inkWidth = rows.values.map { $0.1 - $0.0 }.max() ?? 0
        }
    }

    init(_ d: LyricVideoData, photos: [UIImage], style: LyricTextStyle,
         beats: [LyricBeat] = [], place: TextPlace = TextPlace()) {
        self.d = d
        self.photos = photos
        self.style = style
        self.beats = beats
        self.place = place
        accent = StyleLyricScene.bright(d.color)
        let plan = lyricPhotoSchedule(d.lines, seconds: d.seconds, count: photos.count, beats: beats)
        cuts = plan.cuts
        pick = plan.pick
        coverArt = photos.isEmpty ? LV.rounded(d.cover, 460, 460, 28) : nil
        footArt = LV.rounded(d.cover, 116, 116, 14)
        title = TextBox(text: d.title, font: VideoFonts.sans(40, .heavy), width: 700, maxLines: 1)
        artist = TextBox(text: d.artist, font: VideoFonts.sans(32, .medium), width: 700, maxLines: 1)
        mark = LyricMark(d.logoWhite, color: UIColor(white: 1, alpha: 0.92))
        let f = StyleLyricScene.font(for: style, size: min(max(place.scale, TextPlace.minScale), TextPlace.maxScale))
        font = f
        let upper = style == .pop || style == .oneWord
        lines = d.lines.map { l in
            var words = l.words.isEmpty ? [l.text] : l.words.map(\.text)
            if upper, l.text.uppercased().count == l.text.count { words = words.map { $0.uppercased() } }
            return Line(l, words: words, font: f)
        }
        if style == .blur {
            for l in lines { l.soft = bake(l, passes: [(.white, 20)]) }
        } else if style == .neon {
            for l in lines {
                l.glow = bake(l, passes: [(accent.withAlphaComponent(0.6), 30), (accent.withAlphaComponent(0.95), 9),
                                          (LV.mix(.white, accent, 0.22), 0)])
            }
        }
    }

    static func font(for style: LyricTextStyle, size k: Double = 1) -> UIFont {
        let z = CGFloat(k)
        switch style {
        case .karaoke: return VideoFonts.sans(86 * z, .heavy)
        case .pop: return VideoFonts.condensed(132 * z)
        case .typewriter: return VideoFonts.mono(80 * z)
        case .blur: return VideoFonts.serif(104 * z)
        case .rise: return VideoFonts.sans(90 * z, .heavy)
        case .neon: return VideoFonts.sans(90 * z, .bold)
        case .oneWord: return VideoFonts.condensed(230 * z)
        }
    }

    /// Where the words' middle goes, as placed, kept clear of the sides.
    private func centreX(_ w: CGFloat) -> CGFloat {
        if w >= LV.W - sideGap * 2 { return LV.W / 2 }
        return min(max(CGFloat(place.x) * LV.W, sideGap + w / 2), LV.W - sideGap - w / 2)
    }

    /// The same up and down, clear of Blazify's mark and the song's name.
    private func centreY(_ h: CGFloat) -> CGFloat {
        if h >= LV.H - topGap - bottomGap { return (topGap + LV.H - bottomGap) / 2 }
        return min(max(CGFloat(place.y) * LV.H, topGap + h / 2), LV.H - bottomGap - h / 2)
    }

    /// When photo `k` starts fading in: the beat lands three quarters of the way through.
    private func fadeStart(_ k: Int) -> Double { k == 0 ? 0 : cuts[k] - fadeS * 0.75 }

    /// The picture swelling a touch on each strong beat: a soft rise, a slow fall.
    private func pulse(_ t: Double) -> Double {
        guard let beat = beats.last(where: { $0.t <= t }), beat.strength >= 0.45 else { return 0 }
        let age = t - beat.t
        let env = age < 0.06 ? (1 - cos(.pi * age / 0.06)) / 2 : exp(-(age - 0.06) / 0.24)
        return 0.02 * beat.strength * env
    }

    /// The cover's colour made light and lively, so it reads on any photo.
    static func bright(_ color: UIColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.15 { return UIColor(red: 1, green: 0.769, blue: 0.42, alpha: 1) }
        return UIColor(hue: h, saturation: min(max(s, 0.5), 0.8), brightness: 1, alpha: 1)
    }

    private static let ci = CIContext(options: nil)

    /// The line drawn once per pass (a colour, blurred by a radius), stacked into one picture.
    private func bake(_ l: Line, passes: [(UIColor, CGFloat)]) -> UIImage {
        let size = CGSize(width: textW + l.pad * 2, height: l.box.height + l.pad * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        var layers: [UIImage] = []
        for (color, radius) in passes {
            let flat = renderer.image { _ in
                l.box.draw(at: CGPoint(x: l.pad, y: l.pad), color: color, alpha: 1)
            }
            guard radius > 0, let input = CIImage(image: flat) else { layers.append(flat); continue }
            let out = input.clampedToExtent().applyingGaussianBlur(sigma: Double(radius) / 2).cropped(to: input.extent)
            if let cg = StyleLyricScene.ci.createCGImage(out, from: input.extent) {
                layers.append(UIImage(cgImage: cg))
            }
        }
        return renderer.image { _ in for layer in layers { layer.draw(at: .zero) } }
    }

    func draw(_ c: CGContext, _ t: Double) {
        if photos.isEmpty { drawCover(c, t) } else { drawPhotos(c, t) }
        LV.fill(c, CGRect(x: 0, y: 0, width: LV.W, height: LV.H), UIColor(white: 0, alpha: 0.19))
        let space = CGColorSpaceCreateDeviceRGB()
        // The shade behind the words follows them.
        let by = min(max(CGFloat(place.y) * LV.H, topGap), LV.H - bottomGap)
        let band = CGGradient(colorsSpace: space, colors: [UIColor.clear.cgColor, UIColor(white: 0, alpha: 0.5).cgColor,
                                                           UIColor.clear.cgColor] as CFArray, locations: [0, 0.5, 1])!
        c.drawLinearGradient(band, start: CGPoint(x: 0, y: by - 560), end: CGPoint(x: 0, y: by + 560), options: [])
        let head = CGGradient(colorsSpace: space, colors: [UIColor(white: 0, alpha: 0.5).cgColor, UIColor.clear.cgColor] as CFArray,
                              locations: [0, 1])!
        c.drawLinearGradient(head, start: .zero, end: CGPoint(x: 0, y: 340), options: [])
        let foot = CGGradient(colorsSpace: space, colors: [UIColor.clear.cgColor, UIColor(white: 0, alpha: 0.75).cgColor] as CFArray,
                              locations: [0, 1])!
        c.drawLinearGradient(foot, start: CGPoint(x: 0, y: LV.H - 560), end: CGPoint(x: 0, y: LV.H), options: [])

        for (j, l) in lines.enumerated() {
            let tin = lyricInAt(d.lines, j)
            let tout = lyricOutAt(d.lines, j, d.seconds)
            let a = LV.an(t, tin, 0.3) * (1 - LV.an(t, tout, lyricOutS, LV.Ease.accel))
            if a <= 0.004 { continue }
            if style == .oneWord {
                oneWord(c, l, t, a)
                continue
            }
            let dy = (1 - LV.an(t, tin, 0.3)) * 30 - LV.an(t, tout, lyricOutS, LV.Ease.accel) * 30
            let cx = centreX(l.inkWidth)
            let cy = centreY(l.box.height)
            let origin = CGPoint(x: cx - textW / 2, y: cy - l.box.height / 2 + CGFloat(dy))
            switch style {
            case .karaoke: karaoke(c, l, origin, t, a)
            case .pop: pop(c, l, origin, t, a)
            case .typewriter: typewriter(c, l, origin, t, a)
            case .blur: blur(c, l, origin, t, a)
            case .rise: rise(c, l, origin, t, a)
            case .neon: neon(c, l, origin, t, a)
            case .oneWord: break
            }
        }

        // The song's name at the foot, Blazify at the top.
        let fi = LV.an(t, 0.1, 0.5)
        footArt.draw(in: CGRect(x: 80, y: LV.H - 300, width: 116, height: 116), blendMode: .normal, alpha: CGFloat(fi))
        let tx: CGFloat = 80 + 116 + 30
        let ty = LV.H - 300 + (116 - title.height - 6 - artist.height) / 2
        title.draw(at: CGPoint(x: tx, y: ty), color: .white, alpha: CGFloat(fi))
        artist.draw(at: CGPoint(x: tx, y: ty + title.height + 6), color: UIColor(white: 1, alpha: 0.75), alpha: CGFloat(fi))
        mark.draw(x: 80, y: 140, alpha: 0.92 * fi)
    }

    private func drawPhotos(_ c: CGContext, _ t: Double) {
        var i = 0
        while i < cuts.count - 2, t >= fadeStart(i + 1) { i += 1 }
        let swell = 1 + pulse(t)
        let fs = fadeStart(i)
        if i > 0, t < fs + fadeS {
            // The last photo keeps moving under the new one as it fades in.
            drawPhoto(i - 1, t, 1, swell)
            drawPhoto(i, t, (1 - cos(.pi * LV.seg(t, fs, fs + fadeS))) / 2, swell)
        } else {
            drawPhoto(i, t, 1, swell)
        }
    }

    /// Photo `k` at `t`: a steady push in, pan, pull out or rise (no easing, so it never
    /// stops and starts), settling in from a little closer as it arrives.
    private func drawPhoto(_ k: Int, _ t: Double, _ alpha: Double, _ swell: Double) {
        let from = fadeStart(k)
        let to = k + 1 < cuts.count - 1 ? fadeStart(k + 1) + fadeS : cuts[cuts.count - 1]
        let u = LV.clamp01((t - from) / max(to - from, 0.1))
        var z: Double
        var dx = 0.0, dy = 0.0
        switch k % 4 {
        case 0: z = 1.05 + 0.09 * u
        case 1: z = 1.12; dx = -1 + 2 * u
        case 2: z = 1.14 - 0.09 * u
        default: z = 1.12; dy = 1 - 2 * u
        }
        if k > 0 { z *= 1 + 0.05 * (1 - LV.Ease.decel(LV.seg(t, from, from + fadeS + 0.3))) }
        z *= swell
        let w = LV.W * CGFloat(z), h = LV.H * CGFloat(z)
        let sx = (w - LV.W) / 2, sy = (h - LV.H) / 2
        photos[pick[k]].draw(in: CGRect(x: -sx + CGFloat(dx) * sx * 0.8, y: -sy + CGFloat(dy) * sy * 0.8,
                                        width: w, height: h),
                             blendMode: .normal, alpha: CGFloat(LV.clamp01(alpha)))
    }

    private func drawCover(_ c: CGContext, _ t: Double) {
        let z = CGFloat((1 + 0.08 * LV.seg(t, 0, d.seconds)) * (1 + pulse(t)))
        let bw = LV.W * z, bh = LV.H * z
        d.backdrop.draw(in: CGRect(x: (LV.W - bw) / 2, y: (LV.H - bh) / 2, width: bw, height: bh))
        guard let art = coverArt else { return }
        let hi = CGFloat(LV.an(t, 0, 0.6))
        art.draw(in: CGRect(x: (LV.W - 460) / 2, y: 300 + (1 - hi) * 30, width: 460, height: 460),
                 blendMode: .normal, alpha: hi)
    }

    // MARK: The styles: each draws one line at `o`

    private func sungWord(_ l: Line, _ p: TextBox.Piece) -> VideoWord? {
        l.line.words.indices.contains(p.word) ? l.line.words[p.word] : nil
    }

    private func drawPiece(_ l: Line, _ p: TextBox.Piece, _ o: CGPoint, color: UIColor, alpha: Double) {
        let one = TextBox([p.text], font: l.box.font, width: 4000, spacing: 1.06, maxLines: 1)
        one.draw(at: CGPoint(x: o.x + p.rect.minX, y: o.y + p.rect.minY), color: color, alpha: CGFloat(alpha))
    }

    /// The line waits dim; a colour sweeps through each word as it is sung.
    private func karaoke(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        l.box.draw(at: o, color: .white, alpha: CGFloat(a * 0.55))
        for p in l.box.pieces {
            guard let w = sungWord(l, p) else { continue }
            let f = LV.seg(t, w.start, w.end)
            if f <= 0 { continue }
            c.saveGState()
            c.clip(to: CGRect(x: o.x + p.rect.minX - 4, y: o.y + p.rect.minY - 12,
                              width: (p.rect.width + 8) * CGFloat(f), height: p.rect.height + 24))
            drawPiece(l, p, o, color: accent, alpha: a)
            c.restoreGState()
        }
    }

    /// Nothing until a word is sung; then it punches in with a little overshoot.
    private func pop(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        for p in l.box.pieces {
            guard let w = sungWord(l, p) else { continue }
            let f = LV.an(t, w.start - 0.06, 0.26, LV.Ease.expo)
            if f <= 0 { continue }
            let s = CGFloat(LV.lerp(0.55, 1, f) + 0.1 * sin(.pi * f))
            let cx = o.x + p.rect.midX, cy = o.y + p.rect.midY
            c.saveGState()
            c.translateBy(x: cx, y: cy)
            c.scaleBy(x: s, y: s)
            c.translateBy(x: -cx, y: -cy)
            drawPiece(l, p, o, color: .white, alpha: a * LV.clamp01(f * 1.6))
            c.restoreGState()
        }
    }

    /// Letter by letter as each word is sung, a cursor blinking after the last.
    private func typewriter(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        var cursor: CGRect?
        let attrs: [NSAttributedString.Key: Any] = [.font: l.box.font]
        for p in l.box.pieces {
            guard let w = sungWord(l, p) else { continue }
            let dur = min(max(w.end - w.start, 0.12), 0.7)
            let f = LV.seg(t, w.start - 0.04, w.start - 0.04 + dur)
            if f <= 0 { continue }
            // Characters are whole letters, so Devanagari types a letter with its marks.
            let n = max(p.text.count, 1)
            let shown = min(max(Int(ceil(f * Double(n))), 1), n)
            let text = String(p.text.prefix(shown))
            let piece = TextBox.Piece(text: text, rect: p.rect, word: p.word)
            drawPiece(l, piece, o, color: .white, alpha: a)
            let width = (text as NSString).size(withAttributes: attrs).width
            cursor = CGRect(x: o.x + p.rect.minX + width, y: o.y + p.rect.minY, width: 0, height: p.rect.height)
        }
        guard let r = cursor, Int(t * 2.4) % 2 == 0 else { return }
        let h = r.height * 0.72
        LV.fill(c, CGRect(x: r.minX + 6, y: r.midY - h / 2, width: 8, height: h), accent.withAlphaComponent(CGFloat(a)))
    }

    /// The line waits blurred; each word comes into focus as it is sung.
    private func blur(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        guard let soft = l.soft else { return }
        for p in l.box.pieces {
            let f = sungWord(l, p).map { LV.an(t, $0.start - 0.08, 0.4) } ?? 1
            if f < 1 {
                c.saveGState()
                c.clip(to: CGRect(x: o.x + p.rect.minX - 14, y: o.y + p.rect.minY - 40,
                                  width: p.rect.width + 28, height: p.rect.height + 80))
                soft.draw(at: CGPoint(x: o.x - l.pad, y: o.y - l.pad), blendMode: .normal, alpha: CGFloat(a * 0.8 * (1 - f)))
                c.restoreGState()
            }
            if f > 0 {
                let s = CGFloat(LV.lerp(1.08, 1, f))
                let cx = o.x + p.rect.midX, cy = o.y + p.rect.midY
                c.saveGState()
                c.translateBy(x: cx, y: cy)
                c.scaleBy(x: s, y: s)
                c.translateBy(x: -cx, y: -cy)
                drawPiece(l, p, o, color: .white, alpha: a * f)
                c.restoreGState()
            }
        }
    }

    /// Each word slides up into place from under its own line, as it is sung.
    private func rise(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        for p in l.box.pieces {
            guard let w = sungWord(l, p) else { continue }
            let f = LV.an(t, w.start - 0.1, 0.34)
            if f <= 0 { continue }
            c.saveGState()
            c.clip(to: CGRect(x: o.x + p.rect.minX - 14, y: o.y + p.rect.minY - 14,
                              width: p.rect.width + 28, height: p.rect.height + 14))
            c.translateBy(x: 0, y: CGFloat(1 - f) * (p.rect.height + 14))
            drawPiece(l, p, o, color: .white, alpha: a * f)
            c.restoreGState()
        }
    }

    /// An unlit neon tube; each word flickers on as it is sung and stays glowing.
    private func neon(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        l.box.draw(at: o, color: LV.mix(accent, .white, 0.45).withAlphaComponent(0.26), alpha: CGFloat(a))
        guard let glow = l.glow else { return }
        for p in l.box.pieces {
            guard let w = sungWord(l, p) else { continue }
            let dt = t - (w.start - 0.03)
            if dt <= 0 { continue }
            let flick = dt < 0.24 ? (Int(dt * 42) % 3 == 1 ? 0.25 : 1) : 0.93 + 0.07 * sin(t * 7 + Double(p.word))
            c.saveGState()
            c.clip(to: CGRect(x: o.x + p.rect.minX - 14, y: o.y + p.rect.minY - 50,
                              width: p.rect.width + 28, height: p.rect.height + 100))
            glow.draw(at: CGPoint(x: o.x - l.pad, y: o.y - l.pad), blendMode: .normal, alpha: CGFloat(LV.clamp01(a * flick)))
            c.restoreGState()
        }
    }

    /// One word at a time, as big as it fits, landing as it is sung.
    private func oneWord(_ c: CGContext, _ l: Line, _ t: Double, _ a: Double) {
        guard let k = l.line.words.lastIndex(where: { t >= $0.start - 0.04 }), l.words.indices.contains(k) else { return }
        let w = l.line.words[k]
        let p = LV.an(t, w.start - 0.04, 0.2, LV.Ease.expo)
        let s = CGFloat(LV.lerp(1.45, 1, p))
        let text = l.words[k]
        let width = max((text as NSString).size(withAttributes: [.font: font]).width, 1)
        let base = font.pointSize
        let size = min(max(base * (LV.W - sideGap * 2) / width, 40), base)
        let f = VideoFonts.condensed(size)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: f, .foregroundColor: UIColor(white: 1, alpha: CGFloat(LV.clamp01(a * p * 2))),
        ]
        let tw = (text as NSString).size(withAttributes: attrs).width
        let cx = centreX(tw)
        let cy = centreY(size * 1.1)
        c.saveGState()
        c.translateBy(x: cx, y: cy)
        c.scaleBy(x: s, y: s)
        c.translateBy(x: -cx, y: -cy)
        (text as NSString).draw(at: CGPoint(x: cx - tw / 2, y: cy - f.lineHeight / 2), withAttributes: attrs)
        c.restoreGState()
    }
}
