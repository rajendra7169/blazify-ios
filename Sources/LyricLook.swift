import CoreImage
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Everything about how Your style looks, and the changes to the song's side of the video
/// that every look shares. The same choices always make the same video.

/// The fonts Your style offers: the system's own, and ones every iPhone already has.
enum LyricFont: String, CaseIterable, Identifiable {
    case auto, clean, tall, narrow, elegant, classic, fancy, handwritten, playful, code, typed

    var id: String { rawValue }

    /// Nil for Auto: the text animation's own font.
    func font(_ size: CGFloat) -> UIFont? {
        switch self {
        case .auto: return nil
        case .clean: return VideoFonts.sans(size, .heavy)
        case .tall: return VideoFonts.condensed(size)
        case .narrow: return UIFont.systemFont(ofSize: size, weight: .bold, width: .condensed)
        case .elegant: return VideoFonts.serif(size)
        case .classic: return UIFont(name: "Georgia-Bold", size: size)
        case .fancy: return UIFont(name: "Didot-Bold", size: size)
        case .handwritten: return UIFont(name: "Noteworthy-Bold", size: size)
        case .playful: return UIFont(name: "ChalkboardSE-Bold", size: size)
        case .code: return VideoFonts.mono(size)
        case .typed: return UIFont(name: "AmericanTypewriter-Bold", size: size)
        }
    }

    /// Whether this phone has the font; Auto always.
    var available: Bool { self == .auto || font(20) != nil }
}

/// What sits around the words so they read on any photo.
enum TextEffect: String, CaseIterable, Identifiable {
    case none, outline, box, shadow, glow

    var id: String { rawValue }

    var name: String {
        switch self {
        case .none: return String(localized: "None")
        case .outline: return String(localized: "Outline")
        case .box: return String(localized: "Box")
        case .shadow: return String(localized: "Shadow")
        case .glow: return String(localized: "Glow")
        }
    }
}

/// How quickly each word makes its entrance.
enum TextPace: String, CaseIterable, Identifiable {
    case slow, normal, fast

    var id: String { rawValue }

    var k: Double {
        switch self {
        case .slow: return 1.7
        case .normal: return 1
        case .fast: return 0.55
        }
    }

    var name: String {
        switch self {
        case .slow: return String(localized: "Slow")
        case .normal: return String(localized: "Normal")
        case .fast: return String(localized: "Fast")
        }
    }
}

/// A colour treatment for the photos (and the cover's backdrop).
enum PhotoFilter: String, CaseIterable, Identifiable {
    case none, warm, cool, mono, faded, vivid

    var id: String { rawValue }

    var name: String {
        switch self {
        case .none: return String(localized: "Original")
        case .warm: return String(localized: "Warm")
        case .cool: return String(localized: "Cool")
        case .mono: return String(localized: "Black & white")
        case .faded: return String(localized: "Faded")
        case .vivid: return String(localized: "Vivid")
        }
    }

    private static let ci = CIContext(options: nil)

    /// The picture with this filter on it; the picture itself for Original.
    func apply(_ image: UIImage) -> UIImage {
        guard self != .none, let input = CIImage(image: image) else { return image }
        func matrix(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ br: CGFloat, _ bg: CGFloat, _ bb: CGFloat,
                    on img: CIImage) -> CIImage {
            img.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
                "inputBiasVector": CIVector(x: br / 255, y: bg / 255, z: bb / 255, w: 0),
            ])
        }
        func saturate(_ s: CGFloat, _ img: CIImage) -> CIImage {
            img.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: s])
        }
        let out: CIImage
        switch self {
        case .none: out = input
        case .warm: out = matrix(1.08, 1.0, 0.84, 14, 4, -10, on: input)
        case .cool: out = matrix(0.9, 1.0, 1.12, -6, 2, 14, on: input)
        case .mono: out = matrix(1.12, 1.12, 1.12, -12, -12, -12, on: saturate(0, input))
        // Lifted blacks, softer whites, a little warmth: an old print.
        case .faded: out = matrix(0.82, 0.8, 0.76, 38, 34, 30, on: saturate(0.6, input))
        case .vivid: out = matrix(1.08, 1.08, 1.08, -10, -10, -10, on: saturate(1.45, input))
        }
        guard let cg = PhotoFilter.ci.createCGImage(out, from: input.extent) else { return image }
        return UIImage(cgImage: cg)
    }
}

/// The frame's shape, as its height on the 1080-wide drawing.
enum VideoShape: String, CaseIterable, Identifiable {
    case tall, portrait, square

    var id: String { rawValue }

    var h: CGFloat {
        switch self {
        case .tall: return 1920
        case .portrait: return 1350
        case .square: return 1080
        }
    }

    var name: String {
        switch self {
        case .tall: return String(localized: "Tall")
        case .portrait: return String(localized: "Feed")
        case .square: return String(localized: "Square")
        }
    }

