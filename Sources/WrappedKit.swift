import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Wrapped's colours. Dark is black with white type, the way people who use dark mode want it;
/// light is near-white with near-black type. Amber is only an accent: the year, a stripe, a
/// button, a ring.
struct WrappedPalette: Equatable {
    let dark: Bool
    let background: Color
    let text: Color
    let soft: Color
    let faint: Color
    let card: Color
    let accent: Color
    let onAccent: Color

    static let darkPalette = WrappedPalette(
        dark: true, background: .black, text: .white, soft: Color.white.opacity(0.62),
        faint: Color.white.opacity(0.08), card: Color(hex: 0x141414), accent: Color(hex: 0xFFA726),
        onAccent: Color(hex: 0x1A0E00))

    static let lightPalette = WrappedPalette(
        dark: false, background: Color(hex: 0xFAFAFA), text: Color(hex: 0x121212),
        soft: Color(hex: 0x121212).opacity(0.62), faint: Color.black.opacity(0.06),
        card: Color(hex: 0xEFEFEF), accent: Color(hex: 0xEF6C00), onAccent: .white)

    static func of(dark: Bool) -> WrappedPalette { dark ? darkPalette : lightPalette }
}

private struct WrappedPaletteKey: EnvironmentKey {
    static let defaultValue = WrappedPalette.darkPalette
}

extension EnvironmentValues {
    var wrappedPalette: WrappedPalette {
        get { self[WrappedPaletteKey.self] }
        set { self[WrappedPaletteKey.self] = newValue }
    }
}

/// The scoreboard face for every big number: condensed, bold and leaning.
enum WrappedSport {
    static func font(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold).width(.condensed).italic()
    }

    static func uiFont(_ size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .bold, width: .condensed)
        guard let italic = base.fontDescriptor.withSymbolicTraits(.traitItalic) else { return base }
        return UIFont(descriptor: italic, size: size)
    }
}

/// Every Wrapped page stands on this: the plain background with Blaze flames and notes drifting up.
struct WrappedPage<Content: View>: View {
    var particles = 14
    @ViewBuilder var content: () -> Content
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        ZStack {
            palette.background
            WrappedParticles(count: particles)
            content()
        }
    }
}

/// Small Blaze flames and music notes floating up, tilting as they go. Mostly in the text colour at
/// a whisper, a few in amber. One clock drives them all, drawn in a single canvas.
struct WrappedParticles: View {
    let count: Int
    @Environment(\.wrappedPalette) private var palette

    private struct Particle {
        let x, y, size, speed, wobble, phase, alpha: Double
        let flame, warm: Bool
    }

    private static var cache: [Int: [Particle]] = [:]

    private static func particles(_ count: Int) -> [Particle] {
        if let hit = cache[count] { return hit }
        var random = SeededRandom(seed: UInt64(count * 17 + 3))
        let made = (0..<count).map { _ in
            Particle(x: 0.06 + random.next() * 0.88, y: random.next(), size: 12 + random.next() * 14,
                     speed: 0.012 + random.next() * 0.022, wobble: 0.3 + random.next() * 0.5,
                     phase: random.next() * 6.28, alpha: 0.10 + random.next() * 0.10,
                     flame: random.next() < 0.4, warm: random.next() < 0.3)
        }
        cache[count] = made
        return made
    }

