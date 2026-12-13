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

    /// Where Photos' words start: the middle, a little smaller than Your style's.
    static let photoStart = TextPlace(y: 0.5, scale: 0.85)

    static let minScale = 0.6
    static let maxScale = 1.5

    var key: String { String(format: "%.3f-%.3f-%.2f", x, y, scale) }

    /// Sizes in steps of 0.05 between the smallest and biggest allowed, so each makes one video.
    /// Kept between videos as "x,y,scale".
    func encode() -> String { String(format: "%.3f,%.3f,%.2f", x, y, scale) }

    static func decode(_ s: String?) -> TextPlace? {
        guard let v = s?.split(separator: ",").compactMap({ Double(String($0)) }), v.count == 3 else { return nil }
        return TextPlace(x: min(max(v[0], 0), 1), y: min(max(v[1], 0), 1), scale: min(max(v[2], minScale), maxScale))
    }

    static func sized(_ x: Double) -> Double {
        min(max((x * 20).rounded() / 20, minScale), maxScale)
    }
}

/// One video to make: a look, and for Your style how its words and photos look.
struct LyricSpec: Equatable {
    let look: LyricVideoLook
    var text = TextLook()
    var photos: PhotoSet = .none

    var custom: Bool { look == .custom }

    /// Drawn from the person's choices: Your style and Photos.
    var styled: Bool { look == .custom || look == .photos }

    var id: String {
        guard styled else { return look.rawValue }
        var h: UInt64 = 1469598103934665603
        for b in (text.encode() + "|" + photos.key).utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return "\(look.rawValue)-\(text.style.rawValue)-" + String(h, radix: 16)
    }

    /// The frame's height on the 1080-wide drawing.
    var frameH: CGFloat { styled ? text.shape.h : LV.H }

    static func == (a: LyricSpec, b: LyricSpec) -> Bool { a.id == b.id }
}

/// How wide the lyric's lines may run.
private let textW: CGFloat = 920

/// How close moved words may come to the sides.
private let sideGap: CGFloat = 70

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

/// Photos: the clip shared equally, each photo shown once in the order picked. A change moves to
/// a beat (best one on a line's start) or a line's start when one is close, so it still lands on
/// the music. One photo, or none, never changes.
func lyricEvenSchedule(_ lines: [VideoLine], seconds: Double, count: Int,
                       beats: [LyricBeat] = []) -> (cuts: [Double], pick: [Int]) {
    if count <= 1 { return ([0, seconds], [0]) }
    let each = seconds / Double(count)
    let reach = min(0.6, each * 0.25)
    let starts = lines.map(\.start)
    var cuts: [Double] = [0]
    for k in 1..<count {
        let want = each * Double(k)
        let near = beats.filter { abs($0.t - want) <= reach }
        let onLine = near.filter { b in starts.contains { abs($0 - b.t) < 0.22 } }
            .max { $0.strength < $1.strength }
        let strong = near.max { ($0.strength - abs($0.t - want)) < ($1.strength - abs($1.t - want)) }
        let line = starts.filter { abs($0 - want) <= reach }.min { abs($0 - want) < abs($1 - want) }
        let cut = onLine?.t ?? strong?.t ?? line ?? want
        cuts.append(cut > cuts[cuts.count - 1] + 0.1 && cut < seconds - 0.1 ? cut : want)
    }
    cuts.append(seconds)
    return (cuts, Array(0..<count))
}


/// Your style's scene: the photos (or the cover), and the words in the animation, font,
/// colours and effect picked, where and as big as placed, in a tall, feed or square frame.
final class StyleLyricScene: LyricScene {
    private let d: LyricVideoData
    private let photos: [UIImage]
    private let look: TextLook
    private let style: LyricTextStyle
    private let pace: Double
    private let accent: UIColor
    private let ink: UIColor
    /// The colour that goes around the words: dark around light words, light around dark.
    private let around: UIColor
    private let aroundIsWhite: Bool
    private let cuts: [Double]
    private let pick: [Int]
    private let coverArt: UIImage?
    private let backdrop: UIImage
    private let footArt: UIImage?
    /// Photos: only the words on the pictures, no cover or song name.
    private let bare: Bool
    private let title: TextBox
    private let artist: TextBox
    private let mark: LyricMark
    private let font: UIFont
    private let lines: [Line]
    private let beats: [LyricBeat]
    private let grain: Grain?