    var use: String {
        switch self {
        case .tall: return String(localized: "Status, Reels, TikTok, Shorts")
        case .portrait: return String(localized: "Instagram and Facebook posts")
        case .square: return String(localized: "Any feed")
        }
    }

    var ratio: String {
        switch self {
        case .tall: return "9:16"
        case .portrait: return "4:5"
        case .square: return "1:1"
        }
    }
}

/// How much of the song a video covers: the lines picked, or a set length from the first.
/// How long the video runs; `custom` is the part the person marked on the song
/// (`ClipEdits.from`–`ClipEdits.to`).
enum ClipLength: Int, CaseIterable, Identifiable {
    case picked = 0, s15 = 15, s30 = 30, s60 = 60, custom = -1

    var id: Int { rawValue }
    var seconds: Double { Double(max(rawValue, 0)) }
}

/// Stands for "the colour from the song's cover" in `TextLook.highlight`.
let lyricAutoColor: UInt32 = 0

/// Everything about how Your style looks. The same look always makes the same video.
struct TextLook: Equatable {
    var style: LyricTextStyle = .karaoke
    var font: LyricFont = .auto
    var color: UInt32 = 0xFFFFFF
    var highlight: UInt32 = lyricAutoColor
    var effect: TextEffect = .none
    var pace: TextPace = .normal
    var place = TextPlace()
    var filter: PhotoFilter = .none
    var vignette = false
    var grain = false
    var shape: VideoShape = .tall

    /// All of it, for the video's name and for keeping it between videos.
    func encode() -> String {
        ["1", style.rawValue, font.rawValue, String(color, radix: 16), String(highlight, radix: 16),
         effect.rawValue, pace.rawValue, String(format: "%.3f", place.x), String(format: "%.3f", place.y),
         String(format: "%.2f", place.scale), filter.rawValue, vignette ? "1" : "0", grain ? "1" : "0",
         shape.rawValue].joined(separator: ";")
    }

    /// What the scene bakes in: all but where the words sit, which the preview moves live.
    var bakedKey: String {
        var c = self
        c.place = TextPlace(scale: place.scale)
        return c.encode()
    }

    static func decode(_ s: String?) -> TextLook? {
        guard let p = s?.split(separator: ";", omittingEmptySubsequences: false).map(String.init),
              p.count >= 14, p[0] == "1",
              let style = LyricTextStyle(rawValue: p[1]), let font = LyricFont(rawValue: p[2]),
              let color = UInt32(p[3], radix: 16), let highlight = UInt32(p[4], radix: 16),
              let effect = TextEffect(rawValue: p[5]), let pace = TextPace(rawValue: p[6]),
              let x = Double(p[7]), let y = Double(p[8]), let scale = Double(p[9]),
              let filter = PhotoFilter(rawValue: p[10]), let shape = VideoShape(rawValue: p[13])
        else { return nil }
        return TextLook(style: style, font: font, color: color, highlight: highlight, effect: effect, pace: pace,
                        place: TextPlace(x: min(max(x, 0), 1), y: min(max(y, 0), 1),
                                         scale: min(max(scale, TextPlace.minScale), TextPlace.maxScale)),
                        filter: filter, vignette: p[11] == "1", grain: p[12] == "1", shape: shape)
    }

    /// The style kept from the last video made, and the look it was made in.
    private static let styleKey = "lyricVideoStyle"
    private static let lookKey = "lyricVideoLook"
    private static let simpleKey = "lyricVideoSimple"
    private static let photoPlaceKey = "lyricVideoPhotoPlace"

    /// Where Photos' words were last put, and how big.
    static var keptPhotoPlace: TextPlace? { TextPlace.decode(UserDefaults.standard.string(forKey: photoPlaceKey)) }

    /// The words' style, place and size, kept as they change so the next video starts from them,
    /// whether or not this one was made.
    static func keepStyle(_ text: TextLook, simple: LyricTextStyle, photoPlace: TextPlace) {
        UserDefaults.standard.set(text.encode(), forKey: styleKey)
        UserDefaults.standard.set(simple.rawValue, forKey: simpleKey)
        UserDefaults.standard.set(photoPlace.encode(), forKey: photoPlaceKey)
    }

    /// The text animation Photos was last made with.
    static var keptSimple: LyricTextStyle? {
        UserDefaults.standard.string(forKey: simpleKey).flatMap(LyricTextStyle.init(rawValue:))
            .flatMap { LyricTextStyle.simple.contains($0) ? $0 : nil }
    }

    static var kept: TextLook? { decode(UserDefaults.standard.string(forKey: styleKey)) }
    static var keptLook: LyricVideoLook? {
        UserDefaults.standard.string(forKey: lookKey).flatMap(LyricVideoLook.init(rawValue:))
    }

