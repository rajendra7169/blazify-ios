import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// RADIO design centrepiece: a vintage tabletop radio. The cabinet takes its colour from
/// the song (the player's dynamic colours), the cover sits in a framed window on the left,
/// a speaker grille fills the right, and across the bottom a backlit tuning dial shows how
/// far the song has gone with its red needle. Tap or drag along the dial to seek.
///
/// Drawn in four layers so a moving needle never redraws the rest: the cabinet, the cover,
/// the window glass, and the dial on top. Only the dial watches the position, so the needle
/// moves without redrawing the cabinet. Paused and settled, nothing is drawn at all.
/// The left knob is the power switch (a tap plays or pauses) and the right one the volume,
/// and a short antenna stands on top.
/// The same radio, measures and colours as the Android app.

/// Geometry, in fractions of the radio's width (heights too, so nothing stretches).
enum Radio {
    static let cabBottom: CGFloat = 0.885
    static let footBottom: CGFloat = 0.925

    /// Width over height of the cabinet with its feet.
    static let cabinetAspect: CGFloat = 1 / footBottom

    /// Height of the band above the cabinet that holds the antennas, as a share of the width.
    static let antH: CGFloat = 0.15

    /// Width over height of the whole radio: antennas, cabinet and feet.
    static let aspect: CGFloat = 1 / (antH + footBottom)

    static let cabCorner: CGFloat = 0.075

    static let winL: CGFloat = 0.065
    static let winT: CGFloat = 0.065
    static let winS: CGFloat = 0.46
    static let winCorner: CGFloat = 0.035

    static let grL: CGFloat = 0.575
    static let grR: CGFloat = 0.935

    static let dialL: CGFloat = 0.065
    static let dialR: CGFloat = 0.935
    static let dialT: CGFloat = 0.585
    static let dialB: CGFloat = 0.71

    /// Share of the dial's width left empty at each end, outside the 88–108 scale.
    static let dialPad: CGFloat = 0.085

    static let knobY: CGFloat = 0.795
    static let knobR: CGFloat = 0.056
    static let knobLX: CGFloat = 0.155
    static let knobRX: CGFloat = 0.845

    static let plateL: CGFloat = 0.3
    static let plateR: CGFloat = 0.7
    static let plateT: CGFloat = 0.762
    static let plateB: CGFloat = 0.828

    static let dialLabels = [88, 92, 96, 100, 104, 108]

    // Fixed materials; the cabinet itself is coloured by the song.
    static let walnut = RadioRGB(hex: 0x5B3A24)
    static let ivory = Color(hex: 0xEFE3C8)
    static let ivoryShade = Color(hex: 0xC9B894)
    static let brassLight = Color(hex: 0xE6CC8E)
    static let brassDark = Color(hex: 0xAE8746)
    static let ink = Color(hex: 0x2E2015)
    static let recess = Color(hex: 0x140E0A)
    static let glassOffTop = RadioRGB(hex: 0xB5A688)
    static let glassOffBottom = RadioRGB(hex: 0x978A6F)
    static let glassOnTop = RadioRGB(hex: 0xFFEFC6)
    static let glassOnBottom = RadioRGB(hex: 0xF7CF83)
    static let backlight = Color(hex: 0xFFB74D)
    static let needleRed = Color(hex: 0xD7261E)
    static let lampOff = RadioRGB(hex: 0x4A2C12)
    static let lampOn = RadioRGB(hex: 0xFFB300)

    /// Fraction of the song at `x` across a dial strip `width` wide, the empty ends excluded.
    static func dialFraction(_ x: CGFloat, width: CGFloat) -> Double {
        guard width > 0 else { return 0 }
        return Double(min(max((x / width - dialPad) / (1 - 2 * dialPad), 0), 1))
    }

    /// A Blaze Together guest follows the host, so the dial and the power knob are not theirs.
    @MainActor static var isGuest: Bool {
        let together = ListenTogether.shared
        return together.state == .inRoom && !together.isHost
    }

    /// Whether the dial may move the song: not on a broadcast, which has no position, and
    /// not for a Blaze Together guest, who follows the host.
    @MainActor static func canSeek(_ player: Player) -> Bool {
        !player.isCurrentLive && !isGuest
    }
}