    var body: some View {
        let strength = palette.dark ? 1.0 : 0.75
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 600)
            Canvas { ctx, size in
                var flame = ctx.resolve(Image(bundleImage: "blaze_logo_white").renderingMode(.template))
                var note = ctx.resolve(Image(systemName: "music.note"))
                for p in Self.particles(count) {
                    let y = ((p.y - t * p.speed).truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
                    let x = p.x + sin(t * p.wobble + p.phase) * 0.02
                    // Fade in at the bottom edge and out at the top, so nothing pops.
                    let edge = min(max(min(y / 0.12, (1 - y) / 0.12, 1), 0), 1)
                    var c = ctx
                    c.translateBy(x: x * size.width, y: y * size.height)
                    c.rotate(by: .degrees(sin(t * p.wobble * 0.8 + p.phase) * 16))
                    c.opacity = min(p.alpha * (p.warm ? 1.7 : 1) * edge * strength, 1)
                    let rect = CGRect(x: -p.size / 2, y: -p.size / 2, width: p.size, height: p.size)
                    let tint = p.warm ? palette.accent : palette.text
                    if p.flame {
                        flame.shading = .color(tint)
                        c.draw(flame, in: rect)
                    } else {
                        note.shading = .color(tint)
                        c.draw(note, in: rect)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The same particles on every visit, so a page never reshuffles them.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double((state >> 11) & ((1 << 53) - 1)) / Double(1 << 53)
    }
}

/// Fades and lifts a piece in after a delay, once its page is shown, and keeps it there.
private struct WrappedReveal: ViewModifier {
    let visible: Bool
    let delay: Double
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on ? 0 : 26)
            .onAppear { if visible { show() } }
            .onChange(of: visible) { _, now in if now { show() } }
    }

    private func show() {
        guard !on else { return }
        withAnimation(.timingCurve(0.2, 0.9, 0.2, 1, duration: 0.64).delay(delay)) { on = true }
    }
}

extension View {
    /// Fades and lifts this in `ms` milliseconds after `visible` first turns true.
    func wrappedReveal(_ visible: Bool, _ ms: Int) -> some View {
        modifier(WrappedReveal(visible: visible, delay: Double(ms) / 1000))
    }
}

/// The line above a number or a reveal.
struct WrappedHeadline: View {
    let text: String
    @Environment(\.wrappedPalette) private var palette
    var body: some View {
        Text(text)
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(palette.text)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .padding(.horizontal, 28)
    }
}

struct WrappedSubline: View {
    let text: String
    @Environment(\.wrappedPalette) private var palette
    var body: some View {
        Text(text)
            .font(.system(size: 17))
            .foregroundStyle(palette.soft)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .padding(.horizontal, 28)
    }
}

/// How a scoreboard number is laid out: one cell per character, each digit as wide as the widest
/// of its own script's ten digits so the drums never shift sideways.
struct WrappedScoreLayout: Equatable {
    struct Cell: Equatable {
        let x: CGFloat
        let width: CGFloat
        /// The digit's value, or -1 for a separator.
        let digit: Int
        /// For a digit, its script's ten digits 0…9; otherwise the one character.
        let glyphs: [String]
    }

    let cells: [Cell]
    let width: CGFloat
    let height: CGFloat
    let fontSize: CGFloat

    static func make(_ text: String, maxSize: CGFloat, width maxWidth: CGFloat) -> WrappedScoreLayout {
        func build(_ size: CGFloat) -> WrappedScoreLayout {
            let font = WrappedSport.uiFont(size)
            func measure(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
            var x: CGFloat = 0
            var cells: [Cell] = []
            for ch in text {
                if let value = ch.wholeNumberValue, value >= 0, value <= 9, let scalar = ch.unicodeScalars.first,
                   let zero = Unicode.Scalar(scalar.value - UInt32(value)) {
                    let glyphs = (0...9).compactMap { Unicode.Scalar(zero.value + UInt32($0)).map { String(Character($0)) } }
                    let w = glyphs.map(measure).max() ?? 0
                    cells.append(Cell(x: x, width: w, digit: value, glyphs: glyphs))
                    x += w
                } else {
                    let w = measure(String(ch))
                    cells.append(Cell(x: x, width: w, digit: -1, glyphs: [String(ch)]))
                    x += w
                }
            }
            return WrappedScoreLayout(cells: cells, width: x, height: font.lineHeight, fontSize: size)
        }
        var size = maxSize
        var layout = build(size)
        while layout.width > maxWidth * 0.94, size > 28 {
            size *= 0.92
            layout = build(size)
        }
        return layout
    }
}

/// A big number that rolls in like a stadium scoreboard: every digit spins on its own drum, the
/// right ones faster, and they settle left to right. On landing it punches once and an amber speed
/// stripe slides in under it. Works in any script's digits.
struct WrappedScoreNumber: View {
    let text: String
    let play: Bool
    var maxSize: CGFloat = 128
    var color: Color?
    var stripe = true
    var duration: Double = 2.1
    @Environment(\.wrappedPalette) private var palette
    @State private var roll: Double = 0
    @State private var land: Double = 0

