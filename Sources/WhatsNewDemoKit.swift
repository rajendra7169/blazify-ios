import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Shared pieces for the What's new demos. Each demo is drawn on a 280 × 132 design box, scaled
/// to fit its card, from one clock that runs 0 to 1 over the loop. Everything is drawn in a
/// Canvas, so a looping demo redraws without rebuilding any views. The same demos as Android's.

enum DemoBox {
    static let width: CGFloat = 280
    static let height: CGFloat = 132
}

// MARK: Timing

/// How far `t` is from `from` to `to`, held between 0 and 1.
func demoSeg(_ t: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
    min(1, max(0, (t - from) / (to - from)))
}

func demoEase(_ x: CGFloat) -> CGFloat {
    x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
}

func demoEaseOut(_ x: CGFloat) -> CGFloat { 1 - pow(1 - x, 3) }

/// Goes a little past 1 and settles back, for things that pop into place.
func demoOvershoot(_ x: CGFloat) -> CGFloat {
    let c: CGFloat = 1.70158
    let y = x - 1
    return 1 + (c + 1) * y * y * y + c * y * y
}

func demoMix(_ from: CGFloat, _ to: CGFloat, _ x: CGFloat) -> CGFloat { from + (to - from) * x }

/// 0 at both ends and 1 in the middle: a press that goes down and comes back up.
func demoPress(_ x: CGFloat) -> CGFloat { sin(.pi * x) }

// MARK: Colours

/// The demo's colours, all from the theme, so light, dark, pure black and album colours work.
struct DemoColors {
    let accent: Color
    let onAccent: Color
    let panel: Color
    let control: Color
    let onControl: Color
    let ink: Color
    let inkSoft: Color
    /// Raised surfaces: search bars, the mini player, sheets.
    let raised: Color
    let line: Color
    let artStart: Color
    let artEnd: Color
    /// Cover shades for the sample songs, so each song looks like its own album.
    let covers: [(Color, Color)]
    let dark: Bool

    init(_ palette: Palette) {
        let second = palette.accent.demoHueShifted(-28)
        let third = palette.accent.demoHueShifted(40)
        accent = palette.accent
        onAccent = palette.onAccent
        panel = palette.surface
        control = palette.accent.mixed(with: palette.surface, palette.dark ? 0.72 : 0.80)
        onControl = palette.onSurface
        ink = palette.onSurface
        inkSoft = palette.onSurfaceVariant
        raised = palette.surfaceHigh
        line = palette.onSurfaceVariant.opacity(0.35)
        artStart = palette.accent
        artEnd = third
        covers = [
            (palette.accent, third),
            (third, second),
            (second, palette.accent),
            (palette.accent.mixed(with: .white, 0.35), third),
            (third.mixed(with: .white, 0.3), palette.accent),
            (second.mixed(with: palette.surface, 0.3), second),
        ]
        dark = palette.dark
    }
}

extension Color {
    /// This colour with its hue turned by `degrees`, for the demos' second and third shades.
    func demoHueShifted(_ degrees: Double) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        var hue = Double(h) + degrees / 360
        hue -= floor(hue)
        return Color(hue: hue, saturation: Double(s), brightness: Double(b), opacity: Double(a))
    }

    /// The same colour, `amount` as opaque, never below nothing or above whole.
    func wnFade(_ amount: CGFloat) -> Color { opacity(Double(min(1, max(0, amount)))) }
}

// MARK: The clock

/// A demo that loops every `loop` seconds while `playing`, and otherwise holds its still frame at
/// `stillAt`: the moment that explains the feature, with the finger on the control. With Reduce
/// Motion on it always holds still.
struct DemoCanvas: View {
    let loop: Double
    let stillAt: CGFloat
    let playing: Bool
    /// Draws one frame. The context is already scaled to the design box (or whatever box the
    /// caller asked for), so everything is in design units.
    let draw: (inout GraphicsContext, CGFloat, DemoColors) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    /// True once the demo has told its story and settled on its key moment.
    @State private var held = false

    /// How many times a demo plays its whole story before it settles on its key moment.
    private static let plays = 2

    var box = CGSize(width: DemoBox.width, height: DemoBox.height)

    var body: some View {
        let colors = DemoColors(palette)
        let moving = playing && !reduceMotion && !held
        Group {
            if moving {
                TimelineView(.animation) { timeline in
                    let elapsed = timeline.date.timeIntervalSince(start)
                    let t = CGFloat(elapsed.truncatingRemainder(dividingBy: loop) / loop)
                    canvas(t, colors)
                }
            } else {
                canvas(stillAt, colors)
            }
        }
        // Each time a demo comes into view it starts from the beginning of its story. It tells it
        // twice, then once more up to its key moment and holds there, so a card left on screen
        // stops drawing frames. Swiping or scrolling back restarts it.
        .task(id: playing) {
            start = Date()
            held = false
            guard playing else { return }
            let story = loop * (Double(Self.plays) + Double(stillAt))
            try? await Task.sleep(nanoseconds: UInt64(story * 1_000_000_000))
            if !Task.isCancelled { held = true }
        }
        .accessibilityHidden(true)
    }