/// A plain colour that can be mixed, for the cabinet's tones and the glass and lamp fades.
struct RadioRGB: Equatable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(hex: UInt) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    init(_ color: Color) {
        var rr: CGFloat = 0, gg: CGFloat = 0, bb: CGFloat = 0, aa: CGFloat = 0
        UIColor(color).getRed(&rr, green: &gg, blue: &bb, alpha: &aa)
        r = min(max(Double(rr), 0), 1)
        g = min(max(Double(gg), 0), 1)
        b = min(max(Double(bb), 0), 1)
    }

    var color: Color { Color(red: r, green: g, blue: b) }

    func mixed(with other: RadioRGB, _ t: Double) -> RadioRGB {
        RadioRGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    /// Hue in degrees, saturation and lightness, as Android's ColorUtils gives them.
    var hsl: (h: Double, s: Double, l: Double) {
        let mx = max(r, g, b), mn = min(r, g, b)
        let l = (mx + mn) / 2
        guard mx != mn else { return (0, 0, l) }
        let d = mx - mn
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h: Double
        if mx == r {
            h = (g - b) / d + (g < b ? 6 : 0)
        } else if mx == g {
            h = (b - r) / d + 2
        } else {
            h = (r - g) / d + 4
        }
        h *= 60
        return (h, s, l)
    }

    init(hue: Double, saturation s: Double, lightness l: Double) {
        let c = (1 - abs(2 * l - 1)) * s
        let hp = hue.truncatingRemainder(dividingBy: 360) / 60
        let x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        var rgb: (Double, Double, Double)
        switch Int(hp) {
        case 0: rgb = (c, x, 0)
        case 1: rgb = (x, c, 0)
        case 2: rgb = (0, c, x)
        case 3: rgb = (0, x, c)
        case 4: rgb = (x, 0, c)
        default: rgb = (c, 0, x)
        }
        r = min(max(rgb.0 + m, 0), 1)
        g = min(max(rgb.1 + m, 0), 1)
        b = min(max(rgb.2 + m, 0), 1)
    }
}

/// The cabinet's colours from the song's colour: its hue, with the saturation and lightness
/// held in a range that always reads as a painted wooden case, warmed with a little walnut.
/// A grey song gets plain walnut. Dark lifts it a touch less so it doesn't glow.
struct RadioColors: Equatable {
    let top: Color
    let body: Color
    let bottom: Color
    let grille: Color
    let placeholder: Color

    init(seed: Color, dark: Bool) {
        let hsl = RadioRGB(seed).hsl
        let grey = hsl.s < 0.12
        let hue = grey ? 26 : hsl.h
        let sat = grey ? 0.36 : min(max(hsl.s, 0.24), 0.52)
        let light = dark ? 0.31 : 0.36
        func tone(_ l: Double, _ warm: Double) -> Color {
            RadioRGB(hue: hue, saturation: sat, lightness: min(max(l, 0), 1))
                .mixed(with: Radio.walnut, warm).color
        }
        top = tone(light + 0.09, 0.16)
        body = tone(light, 0.22)
        bottom = tone(light - 0.11, 0.28)
        grille = tone(light - 0.04, 0.2)
        placeholder = tone(light - 0.16, 0.1)
    }
}

/// The radio. The needle follows the player's clock; `onSeek` gets the fraction of the song
/// to jump to (nil turns seeking off); `onScrub` follows the finger while the needle is
/// dragged, for the time readout.
struct RadioDialView: View {
    @ObservedObject var player: Player
    var seed: Color
    var artURL: URL?
    var onScrub: ((Double) -> Void)? = nil
    var onSeek: ((Double) -> Void)? = nil
    /// A double tap on the radio away from the dial: true for the left half.
    var onDoubleTap: ((Bool) -> Void)? = nil
    /// The left knob, the power switch: a tap plays or pauses. Nil leaves it a picture.
    var onPlayPause: (() -> Void)? = nil
    /// False in a small preview: its pointer still shows the volume, but it can't be turned.
    var volumeKnob = true

    @Environment(\.colorScheme) private var scheme
    /// Where the finger holds the needle.
    @State private var drag: Double?
    /// The phone's volume, the one the side buttons change. The right knob follows it.
    @StateObject private var volume = RadioVolume()
    /// While a finger turns the volume knob: the level it started from, and where it is now,
    /// so the pointer follows the finger smoothly between the volume's steps.
    @State private var volumeStart: Double?
    @State private var volumeDrag: Double?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                // 0) Two short antennas standing on the cabinet: drawn once.
                RadioAntennas()
                    .frame(width: w, height: w * Radio.antH)
                    .allowsHitTesting(false)