    // The frame: its height, and the room kept for Blazify's mark above and the song's name below.
    let frameH: CGFloat
    private let tall: Bool
    private let markY: CGFloat
    private let topRoom: CGFloat
    private let footY: CGFloat
    private let bottomRoom: CGFloat
    private let bandH: CGFloat
    private let headH: CGFloat
    private let coverSize: CGFloat
    private let coverY: CGFloat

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
            inkWidth = box.rows.map(\.width).max() ?? 0
        }
    }

    /// `bare` (Photos) leaves only the words on the pictures; `even` shares the time equally
    /// between the photos, each shown once.
    init(_ d: LyricVideoData, photos: [UIImage], look: TextLook, beats: [LyricBeat] = [],
         bare: Bool = false, even: Bool = false) {
        self.d = d
        self.bare = bare
        self.look = look
        style = look.style
        pace = look.pace.k
        self.beats = beats
        place = look.place
        self.photos = photos.map { look.filter.apply($0) }
        backdrop = look.filter.apply(d.backdrop)
        ink = UIColor(rgb: look.color)
        accent = look.highlight == lyricAutoColor ? StyleLyricScene.bright(d.color) : UIColor(rgb: look.highlight)
        aroundIsWhite = !LyricColours.isLight(look.color)
        around = aroundIsWhite ? .white : .black
        grain = look.grain ? Grain(9) : nil

        frameH = look.shape.h
        tall = look.shape == .tall
        markY = tall ? 140 : 64
        topRoom = markY + 70
        footY = frameH - (tall ? 300 : 176)
        bottomRoom = bare ? 150 : frameH - footY + 40
        bandH = min(560, frameH * 0.3)
        headH = tall ? 340 : 220
        coverSize = tall ? 460 : (look.shape == .portrait ? 360 : 280)
        coverY = tall ? 300 : (look.shape == .portrait ? 170 : 120)

        let plan = even
            ? lyricEvenSchedule(d.lines, seconds: d.seconds, count: photos.count, beats: beats)
            : lyricPhotoSchedule(d.lines, seconds: d.seconds, count: photos.count, beats: beats)
        cuts = plan.cuts
        pick = plan.pick
        coverArt = photos.isEmpty && !bare ? LV.rounded(d.cover, coverSize, coverSize, 28) : nil
        footArt = bare ? nil : LV.rounded(d.cover, 116, 116, 14)
        title = TextBox(text: d.title, font: VideoFonts.sans(40, .heavy), width: 700, maxLines: 1)
        artist = TextBox(text: d.artist, font: VideoFonts.sans(32, .medium), width: 700, maxLines: 1)
        mark = LyricMark(d.logoWhite, color: UIColor(white: 1, alpha: 0.92))
        let size = min(max(look.place.scale, TextPlace.minScale), TextPlace.maxScale)
        let own = StyleLyricScene.font(for: style, size: size)
        let f = look.font.font(own.pointSize) ?? own
        font = f
        let upper = style == .pop || style == .oneWord
        lines = d.lines.map { l in
            var words = l.words.isEmpty ? [l.text] : l.words.map(\.text)
            if upper, l.text.uppercased().count == l.text.count { words = words.map { $0.uppercased() } }
            return Line(l, words: words, font: f)
        }
        if style == .blur {
            for l in lines { l.soft = bake(l, passes: [(ink, 20)]) }
        } else if style == .neon {
            for l in lines {
                l.glow = bake(l, passes: [(accent.withAlphaComponent(0.6), 30), (accent.withAlphaComponent(0.95), 9),
                                          (LV.mix(ink, accent, 0.22), 0)])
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

    /// The cover's colour made light and lively, so it reads on any photo.
    static func bright(_ color: UIColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.15 { return UIColor(red: 1, green: 0.769, blue: 0.42, alpha: 1) }
        return UIColor(hue: h, saturation: min(max(s, 0.5), 0.8), brightness: 1, alpha: 1)
    }

    /// The text size this scene was made at, so a live preview can grow its box ahead of it.
    var textScale: Double { min(max(look.place.scale, TextPlace.minScale), TextPlace.maxScale) }

    /// The box the words fill, in the frame's own units: as wide as the widest line and as tall
    /// as the tallest, where they are placed. It stays put while the lines change, so the live
    /// preview's move and resize box never jumps under a finger.
    func textArea() -> CGRect? {
        guard !lines.isEmpty else { return nil }
        let w = lines.map(\.inkWidth).max() ?? 0
        let h = lines.map(\.box.height).max() ?? 0
        let cx = centreX(w)
        let cy = centreY(h)
        return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
    }

    /// Where the words' middle goes, as placed, kept clear of the sides.
    private func centreX(_ w: CGFloat) -> CGFloat {
        if w >= LV.W - sideGap * 2 { return LV.W / 2 }
        return min(max(CGFloat(place.x) * LV.W, sideGap + w / 2), LV.W - sideGap - w / 2)
    }

    /// The same up and down, clear of Blazify's mark and the song's name.
    private func centreY(_ h: CGFloat) -> CGFloat {
        if h >= frameH - topRoom - bottomRoom { return (topRoom + frameH - bottomRoom) / 2 }
        return min(max(CGFloat(place.y) * frameH, topRoom + h / 2), frameH - bottomRoom - h / 2)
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

    // MARK: Effects

    /// How much the drawing is scaled, so shadows (drawn in pixels) keep their size.
    private var pixelScale: CGFloat = 1

    private func shadow(_ size: CGFloat, alpha: Double) -> NSShadow? {
        let s = NSShadow()
        switch look.effect {
        case .shadow:
            // Photos has no shade over its pictures, so its words' shadow is a little stronger
            // to keep white and amber words clear on bright photos.
            s.shadowColor = around.withAlphaComponent(CGFloat((bare ? 0.9 : 0.75) * LV.clamp01(alpha)))
            s.shadowOffset = CGSize(width: size * 0.04 * pixelScale, height: size * 0.06 * pixelScale)
            s.shadowBlurRadius = size * 0.07 * pixelScale
        case .glow:
            s.shadowColor = accent.withAlphaComponent(CGFloat(0.95 * LV.clamp01(alpha)))
            s.shadowOffset = .zero
            s.shadowBlurRadius = size * 0.17 * pixelScale
        default:
            return nil
        }
        return s
    }

    private var stroke: (UIColor, CGFloat)? { look.effect == .outline ? (around, 0.2) : nil }

    /// A rounded box behind each row of the lyric, the way short videos caption.
    private func boxes(_ c: CGContext, _ l: Line, _ o: CGPoint, _ a: Double) {
        let px = font.pointSize * 0.3
        let r = font.pointSize * 0.24
        c.setFillColor(around.withAlphaComponent(CGFloat(LV.clamp01(a) * (aroundIsWhite ? 0.94 : 0.72))).cgColor)
        for row in l.box.rows where row.width >= 1 {
            let rect = CGRect(x: o.x + row.minX - px, y: o.y + row.minY, width: row.width + px * 2,
                              height: row.height + font.pointSize * 0.06)
            c.addPath(UIBezierPath(roundedRect: rect, cornerRadius: r).cgPath)
            c.fillPath()
        }
    }

    /// The whole line in the words' colour with its effect.
    private func inked(_ l: Line, _ o: CGPoint, _ a: Double, color: UIColor? = nil) {
        l.box.draw(at: o, color: color ?? ink, alpha: CGFloat(a), shadow: shadow(font.pointSize, alpha: a), stroke: stroke)
    }

    /// One word with its effect.
    private func drawPiece(_ l: Line, _ p: TextBox.Piece, _ o: CGPoint, color: UIColor? = nil, alpha: Double) {
        let one = TextBox([p.text], font: l.box.font, width: 4000, spacing: 1.06, maxLines: 1)
        one.draw(at: CGPoint(x: o.x + p.rect.minX, y: o.y + p.rect.minY), color: color ?? ink, alpha: CGFloat(alpha),
                 shadow: shadow(font.pointSize, alpha: alpha), stroke: color == nil ? stroke : nil)
    }

    // MARK: Drawing

    func draw(_ c: CGContext, _ t: Double) {
        pixelScale = hypot(c.ctm.a, c.ctm.b)
        if photos.isEmpty { drawCover(c, t) } else { drawPhotos(c, t) }
        if let grain { grain.draw(t, 0.09) }
        let space = CGColorSpaceCreateDeviceRGB()
        if look.vignette {
            let v = CGGradient(colorsSpace: space, colors: [UIColor.clear.cgColor, UIColor.clear.cgColor,
                                                            UIColor(white: 0, alpha: 0.69).cgColor] as CFArray,
                               locations: [0, 0.5, 1])!
            let centre = CGPoint(x: LV.W / 2, y: frameH / 2)
            c.drawRadialGradient(v, startCenter: centre, startRadius: 0, endCenter: centre,
                                 endRadius: hypot(LV.W / 2, frameH / 2) * 1.05, options: [.drawsAfterEndLocation])
        }
        // Photos keeps the pictures bright: no dimming over them, and only a light shade behind
        // the words, whose own shadow keeps them readable.
        if !bare { LV.fill(c, CGRect(x: 0, y: 0, width: LV.W, height: frameH), UIColor(white: 0, alpha: 0.19)) }
        // The shade behind the words follows them.
        let by = min(max(CGFloat(place.y) * frameH, topRoom), frameH - bottomRoom)
        let band = CGGradient(colorsSpace: space, colors: [UIColor.clear.cgColor, UIColor(white: 0, alpha: bare ? 0.25 : 0.5).cgColor,
                                                           UIColor.clear.cgColor] as CFArray, locations: [0, 0.5, 1])!
        c.drawLinearGradient(band, start: CGPoint(x: 0, y: by - bandH), end: CGPoint(x: 0, y: by + bandH), options: [])
        let head = CGGradient(colorsSpace: space, colors: [UIColor(white: 0, alpha: bare ? 0.31 : 0.5).cgColor, UIColor.clear.cgColor] as CFArray,
                              locations: [0, 1])!
        c.drawLinearGradient(head, start: .zero, end: CGPoint(x: 0, y: headH), options: [])
        let foot = CGGradient(colorsSpace: space, colors: [UIColor.clear.cgColor, UIColor(white: 0, alpha: 0.75).cgColor] as CFArray,
                              locations: [0, 1])!
        if !bare {
            c.drawLinearGradient(foot, start: CGPoint(x: 0, y: footY - 260), end: CGPoint(x: 0, y: frameH), options: [])
        }

        for (j, l) in lines.enumerated() {
            let tin = lyricInAt(d.lines, j)
            let tout = lyricOutAt(d.lines, j, d.seconds)
            let a = LV.an(t, tin, 0.3 * pace) * (1 - LV.an(t, tout, lyricOutS, LV.Ease.accel))
            if a <= 0.004 { continue }
            if style == .oneWord {
                oneWord(c, l, t, a)
                continue
            }
            let dy = (1 - LV.an(t, tin, 0.3 * pace)) * 30 - LV.an(t, tout, lyricOutS, LV.Ease.accel) * 30
            let cx = centreX(l.inkWidth)
            let cy = centreY(l.box.height)
            let origin = CGPoint(x: cx - textW / 2, y: cy - l.box.height / 2 + CGFloat(dy))
            if look.effect == .box { boxes(c, l, origin, a) }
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
        if let footArt {
            footArt.draw(in: CGRect(x: 80, y: footY, width: 116, height: 116), blendMode: .normal, alpha: CGFloat(fi))
            let tx: CGFloat = 80 + 116 + 30
            let ty = footY + (116 - title.height - 6 - artist.height) / 2
            title.draw(at: CGPoint(x: tx, y: ty), color: .white, alpha: CGFloat(fi))
            artist.draw(at: CGPoint(x: tx, y: ty + title.height + 6), color: UIColor(white: 1, alpha: 0.75), alpha: CGFloat(fi))
        }
        mark.draw(x: 80, y: markY, alpha: 0.92 * fi)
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
    /// stops and starts), settling in from a little closer as it arrives. The photos are
    /// tall; a feed or square frame shows their middle.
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
        let sx = (w - LV.W) / 2, sy = (h - frameH) / 2
        photos[pick[k]].draw(in: CGRect(x: -sx + CGFloat(dx) * sx * 0.8, y: -sy + CGFloat(dy) * (h - LV.H) / 2 * 0.8,
                                        width: w, height: h),
                             blendMode: .normal, alpha: CGFloat(LV.clamp01(alpha)))
    }

    private func drawCover(_ c: CGContext, _ t: Double) {
        let z = CGFloat((1 + 0.08 * LV.seg(t, 0, d.seconds)) * (1 + pulse(t)))
        let bw = LV.W * z, bh = LV.H * z
        backdrop.draw(in: CGRect(x: (LV.W - bw) / 2, y: (frameH - bh) / 2, width: bw, height: bh))
        guard let art = coverArt else { return }
        let hi = CGFloat(LV.an(t, 0, 0.6))
        art.draw(in: CGRect(x: (LV.W - coverSize) / 2, y: coverY + (1 - hi) * 30, width: coverSize, height: coverSize),
                 blendMode: .normal, alpha: hi)
    }

    // MARK: The styles: each draws one line at `o`

    private func sungWord(_ l: Line, _ p: TextBox.Piece) -> VideoWord? {
        l.line.words.indices.contains(p.word) ? l.line.words[p.word] : nil
    }

    /// The line waits dim; a colour sweeps through each word as it is sung.
    private func karaoke(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        inked(l, o, a * 0.55)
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
            let f = LV.an(t, w.start - 0.06, 0.26 * pace, LV.Ease.expo)
            if f <= 0 { continue }
            let s = CGFloat(LV.lerp(0.55, 1, f) + 0.1 * sin(.pi * f))
            let cx = o.x + p.rect.midX, cy = o.y + p.rect.midY
            c.saveGState()
            c.translateBy(x: cx, y: cy)
            c.scaleBy(x: s, y: s)
            c.translateBy(x: -cx, y: -cy)
            drawPiece(l, p, o, alpha: a * LV.clamp01(f * 1.6))
            c.restoreGState()
        }
    }

    /// Letter by letter as each word is sung, a cursor blinking after the last.
    private func typewriter(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        var cursor: CGRect?
        let attrs: [NSAttributedString.Key: Any] = [.font: l.box.font]
        for p in l.box.pieces {
            guard let w = sungWord(l, p) else { continue }
            let dur = min(max(w.end - w.start, 0.12), 0.7) * pace
            let f = LV.seg(t, w.start - 0.04, w.start - 0.04 + dur)
            if f <= 0 { continue }
            // Characters are whole letters, so Devanagari types a letter with its marks.
            let n = max(p.text.count, 1)
            let shown = min(max(Int(ceil(f * Double(n))), 1), n)
            let text = String(p.text.prefix(shown))
            drawPiece(l, TextBox.Piece(text: text, rect: p.rect, word: p.word), o, alpha: a)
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
            let f = sungWord(l, p).map { LV.an(t, $0.start - 0.08, 0.4 * pace) } ?? 1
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
                drawPiece(l, p, o, alpha: a * f)
                c.restoreGState()
            }
        }
    }

    /// Each word slides up into place from under its own line, as it is sung.
    private func rise(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        for p in l.box.pieces {
            guard let w = sungWord(l, p) else { continue }
            let f = LV.an(t, w.start - 0.1, 0.34 * pace)
            if f <= 0 { continue }
            c.saveGState()
            c.clip(to: CGRect(x: o.x + p.rect.minX - 30, y: o.y + p.rect.minY - 30,
                              width: p.rect.width + 60, height: p.rect.height + 30))
            c.translateBy(x: 0, y: CGFloat(1 - f) * (p.rect.height + 14))
            drawPiece(l, p, o, alpha: a * f)
            c.restoreGState()
        }
    }

    /// An unlit neon tube; each word flickers on as it is sung and stays glowing.
    private func neon(_ c: CGContext, _ l: Line, _ o: CGPoint, _ t: Double, _ a: Double) {
        inked(l, o, a, color: LV.mix(accent, ink, 0.45).withAlphaComponent(0.26))
        guard let glow = l.glow else { return }
        for p in l.box.pieces {
            guard let w = sungWord(l, p) else { continue }
            let dt = t - (w.start - 0.03)
            if dt <= 0 { continue }
            let flick: Double
            if dt < 0.24 * pace {
                let blink: Int = Int(dt * 42) % 3
                flick = blink == 1 ? 0.25 : 1
            } else {
                let phase: Double = t * 7 + Double(p.word)
                flick = 0.93 + 0.07 * sin(phase)
            }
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
        let p = LV.an(t, w.start - 0.04, 0.2 * pace, LV.Ease.expo)
        let s = CGFloat(LV.lerp(1.45, 1, p))
        let text = l.words[k]
        let width = max((text as NSString).size(withAttributes: [.font: font]).width, 1)
        let base = font.pointSize
        let size = min(max(base * (LV.W - sideGap * 2 - 60) / width, 40), base)
        let f = font.withSize(size)
        let alpha = LV.clamp01(a * p * 2)
        let tw = (text as NSString).size(withAttributes: [.font: f]).width
        let cx = centreX(tw)
        let cy = centreY(size * 1.1)
        c.saveGState()
        c.translateBy(x: cx, y: cy)
        c.scaleBy(x: s, y: s)
        c.translateBy(x: -cx, y: -cy)
        if look.effect == .box {
            let px = size * 0.22
            c.setFillColor(around.withAlphaComponent(CGFloat(alpha * (aroundIsWhite ? 0.94 : 0.72))).cgColor)
            c.addPath(UIBezierPath(roundedRect: CGRect(x: cx - tw / 2 - px, y: cy - size * 0.52, width: tw + px * 2,
                                                       height: size * 1.02), cornerRadius: px).cgPath)
            c.fillPath()
        }
        let one = TextBox([text], font: f, width: 4000, spacing: 1, maxLines: 1)
        one.draw(at: CGPoint(x: cx - tw / 2, y: cy - one.height / 2), color: ink, alpha: CGFloat(alpha),
                 shadow: shadow(size, alpha: alpha), stroke: stroke)
        c.restoreGState()
    }
}