    private func canvas(_ t: CGFloat, _ colors: DemoColors) -> some View {
        Canvas { ctx, size in
            let u = min(size.width / box.width, size.height / box.height)
            ctx.translateBy(x: (size.width - box.width * u) / 2, y: (size.height - box.height * u) / 2)
            ctx.scaleBy(x: u, y: u)
            draw(&ctx, t, colors)
        }
    }
}

// MARK: Drawing, in design units

/// Made-up songs for the demos. Example content, not app text, so they are not translated.
struct DemoSong {
    let title: String
    let artist: String
}

let demoSongs: [DemoSong] = [
    DemoSong(title: "Lantern Season", artist: "Mira Vale"),
    DemoSong(title: "Paper Skylines", artist: "The Low Tides"),
    DemoSong(title: "Monsoon Postcards", artist: "Aarav Sen"),
    DemoSong(title: "Neon Riverside", artist: "Kite & Co"),
    DemoSong(title: "Late Bus Home", artist: "Juniper Ave"),
    DemoSong(title: "Echo Valley", artist: "Sherpa Sound"),
]

/// The app's own words for a demo, in the app's language.
func demoText(_ key: String) -> String { NSLocalizedString(key, comment: "") }

extension GraphicsContext {
    /// A rounded bar or box; round-ended unless `radius` says otherwise.
    func wnPill(_ color: Color, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat? = nil) {
        guard w > 0, h > 0 else { return }
        let r = radius ?? h / 2
        fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(color))
    }

    func wnCircle(_ color: Color, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
        guard r > 0 else { return }
        fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(color))
    }

    func wnRing(_ color: Color, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, width: CGFloat) {
        guard r > 0 else { return }
        stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
               with: .color(color), lineWidth: width)
    }

    /// An arc from the top, clockwise, `sweep` degrees round.
    func wnArc(_ color: Color, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, start: Double = -90, sweep: Double, width: CGFloat) {
        guard sweep > 0 else { return }
        var path = Path()
        path.addArc(center: CGPoint(x: cx, y: cy), radius: r,
                    startAngle: .degrees(start), endAngle: .degrees(start + sweep), clockwise: false)
        stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    /// A stand-in album cover in one of the theme's shades, with a faint note on it.
    func wnCover(_ c: DemoColors, _ index: Int, note: Bool = true, _ x: CGFloat, _ y: CGFloat,
               _ side: CGFloat, radius: CGFloat, alpha: CGFloat = 1) {
        guard alpha > 0 else { return }
        let (from, to) = c.covers[index % c.covers.count]
        var layer = self
        layer.opacity = Double(min(1, alpha))
        layer.fill(Path(roundedRect: CGRect(x: x, y: y, width: side, height: side), cornerRadius: radius),
                   with: .linearGradient(Gradient(colors: [from, to]),
                                         startPoint: CGPoint(x: x, y: y),
                                         endPoint: CGPoint(x: x + side, y: y + side)))
        if note, side >= 20 {
            layer.wnIcon("music.note", x + side / 2, y + side / 2, side * 0.45, Color.white.opacity(0.55))
        }
    }

    /// The album-coloured block a demo uses for a picture.
    func wnArt(_ c: DemoColors, _ x: CGFloat, _ y: CGFloat, _ side: CGFloat, radius: CGFloat) {
        fill(Path(roundedRect: CGRect(x: x, y: y, width: side, height: side), cornerRadius: radius),
             with: .linearGradient(Gradient(colors: [c.artStart, c.artEnd]),
                                   startPoint: CGPoint(x: x, y: y),
                                   endPoint: CGPoint(x: x + side, y: y + side)))
    }

    /// One of the app's own icons (an SF Symbol), fitted into a `side` square centred on (cx, cy).
    func wnIcon(_ name: String, _ cx: CGFloat, _ cy: CGFloat, _ side: CGFloat, _ tint: Color) {
        guard side > 0 else { return }
        var image = resolve(Image(systemName: name))
        image.shading = .color(tint)
        let s = image.size
        guard s.width > 0, s.height > 0 else { return }
        let k = side / max(s.width, s.height)
        let w = s.width * k, h = s.height * k
        draw(image, in: CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h))
    }

    /// A picture from the app's bundle, as it is.
    func wnPicture(_ name: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        draw(Image(bundleImage: name).resizable(), in: CGRect(x: x, y: y, width: w, height: h))
    }

    private func label(_ string: String, _ size: CGFloat, _ color: Color, bold: Bool) -> Text {
        Text(verbatim: string)
            .font(.system(size: size, weight: bold ? .semibold : .regular))
            .foregroundColor(color)
    }

    /// `string` cut with an ellipsis so one line of it fits `maxWidth`.
    private func wnFitted(_ string: String, _ size: CGFloat, bold: Bool, maxWidth: CGFloat) -> String {
        if wnTextWidth(string, size, bold: bold) <= maxWidth { return string }
        let chars = Array(string)
        var lo = 0, hi = chars.count
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if wnTextWidth(String(chars[0 ..< mid]) + "…", size, bold: bold) <= maxWidth { lo = mid } else { hi = mid - 1 }
        }
        return String(chars[0 ..< lo]).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Text (`lines` lines at most) with its top-left at (x, y), cut with an ellipsis past `maxWidth`.
    func wnText(_ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: Color,
              bold: Bool = false, maxWidth: CGFloat = 200, lines: Int = 1) {
        guard !string.isEmpty else { return }
        if lines <= 1 {
            let resolved = resolve(label(wnFitted(string, size, bold: bold, maxWidth: maxWidth), size, color, bold: bold))
            draw(resolved, at: CGPoint(x: x, y: y), anchor: .topLeading)
        } else {
            let resolved = resolve(label(string, size, color, bold: bold))
            draw(resolved, in: CGRect(x: x, y: y, width: maxWidth, height: size * 1.3 * CGFloat(lines)))
        }
    }

    /// How wide `string` is, in design units.
    func wnTextWidth(_ string: String, _ size: CGFloat, bold: Bool = false) -> CGFloat {
        guard !string.isEmpty else { return 0 }
        let resolved = resolve(label(string, size, .white, bold: bold))
        return resolved.measure(in: CGSize(width: 1000, height: size * 2)).width
    }

    /// Short text centred on (cx, cy).
    func wnCentredText(_ string: String, _ cx: CGFloat, _ cy: CGFloat, _ size: CGFloat, _ color: Color,
                     bold: Bool = true) {
        guard !string.isEmpty else { return }
        let resolved = resolve(Text(verbatim: string)
            .font(.system(size: size, weight: bold ? .bold : .regular))
            .foregroundColor(color))
        draw(resolved, at: CGPoint(x: cx, y: cy), anchor: .center)
    }

    /// A song's title above its artist, as in the app's lists.
    func wnSongLines(_ c: DemoColors, _ song: DemoSong, _ x: CGFloat, _ y: CGFloat, titleSize: CGFloat = 11,
                   maxWidth: CGFloat = 140, alpha: CGFloat = 1, titleColor: Color? = nil) {
        wnText(song.title, x, y, titleSize, (titleColor ?? c.ink).wnFade(alpha), bold: true, maxWidth: maxWidth)
        wnText(song.artist, x, y + titleSize * 1.4, titleSize * 0.85, c.inkSoft.wnFade(alpha), maxWidth: maxWidth)
    }

    /// The three moving bars that mark the song that is playing.
    func wnPlayingBars(_ c: DemoColors, _ x: CGFloat, _ y: CGFloat, _ t: CGFloat, alpha: CGFloat = 1) {
        for k in 0 ..< 3 {
            let phase: CGFloat = t * 2 * CGFloat.pi * 6 + CGFloat(k) * 1.3
            let h: CGFloat = 4 + 8 * abs(sin(phase))
            wnPill(c.accent.wnFade(alpha), x + CGFloat(k) * 4.5, y + 12 - h, 2.8, h, radius: 1.4)
        }
    }

    /// A round account picture with the first letter of the name.
    func wnAvatar(_ letter: String, _ cx: CGFloat, _ cy: CGFloat, _ radius: CGFloat, _ background: Color, _ foreground: Color) {
        guard radius > 0 else { return }
        wnCircle(background, cx, cy, radius)
        wnCentredText(letter, cx, cy, radius * 0.95, foreground)
    }

    /// The finger: a soft dot that shrinks a little when it presses, and a ring that spreads from
    /// it on a tap. `tap` runs 0 to 1 over one press.
    func wnFinger(_ c: DemoColors, _ cx: CGFloat, _ cy: CGFloat, visible: CGFloat, tap: CGFloat, size: CGFloat = 13) {
        guard visible > 0 else { return }
        if tap > 0, tap < 1 {
            wnRing(c.accent.wnFade(0.8 * (1 - tap) * visible), cx, cy, size * (1 + 1.7 * tap), width: 2)
        }
        let r = size * (1 - 0.18 * demoPress(tap))
        wnCircle(c.ink.wnFade(0.2 * visible), cx, cy, r)
        wnRing(c.ink.wnFade(0.45 * visible), cx, cy, r, width: 1.5)
    }

    /// Draws `block` at `alpha` as one layer, so a whole screen fades in or out.
    func wnFaded(_ alpha: CGFloat, _ block: (inout GraphicsContext) -> Void) {
        guard alpha > 0 else { return }
        var outer = self
        outer.opacity = Double(min(1, alpha))
        outer.drawLayer { layer in block(&layer) }
    }
}