    var body: some View {
        let layout = WrappedScoreLayout.make(text, maxSize: maxSize, width: UIScreen.main.bounds.width - 48)
        let overhang = layout.height * 0.12
        WrappedScoreCanvas(roll: roll, land: land, layout: layout, color: color ?? palette.text,
                           accent: palette.accent, stripe: stripe)
            .frame(width: layout.width + overhang * 2, height: layout.height + 2 + 7)
            .frame(maxWidth: .infinity)
            .onAppear { start() }
            .onChange(of: play) { _, _ in start() }
            .onChange(of: text) { _, _ in
                roll = 0
                land = 0
                start()
            }
    }

    private func start() {
        guard play, roll < 1 else { return }
        withAnimation(.linear(duration: duration)) {
            roll = 1
        } completion: {
            withAnimation(.interpolatingSpring(stiffness: 420, damping: 2 * 0.42 * sqrt(420))) { land = 1 }
        }
    }
}

/// The drawing of a scoreboard number, handed every in-between value of the roll and the landing.
struct WrappedScoreCanvas: View, Animatable {
    var roll: Double
    var land: Double
    let layout: WrappedScoreLayout
    let color: Color
    let accent: Color
    let stripe: Bool

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(roll, land) }
        set {
            roll = newValue.first
            land = newValue.second
        }
    }

    /// Fast start, long soft settle.
    static func settle(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return 1 - pow(1 - t, 4)
    }

    var body: some View {
        let punch = sin(Double.pi * min(max(land, 0), 1)) * 0.07
        Canvas { ctx, _ in
            let h = layout.height
            let overhang = h * 0.12
            let font = WrappedSport.font(layout.fontSize)
            let digits = layout.cells.filter { $0.digit >= 0 }.count
            var k = 0
            for cell in layout.cells {
                let left = overhang + cell.x
                if cell.digit < 0 {
                    var c = ctx
                    c.opacity = min(max(roll, 0), 1)
                    c.draw(Text(verbatim: cell.glyphs[0]).font(font).foregroundStyle(color),
                           at: CGPoint(x: left + cell.width / 2, y: h / 2), anchor: .center)
                    continue
                }
                // Digits settle left to right: the first lands at 72 % of the roll, the last at 100 %.
                let end = digits > 1 ? 0.72 + 0.28 * Double(k) / Double(digits - 1) : 1
                let local = Self.settle(roll / end)
                let travel = 10 * Double(2 + k) + Double(cell.digit)
                let pos = local * travel
                let whole = Int(pos.rounded(.down))
                let frac = pos - Double(whole)
                var c = ctx
                c.clip(to: Path(CGRect(x: left - overhang, y: 0, width: cell.width + overhang * 2, height: h)))
                // The leaving digit fades as the arriving one firms up, so a spinning drum reads as a
                // soft blur instead of sliced glyphs.
                var a = c
                a.opacity = 1 - frac
                a.draw(Text(verbatim: cell.glyphs[whole % 10]).font(font).foregroundStyle(color),
                       at: CGPoint(x: left + cell.width / 2, y: h / 2 - frac * h * 0.6), anchor: .center)
                if frac > 0.001 {
                    var b = c
                    b.opacity = frac
                    b.draw(Text(verbatim: cell.glyphs[(whole + 1) % 10]).font(font).foregroundStyle(color),
                           at: CGPoint(x: left + cell.width / 2, y: h / 2 + (1 - frac) * h * 0.6), anchor: .center)
                }
                k += 1
            }
            if stripe {
                let grow = min(max(land, 0), 1)
                if grow > 0 {
                    let top = h + 2
                    let stripeHeight: CGFloat = 7
                    let slant = stripeHeight * 1.1
                    func bar(_ from: CGFloat, _ width: CGFloat, _ alpha: Double) {
                        var path = Path()
                        path.move(to: CGPoint(x: from + slant, y: top))
                        path.addLine(to: CGPoint(x: from + slant + width, y: top))
                        path.addLine(to: CGPoint(x: from + width, y: top + stripeHeight))
                        path.addLine(to: CGPoint(x: from, y: top + stripeHeight))
                        path.closeSubpath()
                        ctx.fill(path, with: .color(accent.opacity(alpha)))
                    }
                    let full = layout.width
                    let start = overhang + (full - full * 0.62) / 2
                    bar(start, full * 0.42 * grow, 1)
                    bar(start + full * 0.42 + stripeHeight * 1.4, full * 0.12 * grow, 0.55)
                    bar(start + full * 0.54 + stripeHeight * 2.8, full * 0.05 * grow, 0.3)
                }
            }
        }
        .scaleEffect(1 + punch)
    }
}