                cabinet(w)
                    .frame(width: w, height: w * Radio.footBottom, alignment: .topLeading)
                    .offset(y: w * Radio.antH)
            }
            .frame(width: w, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { at in onDoubleTap?(at.x < w / 2) }
        }
        .aspectRatio(Radio.aspect, contentMode: .fit)
        // A radio's dial reads left to right in every language.
        .environment(\.layoutDirection, .leftToRight)
        .background {
            // The system's own volume control, which is the only way an app may set the
            // phone's volume. Kept out of sight; while it is on screen iOS shows no volume
            // banner of its own, the knob turning is the sign instead.
            if volumeKnob {
                RadioVolumeHost(volume: volume)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .allowsHitTesting(false)
            }
        }
    }

    /// The cabinet and everything in it, laid out from its own top left corner.
    private func cabinet(_ w: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            // 1) Cabinet, grille, recesses, knob bodies, name plate: drawn once.
            RadioCabinet(colors: RadioColors(seed: seed, dark: scheme == .dark))
                .equatable()

            // 2) The cover in its window.
            RemoteImage(url: artURL, size: w * Radio.winS) { Color.clear }
                .frame(width: w * Radio.winS, height: w * Radio.winS)
                .clipShape(RoundedRectangle(cornerRadius: w * Radio.winCorner))
                .offset(x: w * Radio.winL, y: w * Radio.winT)
                .allowsHitTesting(false)

            // 3) The window's glass over the cover: also drawn once.
            RadioWindowGlass()
                .allowsHitTesting(false)

            // 4) The dial, needle, knob marks and lamp: the only layer that moves.
            RadioDialLayer(player: player, drag: drag,
                           volume: min(max(volumeDrag ?? volume.level, 0), 1))
                .allowsHitTesting(false)

            // The knobs. Each touch area is larger than the knob drawn, so it is easy to hit.
            if onPlayPause != nil {
                powerKnob(w)
            }
            if volumeKnob {
                volumeKnobArea(w)
            }

            // Seeking: a touch strip over the dial, a little taller than the glass.
            if onSeek != nil {
                seekStrip(w)
            }
        }
    }

    private func knobTouch(_ w: CGFloat) -> CGFloat { max(48, w * Radio.knobR * 2.6) }

    /// Left: the power switch. A tap plays or pauses; the knob turns to on or off.
    private func powerKnob(_ w: CGFloat) -> some View {
        let side = knobTouch(w)
        return Color.clear
            .frame(width: side, height: side)
            .contentShape(Circle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onPlayPause?()
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text("Play/Pause"))
            .offset(x: w * Radio.knobLX - side / 2, y: w * Radio.knobY - side / 2)
    }

    /// Right: the volume. Turned by dragging up or to the right for louder.
    private func volumeKnobArea(_ w: CGFloat) -> some View {
        let side = knobTouch(w)
        let fullTurn: CGFloat = 140
        return Color.clear
            .frame(width: side, height: side)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { g in
                        let start = volumeStart ?? volume.level
                        if volumeStart == nil { volumeStart = start }
                        let next = min(max(start + Double((g.translation.width - g.translation.height) / fullTurn), 0), 1)
                        volumeDrag = next
                        if volume.set(next) { UISelectionFeedbackGenerator().selectionChanged() }
                    }
                    .onEnded { _ in
                        volumeStart = nil
                        volumeDrag = nil
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(Text("Volume"))
            .accessibilityValue(Text(verbatim: "\(Int((volume.level * 100).rounded()))%"))
            .accessibilityAdjustableAction { direction in
                let step = 1.0 / RadioVolume.steps
                switch direction {
                case .increment: _ = volume.set(min(volume.level + step, 1))
                case .decrement: _ = volume.set(max(volume.level - step, 0))
                @unknown default: break
                }
            }
            .offset(x: w * Radio.knobRX - side / 2, y: w * Radio.knobY - side / 2)
    }

    private func seekStrip(_ w: CGFloat) -> some View {
        let stripW = w * (Radio.dialR - Radio.dialL)
        let stripH = w * (Radio.dialB - Radio.dialT + 0.07)
        return Color.clear
            .frame(width: stripW, height: stripH)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let f = Radio.dialFraction(g.location.x, width: stripW)
                        drag = f
                        onScrub?(f)
                    }
                    .onEnded { g in
                        let f = Radio.dialFraction(g.location.x, width: stripW)
                        onScrub?(f)
                        onSeek?(f)
                        drag = nil
                    }
            )
            .accessibilityElement()
            .accessibilityAddTraits(.allowsDirectInteraction)
            .accessibilityAdjustableAction { direction in
                let step = 0.05
                let now = player.progress
                switch direction {
                case .increment: onSeek?(min(now + step, 1))
                case .decrement: onSeek?(max(now - step, 0))
                @unknown default: break
                }
            }
            .offset(x: w * Radio.dialL, y: w * (Radio.dialT - 0.035))
    }
}

/// Layer 1, the cabinet: redrawn only when its colours change.
private struct RadioCabinet: View, Equatable {
    let colors: RadioColors

    var body: some View {
        Canvas { ctx, size in RadioArt.drawCabinet(ctx, s: size.width, c: colors) }
    }
}

/// Layer 3, the window glass.
private struct RadioWindowGlass: View {
    var body: some View {
        Canvas { ctx, size in RadioArt.drawWindowGlass(ctx, s: size.width) }
    }
}

/// Layer 4's watcher: the only part of the radio that follows the clock.
private struct RadioDialLayer: View {
    @ObservedObject var player: Player
    @ObservedObject private var clock: PlaybackClock
    let drag: Double?
    let volume: Double

    init(player: Player, drag: Double?, volume: Double) {
        self.player = player
        self.drag = drag
        self.volume = volume
        _clock = ObservedObject(wrappedValue: player.clock)
    }

    private var played: Double {
        let t = clock.currentTime
        guard player.duration > 0, t.isFinite, player.duration.isFinite else { return 0 }
        return min(max(t / player.duration, 0), 1)
    }