    static func keep(_ look: LyricVideoLook, _ text: TextLook, simple: LyricTextStyle) {
        UserDefaults.standard.set(look.rawValue, forKey: lookKey)
        if look == .custom { UserDefaults.standard.set(text.encode(), forKey: styleKey) }
        if look == .photos { UserDefaults.standard.set(simple.rawValue, forKey: simpleKey) }
    }

    /// Photos' words: plain white with a soft shadow so they read on any picture, in the middle,
    /// a little smaller than Your style's; the photo filter, dark edges and grain are shared
    /// with it. The sung words light up in Your style's highlight when one was picked, else
    /// Blazify's amber: the cover's own colour (the automatic choice) vanished on photos of the
    /// same colour.
    static func photo(_ style: LyricTextStyle, _ base: TextLook, place: TextPlace = TextPlace.photoStart) -> TextLook {
        var t = TextLook()
        t.style = style
        t.highlight = base.highlight != lyricAutoColor ? base.highlight : 0xFFA726
        t.effect = .shadow
        t.place = place
        t.filter = base.filter
        t.vignette = base.vignette
        t.grain = base.grain
        return t
    }
}

extension LyricTextStyle {
    /// The few plain text animations Photos offers.
    static let simple: [LyricTextStyle] = [.karaoke, .blur, .rise, .typewriter]
}

/// Changes to the song's side of the video, for every look: how long it runs, the lyrics moved
/// earlier or later against the sound, and lines whose words were fixed (by the lyric's index).
struct ClipEdits: Equatable {
    var length: ClipLength = .picked
    /// Seconds; positive brings the words earlier.
    var shift: Double = 0
    var texts: [Int: String] = [:]
    /// Seconds into the song: the part the person marked, when Length is Choose part.
    var from: Double = 0
    var to: Double = 0

    /// The part of the song the person marked, when they chose one.
    var range: (from: Double, to: Double)? {
        length == .custom && to > from ? (from, to) : nil
    }

    static let shiftStep = 0.1
    static let shiftMax = 1.5
    static let rangeMin = 5.0
    static let rangeMax = 60.0
}

extension UIColor {
    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: alpha)
    }

    var rgb: UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ v: CGFloat) -> UInt32 { UInt32(min(max(v, 0), 1) * 255) }
        return c(r) << 16 | c(g) << 8 | c(b)
    }
}

enum LyricColours {
    /// True for colours light enough that dark goes around them.
    static func isLight(_ rgb: UInt32) -> Bool {
        let r = Double((rgb >> 16) & 0xFF) / 255, g = Double((rgb >> 8) & 0xFF) / 255, b = Double(rgb & 0xFF) / 255
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.6
    }

    private static func near(_ a: UInt32, _ b: UInt32) -> Bool {
        let dr = Int((a >> 16) & 0xFF) - Int((b >> 16) & 0xFF)
        let dg = Int((a >> 8) & 0xFF) - Int((b >> 8) & 0xFF)
        let db = Int(a & 0xFF) - Int(b & 0xFF)
        return dr * dr + dg * dg + db * db < 60 * 60
    }

    /// A few colours that suit the pictures: the lively and soft colours of each photo (or the
    /// cover), with near repeats dropped, the most common first.
    static func swatches(_ pictures: [UIImage], limit: Int = 6) -> [UInt32] {
        var counts: [UInt32: Int] = [:]
        let side = 24
        for picture in pictures.prefix(10) {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
                picture.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
            }
            guard let cg = small.cgImage, let data = cg.dataProvider?.data,
                  let bytes = CFDataGetBytePtr(data) else { continue }
            let step = cg.bitsPerPixel / 8
            let first = cg.bitmapInfo.contains(.byteOrder32Little)
            for y in 0..<cg.height {
                for x in 0..<cg.width {
                    let o = y * cg.bytesPerRow + x * step
                    let r = first ? bytes[o + 2] : bytes[o], g = bytes[o + 1], b = first ? bytes[o] : bytes[o + 2]
                    let c = UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
                    var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
                    c.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
                    guard s > 0.18, v > 0.2 else { continue }
                    // Buckets of hue, saturation and brightness, so a colour and its shades count together.
                    let bucket = UIColor(hue: (h * 18).rounded() / 18, saturation: max((s * 4).rounded() / 4, 0.35),
                                         brightness: max((v * 4).rounded() / 4, 0.45), alpha: 1).rgb
                    counts[bucket, default: 0] += 1
                }
            }
        }
        var out: [UInt32] = []
        for (c, _) in counts.sorted(by: { $0.value > $1.value }) {
            if !out.contains(where: { near($0, c) }), !near(c, 0xFFFFFF), !near(c, 0) { out.append(c) }
            if out.count >= limit { break }
        }
        return out
    }
}