/// Artwork with a quiet tile underneath, so a missing or failed picture still looks deliberate. No
/// ring on small pictures; `ring` draws a thin amber one on the big ones.
struct WrappedArt: View {
    let url: URL?
    let size: CGFloat
    let circle: Bool
    var ring: CGFloat = 0
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        let inset = ring > 0 ? ring + 4 : 0
        let inner = size - inset * 2
        ZStack {
            palette.card
            Image(systemName: circle ? "person.fill" : "music.note")
                .font(.system(size: inner * 0.3, weight: .semibold))
                .foregroundStyle(palette.soft)
            if url != nil {
                RemoteImage(url: url, size: inner, logo: false) { Color.clear }
            }
        }
        .frame(width: inner, height: inner)
        .clipShape(circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: inner * 0.08, style: .continuous)))
        .frame(width: size, height: size)
        .overlay {
            if ring > 0 {
                if circle {
                    Circle().strokeBorder(palette.accent, lineWidth: ring)
                } else {
                    RoundedRectangle(cornerRadius: size * 0.08, style: .continuous).strokeBorder(palette.accent, lineWidth: ring)
                }
            }
        }
    }
}

/// Thin amber rings breathing out from behind a circle, like sound leaving a speaker.
struct WrappedSoundRings: View {
    let baseRadius: CGFloat
    var period: Double = 2.4
    var strength: Double = 1
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                for k in 0..<3 {
                    let p = (t + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                    let r = baseRadius * (1 + p * 0.85)
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                               with: .color(palette.accent.opacity(0.30 * (1 - p) * strength)),
                               lineWidth: 0.6 + 1.4 * (1 - p))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The hero picture of a "your top …" page. A song or an album slides a CD out from behind its
/// cover, spinning; an artist's photo gets sound rings.
struct WrappedHeroArt: View {
    let url: URL?
    let size: CGFloat
    let circle: Bool
    let play: Bool
    @Environment(\.wrappedPalette) private var palette
    @State private var out: Double = 0

    var body: some View {
        Group {
            if circle {
                ZStack {
                    WrappedSoundRings(baseRadius: size / 2, period: 2.4, strength: min(max(out, 0), 1))
                    WrappedArt(url: url, size: size, circle: true, ring: 2)
                }
                .frame(width: size * 1.5, height: size * 1.5)
            } else {
                let disc = size * 0.92
                let slide = size * 0.48
                ZStack(alignment: .leading) {
                    // The silver face and its rainbow and light reflections stay still, as on a real
                    // disc under a lamp; only the printing on the hub turns.
                    ZStack {
                        WrappedCompactDisc(palette: palette)
                        TimelineView(.animation) { context in
                            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.6) / 3.6
                            WrappedDiscPrint()
                                .rotationEffect(.degrees(turn * 360))
                        }
                    }
                    .frame(width: disc, height: disc)
                    .offset(x: (size - disc) / 2 + slide * out)
                    WrappedArt(url: url, size: size, circle: false)
                        .shadow(color: .black.opacity(palette.dark ? 0 : 0.25), radius: palette.dark ? 0 : 10, y: 4)
                }
                .frame(width: size + slide, height: size, alignment: .leading)
            }
        }
        .onAppear { slideOut() }
        .onChange(of: play) { _, _ in slideOut() }
    }

    private func slideOut() {
        guard play, out == 0 else { return }
        withAnimation(.interpolatingSpring(stiffness: 120, damping: 2 * 0.7 * sqrt(120))) { out = 1 }
    }
}

/// A compact disc, data side up: a silver face with a soft rainbow sheen, fine track rings, the
/// mirror band and clear plastic hub, a see-through centre hole and two fixed glints of light.
struct WrappedCompactDisc: View {
    let palette: WrappedPalette

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
            }
            let silver = Color(hex: 0xD5D9DF)
            // Turned half round so the sweep's seam sits under the cover.
            let half = Angle.degrees(180)
            // The rainbow a disc throws back, twice round and pale, over silver.
            let rainbow = Gradient(colors: [
                silver, Color(hex: 0xBFE4EE), Color(hex: 0xD8CCF2), Color(hex: 0xF1CFE0), Color(hex: 0xF3EBC8), silver,
                Color(hex: 0xBFE4EE), Color(hex: 0xD8CCF2), Color(hex: 0xF1CFE0), Color(hex: 0xF3EBC8), silver,
            ])
            ctx.fill(circle(r), with: .conicGradient(rainbow, center: c, angle: half))
            // Depth: a touch darker towards the rim.
            ctx.fill(circle(r), with: .radialGradient(Gradient(colors: [.clear, .black.opacity(0.16)]),
                                                      center: c, startRadius: 0, endRadius: r))
            // Fine track rings across the data area.
            var t = r * 0.40
            var k = 0
            while t < r * 0.96 {
                ctx.stroke(circle(t), with: .color((k % 2 == 0 ? Color.white : Color.black).opacity(0.05)), lineWidth: 0.6)
                t += r * 0.022
                k += 1
            }
            // Two glints of light opposite each other, the cross every disc shows.
            let glints = Gradient(stops: [
                .init(color: .white.opacity(0), location: 0),
                .init(color: .white.opacity(0), location: 0.36),
                .init(color: .white.opacity(0.6), location: 0.42),
                .init(color: .white.opacity(0), location: 0.47),
                .init(color: .white.opacity(0), location: 0.86),
                .init(color: .white.opacity(0.45), location: 0.92),
                .init(color: .white.opacity(0), location: 0.97),
                .init(color: .white.opacity(0), location: 1),
            ])
            ctx.fill(circle(r), with: .conicGradient(glints, center: c, angle: half))
            // Outer edge.
            ctx.stroke(circle(r - 0.6), with: .color(Color(hex: 0x9AA1AB)), lineWidth: 1.2)
            // Mirror band inside the data area, then the clear plastic hub.
            ctx.fill(circle(r * 0.36), with: .color(Color(hex: 0xE9ECF0)))
            ctx.stroke(circle(r * 0.36), with: .color(Color(hex: 0xB9C0C9)), lineWidth: 1)
            ctx.fill(circle(r * 0.22), with: .color(palette.background.opacity(0.55)))
            ctx.stroke(circle(r * 0.22), with: .color(.white.opacity(0.35)), lineWidth: 1.2)
            ctx.stroke(circle(r * 0.16), with: .color(.white.opacity(0.18)), lineWidth: 1)
            // The hole shows what is behind the disc.
            ctx.fill(circle(r * 0.075), with: .color(palette.background))
            ctx.stroke(circle(r * 0.075), with: .color(.black.opacity(0.18)), lineWidth: 1)
            // In dark mode the bright disc is dimmed a little so it sits in the black page.
            if palette.dark { ctx.fill(circle(r), with: .color(.black.opacity(0.14))) }
        }
    }
}