    var body: some View {
        // The backlight: on while playing, fading over 300 ms on pause.
        RadioDialFace(needle: drag ?? played, glow: player.isPlaying ? 1 : 0, volume: volume)
            .animation(.easeInOut(duration: 0.3), value: player.isPlaying)
    }
}

/// Layer 4: the dial. Only the backlight animates; the needle is where it is told.
private struct RadioDialFace: View, Animatable {
    var needle: Double
    var glow: Double
    var volume: Double

    var animatableData: Double {
        get { glow }
        set { glow = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            RadioArt.drawDial(ctx, s: size.width, f: CGFloat(min(max(needle, 0), 1)), g: glow, volume: volume)
        }
    }
}

/// The drawing itself, measured from the radio's width `s`.
enum RadioArt {
    private static func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
    }

    private static func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    private static func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        var p = Path()
        p.move(to: a)
        p.addLine(to: b)
        return p
    }

    // MARK: Layer 1: the cabinet

    static func drawCabinet(_ ctx: GraphicsContext, s: CGFloat, c: RadioColors) {
        let cabH = s * Radio.cabBottom
        let cabCorner = s * Radio.cabCorner

        // Speaker grille: punched holes in staggered rows (light rim, hole).
        let grT = s * Radio.winT
        let grB = s * (Radio.winT + Radio.winS)
        let grL = s * Radio.grL
        let grR = s * Radio.grR
        let pitch = (grR - grL) / 10.5
        let hole = pitch * 0.52
        var holes: [CGPoint] = []
        var row = 0
        var y = grT + pitch * 0.75
        while y < grB - pitch * 0.45 {
            let shift = row % 2 == 0 ? pitch * 0.5 : pitch
            var x = grL + shift
            while x < grR - pitch * 0.45 {
                holes.append(CGPoint(x: x, y: y))
                x += pitch
            }
            y += pitch * 0.87
            row += 1
        }
        let rims = holes.map { CGPoint(x: $0.x + hole * 0.16, y: $0.y + hole * 0.2) }

        // Faint grain across the case, a few long gentle waves.
        var grain = Path()
        for i in 0..<7 {
            let gy = cabH * (0.08 + CGFloat(i) * 0.13)
            grain.move(to: CGPoint(x: s * 0.03, y: gy))
            grain.addCurve(to: CGPoint(x: s * 0.97, y: gy - s * 0.004),
                           control1: CGPoint(x: s * 0.3, y: gy - s * 0.012),
                           control2: CGPoint(x: s * 0.6, y: gy + s * 0.014))
        }

        // Knob knurling: short ticks round each rim.
        var knurl = Path()
        for kx in [Radio.knobLX, Radio.knobRX] {
            let center = CGPoint(x: s * kx, y: s * Radio.knobY)
            let r = s * Radio.knobR
            for i in 0..<28 {
                let a = Double(i) * (2 * Double.pi / 28)
                let dx = CGFloat(cos(a)), dy = CGFloat(sin(a))
                knurl.move(to: CGPoint(x: center.x + dx * r * 0.86, y: center.y + dy * r * 0.86))
                knurl.addLine(to: CGPoint(x: center.x + dx * r * 0.99, y: center.y + dy * r * 0.99))
            }
        }

        // Soft layered shadow below the case.
        for (grow, alpha) in [(CGFloat(0.03), 0.07), (0.018, 0.12), (0.008, 0.18)] {
            ctx.fill(rr(s * (0.02 - grow), s * 0.03, s * (0.96 + grow * 2), cabH - s * 0.01 + s * grow,
                        s * (Radio.cabCorner + grow)),
                     with: .color(.black.opacity(alpha)))
        }

        // Feet.
        for fx in [CGFloat(0.13), 0.79] {
            ctx.fill(rr(s * fx, cabH - s * 0.02, s * 0.08, s * (Radio.footBottom - Radio.cabBottom) + s * 0.02, s * 0.015),
                     with: .linearGradient(Gradient(colors: [Color(hex: 0x241810), Color(hex: 0x0E0906)]),
                                           startPoint: CGPoint(x: 0, y: cabH),
                                           endPoint: CGPoint(x: 0, y: s * Radio.footBottom)))
        }

        // The case.
        let caseShape = rr(0, 0, s, cabH, cabCorner)
        ctx.fill(caseShape, with: .linearGradient(Gradient(colors: [c.top, c.body, c.bottom]),
                                                  startPoint: .zero, endPoint: CGPoint(x: 0, y: cabH)))
        ctx.stroke(grain, with: .color(.black.opacity(0.05)), lineWidth: s * 0.006)
        ctx.stroke(grain, with: .color(.white.opacity(0.03)), lineWidth: s * 0.002)
        // A warm sheen from the upper left, as from a room lamp.
        ctx.fill(caseShape, with: .radialGradient(
            Gradient(colors: [Color(red: 1, green: 0.878, blue: 0.69).opacity(0.2), .clear]),
            center: CGPoint(x: s * 0.22, y: cabH * 0.1), startRadius: 0, endRadius: s * 0.8))
        // Soft inner edge: light along the top, shade along the bottom, so it reads as solid.
        let inset = s * 0.009
        ctx.stroke(rr(inset, inset, s - inset * 2, cabH - inset * 2, s * (Radio.cabCorner - 0.008)),
                   with: .linearGradient(Gradient(colors: [.white.opacity(0.22), .clear, .black.opacity(0.32)]),
                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: cabH)),
                   lineWidth: s * 0.012)
        // Hairline rim, which keeps the edge visible on a pure black screen.
        ctx.stroke(caseShape, with: .color(.white.opacity(0.10)), lineWidth: s * 0.003)

        // Window recess with a brass bezel; the cover goes on top.
        let winX = s * Radio.winL, winY = s * Radio.winT, win = s * Radio.winS
        let bezel = s * 0.014
        let bezelShape = rr(winX - bezel, winY - bezel, win + bezel * 2, win + bezel * 2, s * Radio.winCorner + bezel)
        ctx.fill(bezelShape, with: .linearGradient(
            Gradient(colors: [Radio.brassLight, Radio.brassDark, Radio.brassLight.opacity(0.9)]),
            startPoint: CGPoint(x: winX, y: winY), endPoint: CGPoint(x: winX + win, y: winY + win)))
        ctx.stroke(bezelShape, with: .color(.black.opacity(0.35)), lineWidth: s * 0.003)
        ctx.fill(rr(winX, winY, win, win, s * Radio.winCorner), with: .linearGradient(
            Gradient(colors: [c.placeholder, Radio.recess]),
            startPoint: CGPoint(x: winX, y: winY), endPoint: CGPoint(x: winX + win, y: winY + win)))

        // Speaker grille.
        let grCorner = s * 0.03
        ctx.fill(rr(grL - s * 0.006, grT - s * 0.006, grR - grL + s * 0.012, grB - grT + s * 0.012, grCorner),
                 with: .color(.black.opacity(0.3)))
        ctx.fill(rr(grL, grT, grR - grL, grB - grT, grCorner),
                 with: .linearGradient(Gradient(colors: [c.grille, c.bottom]),
                                       startPoint: CGPoint(x: 0, y: grT), endPoint: CGPoint(x: 0, y: grB)))
        // Plain circles rather than round-capped points: a zero-length line's round cap is
        // where renderers differ most, and this layer is drawn once anyway.
        var rimDots = Path()
        for p in rims { rimDots.addEllipse(in: CGRect(x: p.x - hole / 2, y: p.y - hole / 2, width: hole, height: hole)) }
        var holeDots = Path()
        for p in holes { holeDots.addEllipse(in: CGRect(x: p.x - hole / 2, y: p.y - hole / 2, width: hole, height: hole)) }
        ctx.fill(rimDots, with: .color(.white.opacity(0.14)))
        ctx.fill(holeDots, with: .color(Radio.recess.opacity(0.92)))
        ctx.stroke(rr(grL, grT, grR - grL, grB - grT, grCorner),
                   with: .color(Radio.brassLight.opacity(0.45)), lineWidth: s * 0.005)

        // Dial recess: the glass sits in it.
        let dialPad = s * 0.012
        let recessShape = rr(s * Radio.dialL - dialPad, s * Radio.dialT - dialPad,
                             s * (Radio.dialR - Radio.dialL) + dialPad * 2,
                             s * (Radio.dialB - Radio.dialT) + dialPad * 2, s * 0.03)
        ctx.fill(recessShape, with: .color(Radio.recess))
        ctx.stroke(recessShape, with: .color(.white.opacity(0.12)), lineWidth: s * 0.003)

        // Knobs: shadow, ivory body, knurled rim, domed cap.
        for kx in [Radio.knobLX, Radio.knobRX] {
            let center = CGPoint(x: s * kx, y: s * Radio.knobY)
            let r = s * Radio.knobR
            ctx.fill(circle(CGPoint(x: center.x, y: center.y + r * 0.14), r * 1.06), with: .color(.black.opacity(0.35)))
            ctx.fill(circle(center, r), with: .radialGradient(
                Gradient(colors: [Radio.ivory, Radio.ivoryShade]),
                center: CGPoint(x: center.x - r * 0.35, y: center.y - r * 0.4), startRadius: 0, endRadius: r * 1.5))
            ctx.stroke(circle(center, r), with: .color(Radio.ink.opacity(0.25)), lineWidth: s * 0.0025)
            ctx.fill(circle(center, r * 0.7), with: .radialGradient(
                Gradient(colors: [.white.opacity(0.6), Radio.ivory.opacity(0)]),
                center: CGPoint(x: center.x - r * 0.2, y: center.y - r * 0.25), startRadius: 0, endRadius: r * 0.7))
        }
        ctx.stroke(knurl, with: .color(Radio.ink.opacity(0.22)),
                   style: StrokeStyle(lineWidth: s * 0.004, lineCap: .round))

        // Brass name plate, with room on the left for the lamp.
        let plateX = s * Radio.plateL, plateY = s * Radio.plateT
        let plateW = s * (Radio.plateR - Radio.plateL), plateH = s * (Radio.plateB - Radio.plateT)
        let plate = rr(plateX, plateY, plateW, plateH, plateH / 2)
        ctx.fill(plate, with: .linearGradient(Gradient(colors: [Radio.brassLight, Radio.brassDark]),
                                              startPoint: CGPoint(x: 0, y: plateY),
                                              endPoint: CGPoint(x: 0, y: plateY + plateH)))
        ctx.stroke(plate, with: .color(.black.opacity(0.3)), lineWidth: s * 0.003)
        ctx.fill(circle(CGPoint(x: s * (Radio.plateL + 0.045), y: plateY + plateH / 2), s * 0.016),
                 with: .color(Radio.recess))
        let plateText = Text(verbatim: "BLAZE · FM")
            .font(.system(size: s * 0.03, weight: .bold))
            .kerning(s * 0.004)
            .foregroundColor(Radio.ink.opacity(0.85))
        let textLeft = s * (Radio.plateL + 0.085)
        ctx.draw(plateText,
                 at: CGPoint(x: textLeft + (plateX + plateW - textLeft) / 2, y: plateY + plateH / 2),
                 anchor: .center)
    }

    // MARK: Layer 3: the window glass

    static func drawWindowGlass(_ ctx: GraphicsContext, s: CGFloat) {
        let x = s * Radio.winL, y = s * Radio.winT, win = s * Radio.winS
        let shape = rr(x, y, win, win, s * Radio.winCorner)
        ctx.fill(shape, with: .linearGradient(Gradient(stops: [
            .init(color: .black.opacity(0.38), location: 0),
            .init(color: .clear, location: 0.14),
            .init(color: .clear, location: 0.9),
            .init(color: .black.opacity(0.18), location: 1),
        ]), startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + win)))
        ctx.fill(shape, with: .linearGradient(Gradient(stops: [
            .init(color: .white.opacity(0.2), location: 0),
            .init(color: .white.opacity(0.04), location: 0.4),
            .init(color: .clear, location: 0.41),
        ]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + win, y: y + win)))
        ctx.stroke(shape, with: .color(.black.opacity(0.45)), lineWidth: s * 0.004)
    }

    // MARK: Layer 4: the dial

    /// The dial at song fraction `f` with the backlight at `g` (0 off, 1 lit), and the
    /// volume knob at `volume`.
    static func drawDial(_ ctx: GraphicsContext, s: CGFloat, f: CGFloat, g: Double, volume: Double) {
        let rect = CGRect(x: s * Radio.dialL, y: s * Radio.dialT,
                          width: s * (Radio.dialR - Radio.dialL), height: s * (Radio.dialB - Radio.dialT))
        let scaleLeft = rect.minX + rect.width * Radio.dialPad
        let scaleRight = rect.maxX - rect.width * Radio.dialPad
        let corner = s * 0.02
        let glass = Path(roundedRect: rect, cornerRadius: corner)

        // Backlight spilling round the glass while it is lit.
        if g > 0.01 {
            let spill = s * 0.016
            ctx.fill(Path(roundedRect: rect.insetBy(dx: -spill, dy: -spill), cornerRadius: s * 0.034),
                     with: .color(Radio.backlight.opacity(0.22 * g)))
        }

        // The glass: dim smoky cream when off, warm and bright when lit.
        ctx.fill(glass, with: .linearGradient(
            Gradient(colors: [Radio.glassOffTop.mixed(with: Radio.glassOnTop, g).color,
                              Radio.glassOffBottom.mixed(with: Radio.glassOnBottom, g).color]),
            startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
        if g > 0.01 {
            // The bulb behind the middle of the glass.
            ctx.fill(glass, with: .radialGradient(
                Gradient(colors: [.white.opacity(0.45 * g), .clear]),
                center: CGPoint(x: rect.midX, y: rect.midY), startRadius: 0, endRadius: rect.width * 0.5))
        }

        // Scale: 88 to 108 in half steps, long marks at the labels, medium on whole even numbers.
        var ticks = Path()
        let base = rect.maxY - rect.height * 0.16
        for i in 0...40 {
            let x = scaleLeft + (scaleRight - scaleLeft) * CGFloat(i) / 40
            let len: CGFloat
            if i % 8 == 0 {
                len = rect.height * 0.34
            } else if i % 2 == 0 {
                len = rect.height * 0.22
            } else {
                len = rect.height * 0.12
            }
            ticks.move(to: CGPoint(x: x, y: base))
            ticks.addLine(to: CGPoint(x: x, y: base - len))
        }
        ctx.stroke(ticks, with: .color(Radio.ink.opacity(0.8)),
                   style: StrokeStyle(lineWidth: s * 0.0032, lineCap: .round))

        let labelTop = rect.minY + rect.height * 0.1
        let count = CGFloat(Radio.dialLabels.count - 1)
        for (i, mhz) in Radio.dialLabels.enumerated() {
            let x = scaleLeft + (scaleRight - scaleLeft) * CGFloat(i) / count
            ctx.draw(Text(verbatim: "\(mhz)")
                        .font(.system(size: s * 0.034, weight: .bold))
                        .foregroundColor(Radio.ink),
                     at: CGPoint(x: x, y: labelTop), anchor: .top)
        }
        let bandY = rect.minY + rect.height * 0.64
        let small = Font.system(size: s * 0.024, weight: .bold)
        ctx.draw(Text(verbatim: "FM").font(small).foregroundColor(Radio.ink.opacity(0.7)),
                 at: CGPoint(x: rect.minX + rect.width * Radio.dialPad * 0.55, y: bandY), anchor: .center)
        ctx.draw(Text(verbatim: "MHz").font(small).foregroundColor(Radio.ink.opacity(0.7)),
                 at: CGPoint(x: rect.maxX - rect.width * Radio.dialPad * 0.55, y: bandY), anchor: .center)

        // Needle: a thin red line with its shadow on the glass, glowing a little when lit.
        let x = scaleLeft + (scaleRight - scaleLeft) * f
        let top = rect.minY + rect.height * 0.08
        let bottom = rect.maxY - rect.height * 0.08
        ctx.stroke(line(CGPoint(x: x + s * 0.004, y: top), CGPoint(x: x + s * 0.004, y: bottom)),
                   with: .color(.black.opacity(0.22)), lineWidth: s * 0.006)
        if g > 0.01 {
            ctx.stroke(line(CGPoint(x: x, y: top), CGPoint(x: x, y: bottom)),
                       with: .color(Radio.needleRed.opacity(0.25 * g)),
                       style: StrokeStyle(lineWidth: s * 0.018, lineCap: .round))
        }
        ctx.stroke(line(CGPoint(x: x, y: top), CGPoint(x: x, y: bottom)),
                   with: .color(Radio.needleRed),
                   style: StrokeStyle(lineWidth: s * 0.0065, lineCap: .round))

        // Glass gloss and edge.
        ctx.fill(glass, with: .linearGradient(Gradient(stops: [
            .init(color: .white.opacity(0.3), location: 0),
            .init(color: .white.opacity(0.06), location: 0.45),
            .init(color: .clear, location: 0.46),
        ]), startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
        ctx.stroke(glass, with: .color(.black.opacity(0.4)), lineWidth: s * 0.004)

        // Left knob, the power switch: turned to the left when off, to the right when on, moving
        // with the backlight as the music stops and starts. Right knob, the volume: from far left
        // at silence round to far right at full.
        knobPointer(ctx, CGPoint(x: s * Radio.knobLX, y: s * Radio.knobY), s * Radio.knobR, -60 + 120 * g, s)
        knobPointer(ctx, CGPoint(x: s * Radio.knobRX, y: s * Radio.knobY), s * Radio.knobR, -135 + 270 * volume, s)

        // Pilot lamp in the name plate.
        let lamp = CGPoint(x: s * (Radio.plateL + 0.045), y: s * (Radio.plateT + Radio.plateB) / 2)
        if g > 0.01 {
            ctx.fill(circle(lamp, s * 0.045), with: .radialGradient(
                Gradient(colors: [Radio.lampOn.color.opacity(0.55 * g), .clear]),
                center: lamp, startRadius: 0, endRadius: s * 0.045))
        }
        ctx.fill(circle(lamp, s * 0.011), with: .color(Radio.lampOff.mixed(with: Radio.lampOn, g).color))
        ctx.fill(circle(CGPoint(x: lamp.x - s * 0.003, y: lamp.y - s * 0.003), s * 0.004),
                 with: .color(.white.opacity(0.25 + 0.4 * g)))
    }

    private static func knobPointer(_ ctx: GraphicsContext, _ center: CGPoint, _ r: CGFloat,
                                     _ degrees: Double, _ s: CGFloat) {
        let a = (degrees - 90) * Double.pi / 180
        let dx = CGFloat(cos(a)), dy = CGFloat(sin(a))
        ctx.stroke(line(CGPoint(x: center.x + dx * r * 0.3, y: center.y + dy * r * 0.3),
                        CGPoint(x: center.x + dx * r * 0.78, y: center.y + dy * r * 0.78)),
                   with: .color(Radio.ink.opacity(0.75)),
                   style: StrokeStyle(lineWidth: s * 0.008, lineCap: .round))
    }
}

// MARK: Layer 0: the antennas

/// Two short telescopic antennas in a V from a brass mount on top of the cabinet. The band is
/// `Radio.antH` of the width tall and ends where the cabinet starts.
private struct RadioAntennas: View {
    var body: some View {
        Canvas { ctx, size in RadioArt.drawAntennas(ctx, size: size) }
    }
}

extension RadioArt {
    static let chrome = Color(hex: 0xD9DDE2)
    static let chromeShade = Color(hex: 0x8C939B)

    static func drawAntennas(_ ctx: GraphicsContext, size: CGSize) {
        let s = size.width
        let baseY = size.height
        let mount = CGPoint(x: s * 0.5, y: baseY)
        let length = size.height * 0.9
        for lean in [-24.0, 24.0] {
            let a = (lean - 90) * Double.pi / 180
            let dx = CGFloat(cos(a)), dy = CGFloat(sin(a))
            let joint = CGPoint(x: mount.x + dx * length * 0.52, y: mount.y + dy * length * 0.52)
            let tip = CGPoint(x: mount.x + dx * length, y: mount.y + dy * length)
            drawRod(ctx, s: s, mount: mount, joint: joint, tip: tip)
        }
        // The brass mount the two rods turn in, half sunk into the cabinet's top.
        drawMount(ctx, s: s, center: mount, width: s * 0.09, height: s * 0.08, baseY: baseY)
    }

    /// Shadow, then the thick lower section and the thin upper one, and a small ball at the tip.
    static func drawRod(_ ctx: GraphicsContext, s: CGFloat, mount: CGPoint, joint: CGPoint, tip: CGPoint) {
        func seg(_ a: CGPoint, _ b: CGPoint) -> Path {
            var p = Path()
            p.move(to: a)
            p.addLine(to: b)
            return p
        }
        func round(_ w: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: w, lineCap: .round) }
        ctx.stroke(seg(CGPoint(x: mount.x + s * 0.006, y: mount.y), CGPoint(x: tip.x + s * 0.006, y: tip.y)),
                   with: .color(.black.opacity(0.18)), style: round(s * 0.012))
        ctx.stroke(seg(mount, joint), with: .color(chromeShade), style: round(s * 0.014))
        ctx.stroke(seg(mount, joint), with: .color(chrome), style: round(s * 0.007))
        ctx.stroke(seg(joint, tip), with: .color(chromeShade), style: round(s * 0.009))
        ctx.stroke(seg(joint, tip), with: .color(chrome), style: round(s * 0.0045))
        let r1 = s * 0.013, r2 = s * 0.008
        ctx.fill(Path(ellipseIn: CGRect(x: tip.x - r1, y: tip.y - r1, width: r1 * 2, height: r1 * 2)),
                 with: .color(chromeShade))
        let c2 = CGPoint(x: tip.x - s * 0.003, y: tip.y - s * 0.003)
        ctx.fill(Path(ellipseIn: CGRect(x: c2.x - r2, y: c2.y - r2, width: r2 * 2, height: r2 * 2)),
                 with: .color(chrome))
    }

    /// The upper half of an oval `width` by `height` centred on the cabinet's top edge.
    static func drawMount(_ ctx: GraphicsContext, s: CGFloat, center: CGPoint,
                          width: CGFloat, height: CGFloat, baseY: CGFloat) {
        var layer = ctx
        layer.clip(to: Path(CGRect(x: 0, y: 0, width: s, height: baseY)))
        layer.fill(Path(ellipseIn: CGRect(x: center.x - width / 2, y: baseY - height / 2,
                                          width: width, height: height)),
                   with: .linearGradient(Gradient(colors: [Radio.brassLight, Radio.brassDark]),
                                         startPoint: CGPoint(x: 0, y: baseY - height / 2),
                                         endPoint: CGPoint(x: 0, y: baseY)))
    }
}

// MARK: The phone's volume, for the volume knob

/// The phone's media volume, kept up to date while on screen, including changes from the
/// side buttons. iOS moves its volume in sixteen steps.
@MainActor
final class RadioVolume: ObservableObject {
    static let steps = 16.0

    @Published private(set) var level = Double(AVAudioSession.sharedInstance().outputVolume)

    /// The system volume control the knob turns; set by `RadioVolumeHost`.
    weak var control: MPVolumeView?
    private var observation: NSKeyValueObservation?

    init() {
        observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] session, _ in
            let value = Double(session.outputVolume)
            Task { @MainActor in self?.level = value }
        }
    }

    /// Sets the volume to the step nearest `fraction`; true when that changed the step.
    @discardableResult
    func set(_ fraction: Double) -> Bool {
        let target = (min(max(fraction, 0), 1) * Self.steps).rounded() / Self.steps
        let changed = abs(target - level) > 0.001
        guard changed,
              let slider = control?.subviews.compactMap({ $0 as? UISlider }).first else { return false }
        slider.setValue(Float(target), animated: false)
        slider.sendActions(for: .valueChanged)
        level = target
        return true
    }
}

/// Puts the system volume control on screen, out of sight, for `RadioVolume` to turn.
private struct RadioVolumeHost: UIViewRepresentable {
    let volume: RadioVolume

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        view.isUserInteractionEnabled = false
        volume.control = view
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {
        volume.control = view
    }
}

/// Takes the player's own seek bar away while the Radio's dial stands in for it.
private struct RadioDialCarriesBar: ViewModifier {
    let active: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if active {
            EmptyView()
        } else {
            content
        }
    }
}

extension View {
    func radioDialCarriesBar(_ active: Bool) -> some View {
        modifier(RadioDialCarriesBar(active: active))
    }
}
