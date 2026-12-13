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

/// One video to make: a look, and for Your style its text animation and photos.
struct LyricSpec: Equatable {
    let look: LyricVideoLook
    var style: LyricTextStyle = .karaoke
    var photos: PhotoSet = .none

    var id: String {
        look == .custom ? "custom-\(style.rawValue)-\(photos.key)" : look.rawValue
    }

    static func == (a: LyricSpec, b: LyricSpec) -> Bool { a.id == b.id }
}

/// Where the middle of the lyric sits, and how wide it may run.
private let textY: CGFloat = 1120
private let textW: CGFloat = 920

/// When each picture starts and which photo it shows: a cut on every line, longer stretches
/// split so every photo gets a turn and none stays longer than 4.5 s, the photos in turn.
func lyricPhotoSchedule(_ lines: [VideoLine], seconds: Double, count: Int) -> (cuts: [Double], pick: [Int]) {
    var b: [Double] = [0]
    for l in lines {
        let s = l.start - 0.02
        if s - b[b.count - 1] >= 0.9, seconds - s >= 0.9 { b.append(s) }
    }
    b.append(seconds)
    func longest() -> Int {
        (0..<(b.count - 1)).max { b[$0 + 1] - b[$0] < b[$1 + 1] - b[$1] } ?? 0
    }
    func split(_ i: Int) { b.insert(b[i] + (b[i + 1] - b[i]) / 2, at: i + 1) }
    while count > 1, b.count - 1 < count {
        let i = longest()
        if b[i + 1] - b[i] < 1.8 { break }
        split(i)
    }
    if count > 0 {
        while true {
            let i = longest()
            if b[i + 1] - b[i] <= 4.5 { break }
            split(i)
        }
    }
    let n = b.count - 1
    return (b, (0..<n).map { count == 0 ? 0 : $0 % count })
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

    /// One line, laid out once, with what its style bakes ahead.
    private final class Line {
        let line: VideoLine
        let box: TextBox
        let pad: CGFloat = 48
        var soft: UIImage?
        var glow: UIImage?
        var words: [String]

        init(_ line: VideoLine, words: [String], font: UIFont) {
            self.line = line
            self.words = words
            box = TextBox(words, font: font, width: textW, align: .center, spacing: 1.06, maxLines: 4)
        }
    }

    init(_ d: LyricVideoData, photos: [UIImage], style: LyricTextStyle) {
        self.d = d
        self.photos = photos
        self.style = style
        accent = StyleLyricScene.bright(d.color)
        let plan = lyricPhotoSchedule(d.lines, seconds: d.seconds, count: photos.count)
        cuts = plan.cuts
        pick = plan.pick
        coverArt = photos.isEmpty ? LV.rounded(d.cover, 460, 460, 28) : nil
        footArt = LV.rounded(d.cover, 116, 116, 14)
        title = TextBox(text: d.title, font: VideoFonts.sans(40, .heavy), width: 700, maxLines: 1)
        artist = TextBox(text: d.artist, font: VideoFonts.sans(32, .medium), width: 700, maxLines: 1)
        mark = LyricMark(d.logoWhite, color: UIColor(white: 1, alpha: 0.92))
        let f = StyleLyricScene.font(for: style)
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

    static func font(for style: LyricTextStyle) -> UIFont {
        switch style {
        case .karaoke: return VideoFonts.sans(86, .heavy)
        case .pop: return VideoFonts.condensed(132)
        case .typewriter: return VideoFonts.mono(80)
        case .blur: return VideoFonts.serif(104)
        case .rise: return VideoFonts.sans(90, .heavy)
        case .neon: return VideoFonts.sans(90, .bold)
        case .oneWord: return VideoFonts.condensed(230)
        }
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
        let band = CGGradient(colorsSpace: space, colors: [UIColor.clear.cgColor, UIColor(white: 0, alpha: 0.5).cgColor,
                                                           UIColor.clear.cgColor] as CFArray, locations: [0, 0.5, 1])!
        c.drawLinearGradient(band, start: CGPoint(x: 0, y: textY - 560), end: CGPoint(x: 0, y: textY + 560), options: [])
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
            let origin = CGPoint(x: (LV.W - textW) / 2, y: textY - l.box.height / 2 + CGFloat(dy))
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
        while i < cuts.count - 2, t >= cuts[i + 1] { i += 1 }
        let start = cuts[i]
        let u = LV.seg(t, start, cuts[i + 1])
        let sine = (1 - cos(.pi * u)) / 2
        var z: Double
        var dx = 0.0, dy = 0.0
        switch i % 4 {
        case 0: z = LV.lerp(1.04, 1.14, sine)
        case 1: z = 1.12; dx = LV.lerp(-1, 1, sine)
        case 2: z = LV.lerp(1.14, 1.04, sine)
        default: z = 1.12; dy = LV.lerp(1, -1, sine)
        }
        // A cut lands with a quick zoom settling back, and a flash.
        if i > 0 { z *= 1 + 0.12 * (1 - LV.an(t, start, 0.4, LV.Ease.expo)) }
        let w = LV.W * CGFloat(z), h = LV.H * CGFloat(z)
        let sx = (w - LV.W) / 2, sy = (h - LV.H) / 2
        photos[pick[i]].draw(in: CGRect(x: -sx + CGFloat(dx) * sx * 0.8, y: -sy + CGFloat(dy) * sy * 0.8,
                                        width: w, height: h))
        if i > 0 {
            let f = 1 - LV.seg(t, start, start + 0.16)
            if f > 0 { LV.fill(c, CGRect(x: 0, y: 0, width: LV.W, height: LV.H), UIColor(white: 1, alpha: f * 0.42)) }
        }
    }

    private func drawCover(_ c: CGContext, _ t: Double) {
        let z = CGFloat(1 + 0.08 * LV.seg(t, 0, d.seconds))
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
        let size = min(max(230 * 940 / width, 60), 230)
        let f = VideoFonts.condensed(size)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: f, .foregroundColor: UIColor(white: 1, alpha: CGFloat(LV.clamp01(a * p * 2))),
        ]
        let tw = (text as NSString).size(withAttributes: attrs).width
        c.saveGState()
        c.translateBy(x: LV.W / 2, y: textY)
        c.scaleBy(x: s, y: s)
        c.translateBy(x: -LV.W / 2, y: -textY)
        (text as NSString).draw(at: CGPoint(x: (LV.W - tw) / 2, y: textY - f.lineHeight / 2), withAttributes: attrs)
        c.restoreGState()
    }
}