/// The printing on a disc's hub, the one part that is seen to turn: the flame and moulded marks
/// round the hub, like a disc's matrix ring.
struct WrappedDiscPrint: View {
    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let ink = Color(hex: 0x5E6672)
            var flame = ctx.resolve(Image(bundleImage: "blaze_logo_white").renderingMode(.template))
            flame.shading = .color(ink)
            let g = r * 0.13
            ctx.draw(flame, in: CGRect(x: c.x - g / 2, y: c.y - r * 0.255 - g / 2, width: g, height: g))
            for i in 0..<14 where i % 7 != 0 {
                let a = Double(i) / 14 * 2 * Double.pi + 0.6
                let d = r * 0.27
                let dot = i % 3 == 0 ? r * 0.014 : r * 0.009
                let p = CGPoint(x: c.x + d * cos(a), y: c.y + d * sin(a))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - dot, y: p.y - dot, width: dot * 2, height: dot * 2)),
                         with: .color(ink.opacity(0.55)))
            }
        }
    }
}

/// One row of a top-five list; the first sits on a card.
struct WrappedRankRow: View {
    let rank: Int
    let image: URL?
    let title: String
    let subtitle: String
    let circle: Bool
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        let first = rank == 1
        HStack(spacing: 0) {
            Text("\(rank)")
                .font(WrappedSport.font(first ? 36 : 30))
                .foregroundStyle(first ? palette.accent : palette.soft)
                .frame(width: 40)
            Spacer().frame(width: 12)
            WrappedArt(url: image, size: first ? 62 : 52, circle: circle)
            Spacer().frame(width: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: first ? 18 : 16, weight: .bold))
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(palette.soft)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, first ? 12 : 8)
        .background(first ? palette.card : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// A page laid out as a centred column over `WrappedPage`.
struct WrappedColumn<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        WrappedPage {
            VStack(spacing: 0) { content() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 24)
        }
    }
}

/// The flame logo, alive: it springs in with a twist, then beats like a kick drum while thin amber
/// sound rings leave it. No glow behind it.
struct WrappedPulseLogo: View {
    let size: CGFloat
    @State private var enter: Double = 0

    var body: some View {
        ZStack {
            WrappedSoundRings(baseRadius: size * 0.48, period: 1.5, strength: min(max(enter, 0), 1))
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5
                let beat = t < 0.1 ? t / 0.1 : exp(-(t - 0.1) * 10)
                let e = enter
                Image(bundleImage: "blaze_logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .scaleEffect((0.4 + 0.6 * e) * (1 + 0.06 * beat * min(max(e, 0), 1)))
                    .rotationEffect(.degrees((1 - e) * -28))
                    .opacity(min(max(e, 0), 1))
            }
        }
        .frame(width: size * 1.9, height: size * 1.9)
        .onAppear {
            withAnimation(.interpolatingSpring(stiffness: 200, damping: 2 * 0.5 * sqrt(200))) { enter = 1 }
        }
    }
}

/// A small up-arrow that nudges upward, telling people the next page is a swipe away.
struct WrappedSwipeHint: View {
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            let up = eased < 0.5 ? eased * 2 : 2 - eased * 2
            Image(systemName: "chevron.up")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.soft)
                .frame(width: 30, height: 30)
                .offset(y: -8 * up)
                .opacity(0.35 + 0.5 * up)
        }
        .allowsHitTesting(false)
    }
}

/// The one call-to-action on a page: a solid amber pill.
struct WrappedAccentPill<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: () -> Label
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        Button(action: action) {
            label()
                .padding(.horizontal, 36)
                .frame(height: 54)
                .background(palette.accent)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The words on an accent pill.
struct WrappedPillText: View {
    let text: String
    @Environment(\.wrappedPalette) private var palette
    var body: some View {
        Text(text).font(.system(size: 17, weight: .black)).foregroundStyle(palette.onAccent)
    }
}

/// The cover of the year's playlist, drawn here rather than shipped as a picture: black, faint
/// rings, the amber glyph, BLAZIFY / WRAPPED and the year in amber.
enum WrappedCover {
    static func render(year: Int, size: CGFloat = 1024) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let amber = UIColor(red: 1, green: 0xA7 / 255, blue: 0x26 / 255, alpha: 1)
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            let cg = context.cgContext
            let s = size
            cg.setFillColor(UIColor(white: 0x0B / 255, alpha: 1).cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: s, height: s))

            let cx = s * 0.80
            let cy = s * 0.24
            cg.setLineWidth(s * 0.004)
            for (r, a) in [(0.14, 0.16), (0.25, 0.11), (0.38, 0.07), (0.53, 0.04)] as [(CGFloat, CGFloat)] {
                cg.setStrokeColor(UIColor.white.withAlphaComponent(a).cgColor)
                cg.strokeEllipse(in: CGRect(x: cx - s * r, y: cy - s * r, width: s * r * 2, height: s * r * 2))
            }
            cg.setFillColor(amber.cgColor)
            let d = CGPoint(x: cx - s * 0.25 * 0.71, y: cy + s * 0.25 * 0.71)
            cg.fillEllipse(in: CGRect(x: d.x - s * 0.018, y: d.y - s * 0.018, width: s * 0.036, height: s * 0.036))

            if let glyph = UIImage(named: "blaze_logo_white") {
                glyph.withTintColor(amber, renderingMode: .alwaysOriginal)
                    .draw(in: CGRect(x: s * 0.07, y: s * 0.07, width: s * 0.11, height: s * 0.11))
            }

            func draw(_ text: String, font: UIFont, kern: CGFloat, color: UIColor, x: CGFloat, baseline: CGFloat) {
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .kern: kern, .foregroundColor: color]
                (text as NSString).draw(at: CGPoint(x: x, y: baseline - font.ascender), withAttributes: attributes)
            }
            draw("BLAZIFY", font: .systemFont(ofSize: s * 0.05, weight: .bold), kern: s * 0.05 * 0.32,
                 color: UIColor.white.withAlphaComponent(190 / 255), x: s * 0.07 + s * 0.135, baseline: s * 0.07 + s * 0.075)
            draw("WRAPPED", font: .systemFont(ofSize: s * 0.15, weight: .black), kern: -s * 0.0015,
                 color: .white, x: s * 0.065, baseline: s * 0.70)
            draw(String(year), font: WrappedSport.uiFont(s * 0.30), kern: 0, color: amber, x: s * 0.055, baseline: s * 0.94)
        }
    }
}

/// The Home card that offers Wrapped. It sits on the app's own card colour, so it is dark in dark
/// mode and light in light mode, with amber only on the year, the glyph and the Open button.
struct WrappedHomeCard: View {
    let ready: Bool
    let onOpen: () -> Void
    @Environment(\.palette) private var appPalette

    var body: some View {
        let palette = WrappedPalette.of(dark: appPalette.dark)
        let year = WrappedYear.year()
        let onContainer = appPalette.onSurface
        ZStack(alignment: .bottomTrailing) {
            appPalette.surface
            GeometryReader { geo in
                let h = geo.size.height
                let c = CGPoint(x: geo.size.width * 0.88, y: h * 0.2)
                let radii: [CGFloat] = [0.28, 0.50, 0.74]
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .stroke(onContainer.opacity(0.07), lineWidth: 1)
                        .frame(width: h * radii[i] * 2, height: h * radii[i] * 2)
                        .position(c)
                }
            }
            Text(verbatim: String(year))
                .font(WrappedSport.font(92))
                .foregroundStyle(palette.accent.opacity(0.16))
                .padding(.trailing, 14)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(bundleImage: "blaze_logo_white")
                        .renderingMode(.template)
                        .resizable().scaledToFit()
                        .foregroundStyle(palette.accent)
                        .frame(width: 18, height: 18)
                    Text(verbatim: "BLAZIFY · " + String(localized: "Wrapped").uppercased() + " \(year)")
                        .font(.system(size: 12, weight: .bold))
                        .tracking(2)
                        .foregroundStyle(onContainer.opacity(0.7))
                }
                Spacer().frame(height: 12)
                Text("YOUR WRAPPED IS READY!")
                    .font(.system(size: 24, weight: .black))
                    .foregroundStyle(onContainer)
                Spacer().frame(height: 4)
                Text("Time to see what you loved all this year…")
                    .font(.system(size: 14))
                    .foregroundStyle(onContainer.opacity(0.65))
                Spacer().frame(height: 16)
                Button(action: onOpen) {
                    Group {
                        if ready {
                            Text("Open").font(.system(size: 15, weight: .bold)).foregroundStyle(palette.onAccent)
                        } else {
                            BlazeLoader(size: 18, tint: palette.onAccent)
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 11)
                    .background(palette.accent.opacity(ready ? 1 : 0.4))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!ready)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(16)
    }
}
