import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The small animations above each What's new card: the feature doing its thing on a 280 × 132
/// box, with a finger doing the taps. Every word comes from the app's own strings.

/// One demo: how long its loop lasts, the moment it holds when still, and how to draw a frame.
struct DemoSpec {
    let loop: Double
    let stillAt: CGFloat
    let draw: (inout GraphicsContext, CGFloat, DemoColors) -> Void
}

/// The animation for `demo`. `playing` is false for cards that should hold their still frame.
struct FeatureDemoView: View {
    let demo: WhatsNewDemo
    let icon: String
    let playing: Bool

    var body: some View {
        let spec = WhatsNewDemos.spec(demo, icon: icon)
        DemoCanvas(loop: spec.loop, stillAt: spec.stillAt, playing: playing, draw: spec.draw)
    }
}

enum WhatsNewDemos {
    static func spec(_ demo: WhatsNewDemo, icon: String) -> DemoSpec {
        switch demo {
        case .sleepTimer: DemoSpec(loop: 4.0, stillAt: 0.55, draw: sleepTimer)
        case .download: DemoSpec(loop: 3.6, stillAt: 0.42, draw: download)
        case .recognition: DemoSpec(loop: 4.4, stillAt: 0.40, draw: recognition)
        case .searchOffline: DemoSpec(loop: 4.4, stillAt: 0.80, draw: searchOffline)
        case .spatialSound: DemoSpec(loop: 4.8, stillAt: 0.62, draw: spatialSound)
        case .queueSwipe: DemoSpec(loop: 4.4, stillAt: 0.40, draw: queueSwipe)
        case .lyrics: DemoSpec(loop: 4.8, stillAt: 0.62, draw: lyrics)
        case .equalizer: DemoSpec(loop: 4.4, stillAt: 0.45, draw: equalizer)
        case .trending: DemoSpec(loop: 4.4, stillAt: 0.66, draw: trending)
        case .keepsPlaying: DemoSpec(loop: 4.8, stillAt: 0.70, draw: keepsPlaying)
        case .accounts: DemoSpec(loop: 4.4, stillAt: 0.55, draw: accounts)
        case .playerDesigns: DemoSpec(loop: 8.0, stillAt: 0.30, draw: playerDesigns)
        case .together: DemoSpec(loop: 5.2, stillAt: 0.70, draw: together)
        case .localMusic: DemoSpec(loop: 4.8, stillAt: 0.60, draw: localMusic)
        case .lookAndFeel: DemoSpec(loop: 5.2, stillAt: 0.58, draw: lookAndFeel)
        case .videoArt: DemoSpec(loop: 5.2, stillAt: 0.60, draw: videoArt)
        case .cast: DemoSpec(loop: 4.8, stillAt: 0.47, draw: cast)
        case .lyricVideo: DemoSpec(loop: 6.4, stillAt: 0.80, draw: lyricVideo)
        case .wrapped: DemoSpec(loop: 6.8, stillAt: 0.82, draw: wrapped)
        case .yearVideo: DemoSpec(loop: 7.0, stillAt: 0.88, draw: yearVideo)
        case .report: DemoSpec(loop: 6.0, stillAt: 0.82, draw: report)
        case .playlistImport: DemoSpec(loop: 7.5, stillAt: 0.80, draw: playlistImport)
        case .tapIcon: DemoSpec(loop: 3.6, stillAt: 0.60) { ctx, t, c in tapIcon(&ctx, t, c, icon: icon) }
        }
    }

    // MARK: Sleep timer

    private static let minutes = ["15m", "30m", "45m", "60m"]

    static func sleepTimer(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        // The mini player.
        ctx.wnPill(c.panel, 20, 12, 240, 44, radius: 12)
        ctx.wnCover(c, 0, 26, 18, 32, radius: 6)
        ctx.wnSongLines(c, demoSongs[0], 66, 19, titleSize: 11, maxWidth: 112)
        let moonOn = t > 0.22 && t < 0.97
        let counting = demoSeg(t, 0.70, 0.76) * (1 - demoSeg(t, 0.96, 1))
        if counting > 0 {
            let left = 1 - 0.12 * demoSeg(t, 0.70, 1)
            ctx.wnArc(c.accent.wnFade(counting), 206, 34, 17, sweep: 360 * Double(left), width: 2.5)
        }
        ctx.wnIcon("moon", 206, 34, 22, moonOn ? c.accent : c.ink)
        ctx.wnIcon("play.fill", 240, 34, 22, c.ink)
        // The minutes rise under the bar, as in the real sleep timer.
        let rise = t > 0.30 && t < 0.72 ? demoOvershoot(demoSeg(t, 0.30, 0.42)) * (1 - demoSeg(t, 0.66, 0.72)) : 0
        if rise > 0 {
            let alpha = min(1, max(0, rise))
            let dy = (1 - rise) * 18
            ctx.wnText(demoText("Sleep timer"), 21, 64 + dy, 9, c.inkSoft.wnFade(alpha), bold: true)
            for (i, label) in minutes.enumerated() {
                let x = 21 + CGFloat(i) * 62
                let selected = i == 1 && t > 0.54
                ctx.wnPill((selected ? c.accent : c.control).wnFade(alpha), x, 80 + dy, 52, 30)
                ctx.wnCentredText(label, x + 26, 95 + dy, 11, (selected ? c.onAccent : c.onControl).wnFade(alpha))
            }
        }
        if counting > 0 {
            let seconds = 1800 - Int(max(0, t - 0.70) * 30)
            ctx.wnCentredText(String(format: "%d:%02d", seconds / 60, seconds % 60), 140, 95, 24, c.accent.wnFade(counting))
        }
        let toMoon = demoEase(demoSeg(t, 0.06, 0.18))
        let toChip = demoEase(demoSeg(t, 0.40, 0.50))
        ctx.wnFinger(c, demoMix(demoMix(250, 206, toMoon), 109, toChip),
                   demoMix(demoMix(120, 34, toMoon), 95, toChip),
                   visible: demoSeg(t, 0.04, 0.08) * (1 - demoSeg(t, 0.60, 0.65)),
                   tap: t < 0.40 ? demoSeg(t, 0.20, 0.26) : demoSeg(t, 0.52, 0.57))
    }

    // MARK: Download

    static func download(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        // A song row.
        ctx.wnPill(c.panel, 20, 30, 240, 60, radius: 14)
        ctx.wnCover(c, 1, 28, 38, 44, radius: 8)
        ctx.wnSongLines(c, demoSongs[1], 84, 39, titleSize: 12, maxWidth: 122)
        let doneIn = demoSeg(t, 0.66, 0.74)
        let doneOut = demoEase(demoSeg(t, 0.90, 0.96))
        if doneIn > 0, t < 0.96 {
            let tick = demoOvershoot(doneIn) * (1 - doneOut)
            ctx.wnCircle(c.accent, 232, 60, 17 * tick)
            ctx.wnIcon("checkmark", 232, 60, 20 * tick, c.onAccent)
            // The row now says the song is saved.
            let mark = (1 - doneOut) * doneIn
            ctx.wnIcon("arrow.down.circle.fill", 89, 78, 10, c.accent.wnFade(mark))
            ctx.wnText(demoText("Downloaded"), 96, 72.5, 9, c.accent.wnFade(mark), bold: true, maxWidth: 110)
        } else {
            if t > 0.26, t < 0.96 {
                let progress = demoEase(demoSeg(t, 0.26, 0.66))
                ctx.wnRing(c.line, 232, 60, 17, width: 3)
                ctx.wnArc(c.accent, 232, 60, 17, sweep: 360 * Double(progress), width: 3)
            }
            ctx.wnIcon("arrow.down", 232, 60, 22, t > 0.22 && t < 0.96 ? c.accent : c.ink)
        }
        let k = demoEase(demoSeg(t, 0.06, 0.18))
        ctx.wnFinger(c, demoMix(200, 232, k), demoMix(122, 60, k),
                   visible: demoSeg(t, 0.04, 0.08) * (1 - demoSeg(t, 0.44, 0.50)),
                   tap: demoSeg(t, 0.20, 0.26))
    }

    // MARK: Recognition

    static func recognition(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        // Home's search bar, with the recognition button at its end.
        ctx.wnPill(c.panel, 20, 14, 240, 36)
        ctx.wnIcon("magnifyingglass", 38, 32, 18, c.ink.wnFade(0.7))
        ctx.wnText(demoText("Search"), 54, 25, 11, c.inkSoft, maxWidth: 150)
        let listening = t > 0.22 && t < 0.97
        if listening { ctx.wnCircle(c.accent, 238, 32, 15) }
        ctx.wnIcon("mic.fill", 238, 32, 16, listening ? c.onAccent : c.ink)
        // Listening.
        let waves = demoSeg(t, 0.28, 0.34) * (1 - demoSeg(t, 0.60, 0.66))
        if waves > 0 {
            for i in 0 ..< 11 {
                let phase: CGFloat = t * 2 * CGFloat.pi * 5 + CGFloat(i) * 0.7
                let swing: CGFloat = abs(sin(phase))
                let h: CGFloat = (6 + 26 * swing) * waves
                ctx.wnPill(c.accent.wnFade(0.85 * waves), 87.5 + CGFloat(i) * 10, 82 - h / 2, 5, h)
            }
            ctx.wnCentredText(demoText("Listening…"), 140, 112, 9.5, c.inkSoft.wnFade(waves), bold: false)
        }
        // Found.
        let card = demoEaseOut(demoSeg(t, 0.64, 0.76)) * (1 - demoSeg(t, 0.93, 0.98))
        if card > 0 {
            let dy = (1 - card) * 30
            ctx.wnPill(c.panel.wnFade(card), 40, 66 + dy, 200, 52, radius: 14)
            ctx.wnCover(c, 2, 48, 74 + dy, 36, radius: 8, alpha: card)
            ctx.wnSongLines(c, demoSongs[2], 94, 76 + dy, titleSize: 11, maxWidth: 112, alpha: card)
            ctx.wnIcon("play.fill", 222, 92 + dy, 18, c.accent.wnFade(card))
        }
        let k = demoEase(demoSeg(t, 0.06, 0.18))
        ctx.wnFinger(c, demoMix(200, 238, k), demoMix(120, 32, k),
                   visible: demoSeg(t, 0.04, 0.08) * (1 - demoSeg(t, 0.46, 0.52)),
                   tap: demoSeg(t, 0.20, 0.26))
    }

    // MARK: Search with no connection

    /// What the saved songs on the phone answer for the search: the same artist, three songs.
    static let offlineResults = [
        DemoSong(title: "Lantern Season", artist: "Mira Vale"),
        DemoSong(title: "Glass Harbour", artist: "Mira Vale"),
        DemoSong(title: "Slow Orbit", artist: "Mira Vale"),
    ]

    static func searchOffline(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let query = "mira"
        ctx.wnPill(c.panel, 20, 14, 240, 36)
        ctx.wnIcon("magnifyingglass", 38, 32, 18, c.ink.wnFade(0.7))
        // No connection: a crossed-out cloud.
        ctx.wnIcon("icloud.slash", 238, 32, 18, c.ink.wnFade(0.55))
        let typing = t > 0.22 && t < 0.97
        if typing {
            let typed = String(query.prefix(Int(demoSeg(t, 0.30, 0.50) * CGFloat(query.count))))
            ctx.wnText(typed, 54, 24.5, 11.5, c.ink, bold: true)
            let width = ctx.wnTextWidth(typed, 11.5, bold: true)
            let caretOn = t < 0.55 || Int(t * 4400 / 450) % 2 == 0
            if caretOn { ctx.fill(Path(CGRect(x: 55 + width, y: 24, width: 2, height: 16)), with: .color(c.accent)) }
        } else {
            ctx.wnText(demoText("Search songs on this phone…"), 54, 25.5, 10.5, c.inkSoft, maxWidth: 165)
        }
        // Songs that play offline, each marked as saved.
        for (i, song) in offlineResults.enumerated() {
            let shown = demoEaseOut(demoSeg(t, 0.56 + CGFloat(i) * 0.06, 0.68 + CGFloat(i) * 0.06)) * (1 - demoSeg(t, 0.93, 0.98))
            guard shown > 0 else { continue }
            let y = 60 + CGFloat(i) * 24 + (1 - shown) * 8
            ctx.wnPill(c.panel.wnFade(shown), 28, y, 224, 21, radius: 7)
            ctx.wnCover(c, i, 31, y + 3, 15, radius: 4, alpha: shown)
            ctx.wnText(song.title, 52, y + 4, 9.5, c.ink.wnFade(shown), bold: true, maxWidth: 100)
            ctx.wnText(song.artist, 152, y + 4.5, 9, c.inkSoft.wnFade(shown), maxWidth: 76)
            ctx.wnIcon("arrow.down.circle.fill", 241, y + 10.5, 12, c.accent.wnFade(shown))
        }
        let k = demoEase(demoSeg(t, 0.06, 0.18))
        ctx.wnFinger(c, demoMix(220, 130, k), demoMix(122, 32, k),
                   visible: demoSeg(t, 0.04, 0.08) * (1 - demoSeg(t, 0.30, 0.35)),
                   tap: demoSeg(t, 0.20, 0.25))
    }

    // MARK: 3D sound

    static func spatialSound(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let cx: CGFloat = 140, cy: CGFloat = 54
        let orbit = demoSeg(t, 0.22, 0.32) * (1 - demoSeg(t, 0.94, 0.99))
        ctx.stroke(Path(ellipseIn: CGRect(x: cx - 92, y: cy - 20, width: 184, height: 40)),
                   with: .color(c.line), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
        let angle = t * 4 * .pi
        let depth = sin(angle)
        let nx = cx + 92 * cos(angle), ny = cy + 20 * depth
        let scale = 0.8 + 0.3 * (depth + 1) / 2
        if depth <= 0 { ctx.wnIcon("music.note", nx, ny, 20 * scale, c.accent.wnFade(0.45 * orbit)) }
        // The listener, headphones on.
        ctx.wnCircle(c.ink.wnFade(0.85), cx, cy, 18)
        ctx.wnArc(c.accent, cx, cy, 25, start: 180, sweep: 180, width: 4)
        ctx.wnPill(c.accent, cx - 30, cy - 6, 8, 16)
        ctx.wnPill(c.accent, cx + 22, cy - 6, 8, 16)
        if depth > 0 { ctx.wnIcon("music.note", nx, ny, 20 * scale, c.accent.wnFade(orbit)) }
        // Off, Surround and 8D, as in Settings; 8D gets chosen.
        let labels = [demoText("Off"), demoText("Surround"), "8D"]
        let widths = labels.map { ctx.wnTextWidth($0, 11, bold: true) + 24 }
        var x = (DemoBox.width - (widths.reduce(0, +) + 8 * CGFloat(labels.count - 1))) / 2
        let chosen = t > 0.19 && t < 0.97 ? 2 : 0
        var chosenCentre: CGFloat = 0
        for (i, label) in labels.enumerated() {
            let selected = i == chosen
            ctx.wnPill(selected ? c.accent : c.control, x, 102, widths[i], 24)
            ctx.wnCentredText(label, x + widths[i] / 2, 114, 11, selected ? c.onAccent : c.onControl)
            if i == 2 { chosenCentre = x + widths[i] / 2 }
            x += widths[i] + 8
        }
        let k = demoEase(demoSeg(t, 0.04, 0.14))
        ctx.wnFinger(c, demoMix(250, chosenCentre, k), demoMix(130, 114, k),
                   visible: demoSeg(t, 0.02, 0.06) * (1 - demoSeg(t, 0.30, 0.36)),
                   tap: demoSeg(t, 0.16, 0.22))
    }

    // MARK: Queue swipe

    static func queueSwipe(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let swipe = demoEase(demoSeg(t, 0.18, 0.40)) * (1 - demoEase(demoSeg(t, 0.46, 0.56)))
        let moved = t < 0.96 ? demoEase(demoSeg(t, 0.58, 0.74)) : 0
        // Fades out and back in around the loop's restart, so the rows never jump.
        let shown: CGFloat = t < 0.92 ? 1 : (t < 0.96 ? 1 - demoSeg(t, 0.92, 0.96) : demoSeg(t, 0.96, 1))
        let swipedY = demoMix(52, 14, moved)
        func row(_ index: Int, _ y: CGFloat, _ dx: CGFloat, marked: Bool) {
            ctx.wnPill(c.panel.wnFade(shown), 20 + dx, y, 240, 32, radius: 10)
            ctx.wnCover(c, index, 26 + dx, y + 4, 24, radius: 5, alpha: shown)
            ctx.wnSongLines(c, demoSongs[index], 58 + dx, y + 3.5, titleSize: 10.5, maxWidth: 160, alpha: shown)
            ctx.wnPill(c.inkSoft.wnFade(0.6 * shown), 236 + dx, y + 12, 14, 2.2)
            ctx.wnPill(c.inkSoft.wnFade(0.6 * shown), 236 + dx, y + 18, 14, 2.2)
            if marked { ctx.wnPill(c.accent.wnFade(shown), 20 + dx, y + 8, 3, 16) }
        }
        row(3, demoMix(14, 52, moved), 0, marked: false)
        row(5, 90, 0, marked: false)
        if swipe > 0.01 {
            ctx.wnPill(c.accent.wnFade(shown), 20, swipedY, 240, 32, radius: 10)
            ctx.wnIcon("text.line.first.and.arrowtriangle.forward", 38, swipedY + 16, 18, c.onAccent.wnFade(shown))
            ctx.wnText(demoText("Play next"), 52, swipedY + 9.5, 10, c.onAccent.wnFade(shown), bold: true, maxWidth: 100)
        }
        row(4, swipedY, swipe * 120, marked: t > 0.5 && t < 0.96)
        ctx.wnFinger(c, 70 + swipe * 120, 68,
                   visible: demoSeg(t, 0.06, 0.10) * (1 - demoSeg(t, 0.42, 0.48)),
                   tap: demoSeg(t, 0.12, 0.16))
    }

    // MARK: Lyrics

    /// Sample lyrics written for the demo. Four lines that repeat, so the loop's end matches its start.
    private static let lyricLines = [
        "City lights are fading slow",
        "I can hear the river call",
        "Hold the moment, let it glow",
        "Every echo finds its home",
    ]

    static func lyrics(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let beat = t * 4
        let line = floor(beat)
        let within = beat - line
        let scroll = line + demoEase(demoSeg(within, 0, 0.15))
        let sung = Int(line) + 1
        for i in -2 ... 8 {
            let y = 66 + (CGFloat(i) - 1 - scroll) * 30
            if y < -12 || y > DemoBox.height + 12 { continue }
            let words = lyricLines[((i % 4) + 4) % 4]
            let active = i == sung
            let size: CGFloat = active ? 14 : 11
            let font = Font.system(size: size, weight: active ? .bold : .semibold)
            if active {
                let dim = ctx.resolve(Text(verbatim: words).font(font).foregroundColor(c.ink.wnFade(0.3)))
                let lit = ctx.resolve(Text(verbatim: words).font(font).foregroundColor(c.accent))
                let w = dim.measure(in: CGSize(width: 1000, height: 100)).width
                let left = (DemoBox.width - w) / 2
                ctx.draw(dim, at: CGPoint(x: DemoBox.width / 2, y: y), anchor: .center)
                // The words light up from the left as they are sung.
                let fill = demoSeg(within, 0.15, 0.95)
                var clipped = ctx
                clipped.clip(to: Path(CGRect(x: left, y: y - size, width: w * fill, height: size * 2)))
                clipped.draw(lit, at: CGPoint(x: DemoBox.width / 2, y: y), anchor: .center)
            } else {
                let nearMiddle = min(1, max(0, 1 - abs(y - 66) / 90))
                ctx.draw(ctx.resolve(Text(verbatim: words).font(font).foregroundColor(c.inkSoft.wnFade(nearMiddle))),
                         at: CGPoint(x: DemoBox.width / 2, y: y), anchor: .center)
            }
        }
    }

    // MARK: Equalizer

    private static let gains: [CGFloat] = [0.25, 0.35, 0.3, 0.05, -0.1, -0.15, 0, 0.2, 0.35, 0.3]
    /// The ten bands' frequencies, as the equalizer labels them.
    private static let bands = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    static func equalizer(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let dragged = 3
        let lift = demoEase(demoSeg(t, 0.20, 0.45)) * (1 - demoEase(demoSeg(t, 0.86, 0.96)))
        func gain(_ band: Int) -> CGFloat { band == dragged ? demoMix(gains[band], 0.8, lift) : gains[band] }
        func bandX(_ band: Int) -> CGFloat { 32 + CGFloat(band) * 24 }
        func bandY(_ band: Int) -> CGFloat { 58 - gain(band) * 38 }
        var curve = Path()
        for band in 0 ..< 10 {
            ctx.wnPill(c.line, bandX(band) - 1.5, 14, 3, 88)
            ctx.wnCentredText(bands[band], bandX(band), 118, 8, c.inkSoft, bold: false)
            if band == 0 {
                curve.move(to: CGPoint(x: bandX(band), y: bandY(band)))
            } else {
                let mid = (bandX(band - 1) + bandX(band)) / 2
                curve.addCurve(to: CGPoint(x: bandX(band), y: bandY(band)),
                               control1: CGPoint(x: mid, y: bandY(band - 1)),
                               control2: CGPoint(x: mid, y: bandY(band)))
            }
        }
        ctx.stroke(curve, with: .color(c.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        let dragging = lift > 0 && t < 0.5
        for band in 0 ..< 10 {
            let radius: CGFloat = band == dragged && dragging ? 8 : 6
            ctx.wnCircle(c.accent, bandX(band), bandY(band), radius)
            ctx.wnCircle(c.panel, bandX(band), bandY(band), radius - 3)
        }
        ctx.wnFinger(c, bandX(dragged), bandY(dragged),
                   visible: demoSeg(t, 0.06, 0.10) * (1 - demoSeg(t, 0.50, 0.56)),
                   tap: demoSeg(t, 0.12, 0.16))
    }

    // MARK: Trending

    static func trending(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let opened = t > 0.62 && t < 0.95
        ctx.wnText(demoText("Trending"), 20, 4, 13, c.ink, bold: true, maxWidth: 200)
        if opened { ctx.wnCircle(c.accent.wnFade(0.18), 250, 13, 13) }
        ctx.wnIcon("arrow.right", 250, 13, 16, opened ? c.accent : c.ink)
        for i in 0 ..< 3 {
            let shown = demoEaseOut(demoSeg(t, 0.08 + CGFloat(i) * 0.08, 0.28 + CGFloat(i) * 0.08)) * (1 - demoSeg(t, 0.94, 0.99))
            guard shown > 0 else { continue }
            let y = 30 + CGFloat(i) * 34
            let dx = (1 - shown) * 30
            ctx.wnPill(c.panel.wnFade(shown), 16 + dx, y - 2, 248, 32, radius: 10)
            ctx.wnCentredText("\(i + 1)", 28 + dx, y + 14, 12, c.accent.wnFade(shown))
            ctx.wnCover(c, i + 3, 40 + dx, y + 1, 26, radius: 6, alpha: shown)
            ctx.wnSongLines(c, demoSongs[(i + 3) % demoSongs.count], 74 + dx, y + 2, titleSize: 10.5, maxWidth: 150, alpha: shown)
            ctx.wnIcon("chart.line.uptrend.xyaxis", 246 + dx, y + 14, 14, c.accent.wnFade(shown * (1 - CGFloat(i) * 0.25)))
        }
        let k = demoEase(demoSeg(t, 0.46, 0.56))
        ctx.wnFinger(c, demoMix(200, 250, k), demoMix(120, 13, k),
                   visible: demoSeg(t, 0.44, 0.48) * (1 - demoSeg(t, 0.74, 0.80)),
                   tap: demoSeg(t, 0.58, 0.64),
                   // The arrow sits at the top edge of the box: a smaller finger, and a still frame
                   // just after the tap, keep its ring inside the box.
                   size: 10)
    }

    // MARK: Keeps playing

    static func keepsPlaying(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let reset = 1 - demoSeg(t, 0.94, 0.99)
        let carriedOn = t > 0.40 && t < 0.97
        func row(_ song: DemoSong, _ coverIndex: Int, _ y: CGFloat, current: Bool, alpha: CGFloat) {
            ctx.wnCover(c, coverIndex, 24, y, 20, radius: 4, alpha: alpha)
            ctx.wnSongLines(c, song, 52, y - 0.5, titleSize: 10, maxWidth: 170, alpha: alpha,
                          titleColor: current ? c.accent : c.ink)
            if current { ctx.wnPlayingBars(c, 238, y + 4, t, alpha: alpha) }
        }
        ctx.wnText(demoText("Queue"), 20, 0, 10.5, c.ink, bold: true)
        // The album: its last song is playing.
        row(demoSongs[0], 0, 16, current: false, alpha: 0.6)
        row(demoSongs[1], 0, 40, current: !carriedOn, alpha: 1)
        let progress = carriedOn ? 1 : demoSeg(t, 0.05, 0.38)
        ctx.wnPill(c.line, 52, 63, 180, 2)
        ctx.wnPill(c.accent, 52, 63, 180 * progress, 2)
        // Similar songs join the end and the next one starts.
        ctx.wnText(demoText("Similar songs"), 24, 68, 8.5, c.accent.wnFade(demoSeg(t, 0.34, 0.40) * reset), bold: true)
        for i in 0 ..< 2 {
            let shown = demoEaseOut(demoSeg(t, 0.36 + CGFloat(i) * 0.06, 0.48 + CGFloat(i) * 0.06)) * reset
            guard shown > 0 else { continue }
            let index = i == 0 ? 2 : 5
            row(demoSongs[index], index, 84 + CGFloat(i) * 24 + (1 - shown) * 10, current: i == 0 && carriedOn, alpha: shown)
        }
    }

    // MARK: Accounts

    /// Sample accounts.
    static let accountNames = ["Alex", "Maya"]
    static let accountHandles = ["@alexplays", "@mayamusic"]

    static func accounts(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let current = t > 0.50 && t < 0.97 ? 1 : 0
        let pop = current == 1 ? demoOvershoot(demoSeg(t, 0.50, 0.58)) : 1
        func colours(_ who: Int) -> (Color, Color) { who == 0 ? (c.accent, c.onAccent) : (c.control, c.onControl) }
        // The current account.
        ctx.wnPill(c.panel, 20, 8, 240, 44, radius: 12)
        let (bg, fg) = colours(current)
        ctx.wnAvatar(String(accountNames[current].prefix(1)), 42, 30, 14 * pop, bg, fg)
        ctx.wnText(accountNames[current], 64, 15, 11, c.ink, bold: true)
        ctx.wnText(accountHandles[current], 64, 31, 9, c.inkSoft)
        ctx.wnIcon("chevron.down", 244, 30, 14, c.inkSoft)
        // The accounts kept on this phone.
        let sheet = demoEaseOut(demoSeg(t, 0.22, 0.32)) * (1 - demoSeg(t, 0.62, 0.70))
        if sheet > 0 {
            let dy = (1 - sheet) * 12
            ctx.wnPill(c.panel.wnFade(sheet), 20, 58 + dy, 240, 72, radius: 12)
            ctx.wnText(demoText("Accounts"), 32, 62 + dy, 8.5, c.inkSoft.wnFade(sheet), bold: true, maxWidth: 210)
            for who in 0 ..< 2 {
                let cy = 86 + CGFloat(who) * 26 + dy
                let (rowBg, rowFg) = colours(who)
                ctx.wnAvatar(String(accountNames[who].prefix(1)), 42, cy, 10, rowBg.wnFade(sheet), rowFg.wnFade(sheet))
                ctx.wnText(accountNames[who], 60, cy - 7, 10.5, c.ink.wnFade(sheet), bold: true)
                if who == current { ctx.wnIcon("checkmark", 244, cy, 14, c.accent.wnFade(sheet)) }
            }
        }
        let toCard = demoEase(demoSeg(t, 0.06, 0.14))
        let toMaya = demoEase(demoSeg(t, 0.34, 0.44))
        ctx.wnFinger(c, demoMix(demoMix(220, 150, toCard), 150, toMaya),
                   demoMix(demoMix(120, 30, toCard), 112, toMaya),
                   visible: demoSeg(t, 0.04, 0.08) * (1 - demoSeg(t, 0.58, 0.64)),
                   tap: t < 0.34 ? demoSeg(t, 0.16, 0.22) : demoSeg(t, 0.46, 0.52))
    }

    // MARK: Player designs

    static func playerDesigns(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let cx: CGFloat = 140, cy: CGFloat = 48
        let names = [demoText("Classic"), demoText("Ring"), demoText("Record"), demoText("Cassette"), demoText("Radio")]
        let step = min(4, Int(t * 5))
        let within = t * 5 - CGFloat(step)
        let change = demoEase(demoSeg(within, 0, 0.18))
        let previous = (step + 4) % 5
        let spin = Double(t) * 720
        func design(_ which: Int, _ alpha: CGFloat, _ grow: CGFloat) {
            guard alpha > 0 else { return }
            var layer = ctx
            layer.translateBy(x: cx, y: cy)
            layer.scaleBy(x: grow, y: grow)
            layer.translateBy(x: -cx, y: -cy)
            switch which {
            case 0: layer.wnCover(c, 0, cx - 35, cy - 35, 70, radius: 12, alpha: alpha)
            case 1: ringDesign(&layer, c, cx, cy, spin, alpha)
            case 2: recordDesign(&layer, c, cx, cy, spin, alpha)
            case 3: cassetteDesign(&layer, c, cx, cy, spin, alpha)
            default: radioDesign(&layer, c, cx, cy, within, alpha)
            }
        }
        design(previous, 1 - change, 1 - 0.1 * change)
        design(step, change, 0.9 + 0.1 * change)
        ctx.wnCentredText(demoSongs[0].title, cx, 94, 10.5, c.ink)
        // The design's name, tapped to move on to the next one.
        let name = names[step]
        let width = ctx.wnTextWidth(name, 10, bold: true) + 24
        ctx.wnPill(c.accent, cx - width / 2, 106, width, 22)
        ctx.wnCentredText(name, cx, 117, 10, c.onAccent)
        ctx.wnFinger(c, cx, 117,
                   visible: demoSeg(within, 0.74, 0.80) * (1 - demoSeg(within, 0.95, 1)),
                   tap: demoSeg(within, 0.84, 0.92))
    }

    static let vinylBlack = Color(red: 0x15 / 255, green: 0x13 / 255, blue: 0x11 / 255)

    static func ringDesign(_ ctx: inout GraphicsContext, _ c: DemoColors, _ cx: CGFloat, _ cy: CGFloat,
                           _ spin: Double, _ alpha: CGFloat) {
        let (from, to) = c.covers[0]
        var layer = ctx
        layer.opacity = Double(alpha)
        layer.fill(Path(ellipseIn: CGRect(x: cx - 32, y: cy - 32, width: 64, height: 64)),
                   with: .linearGradient(Gradient(colors: [from, to]),
                                         startPoint: CGPoint(x: cx - 32, y: cy - 32),
                                         endPoint: CGPoint(x: cx + 32, y: cy + 32)))
        layer.wnIcon("music.note", cx, cy, 14, .white.opacity(0.55))
        layer.wnRing(c.line, cx, cy, 40, width: 3)
        layer.wnArc(c.accent, cx, cy, 40, sweep: 110 + spin.truncatingRemainder(dividingBy: 360) / 6, width: 3)
    }

    static func recordDesign(_ ctx: inout GraphicsContext, _ c: DemoColors, _ cx: CGFloat, _ cy: CGFloat,
                             _ spin: Double, _ alpha: CGFloat) {
        var layer = ctx
        layer.opacity = Double(alpha)
        layer.wnCircle(vinylBlack, cx, cy, 42)
        layer.wnRing(.white.opacity(0.08), cx, cy, 34, width: 1)
        layer.wnRing(.white.opacity(0.08), cx, cy, 26, width: 1)
        var label = layer
        label.translateBy(x: cx, y: cy)
        label.rotate(by: .degrees(spin))
        label.translateBy(x: -cx, y: -cy)
        let (from, to) = c.covers[0]
        label.fill(Path(ellipseIn: CGRect(x: cx - 15, y: cy - 15, width: 30, height: 30)),
                   with: .linearGradient(Gradient(colors: [from, to]),
                                         startPoint: CGPoint(x: cx - 15, y: cy - 15),
                                         endPoint: CGPoint(x: cx + 15, y: cy + 15)))
        label.wnIcon("music.note", cx, cy - 7, 8, .white.opacity(0.6))
        layer.wnCircle(vinylBlack, cx, cy, 2.5)
    }

    static func cassetteDesign(_ ctx: inout GraphicsContext, _ c: DemoColors, _ cx: CGFloat, _ cy: CGFloat,
                               _ spin: Double, _ alpha: CGFloat) {
        var layer = ctx
        layer.opacity = Double(alpha)
        let (from, to) = c.covers[0]
        layer.fill(Path(roundedRect: CGRect(x: cx - 52, y: cy - 32, width: 104, height: 64), cornerRadius: 8),
                   with: .linearGradient(Gradient(colors: [from, to]),
                                         startPoint: CGPoint(x: cx - 52, y: cy - 32),
                                         endPoint: CGPoint(x: cx + 52, y: cy + 32)))
        layer.wnPill(c.panel, cx - 38, cy - 18, 76, 28, radius: 14)
        for side in [CGFloat(-1), 1] {
            let rx = cx + side * 20, ry = cy - 4
            layer.wnCircle(c.ink.wnFade(0.75), rx, ry, 10)
            layer.wnCircle(c.panel, rx, ry, 4)
            for spoke in 0 ..< 3 {
                var reel = layer
                reel.translateBy(x: rx, y: ry)
                reel.rotate(by: .degrees(spin + Double(spoke) * 120))
                var line = Path()
                line.move(to: .zero)
                line.addLine(to: CGPoint(x: 0, y: -8))
                reel.stroke(line, with: .color(c.panel), lineWidth: 1.5)
            }
        }
    }

    static let radioWalnut = Color(red: 0x5B / 255, green: 0x3A / 255, blue: 0x24 / 255)
    static let radioGlass = Color(red: 1, green: 0xE3 / 255, blue: 0xA6 / 255)
    static let radioNeedle = Color(red: 0xD7 / 255, green: 0x26 / 255, blue: 0x1E / 255)

    /// A small tabletop radio: the cover in its window, a grille, and the dial's needle sweeping along.
    static func radioDesign(_ ctx: inout GraphicsContext, _ c: DemoColors, _ cx: CGFloat, _ cy: CGFloat,
                            _ sweep: CGFloat, _ alpha: CGFloat) {
        var layer = ctx
        layer.opacity = Double(alpha)
        let body = c.accent.mixed(with: radioWalnut, 0.55)
        layer.wnPill(.black.opacity(0.25), cx - 50, cy + 30, 12, 5, radius: 2)
        layer.wnPill(.black.opacity(0.25), cx + 38, cy + 30, 12, 5, radius: 2)
        layer.wnPill(body, cx - 56, cy - 36, 112, 68, radius: 10)
        layer.wnCover(c, 0, cx - 48, cy - 29, 38, radius: 5)
        // Speaker grille.
        var y = cy - 25
        var row = 0
        while y < cy + 6 {
            var x = cx + 2 + (row % 2 == 0 ? 2.5 : 5)
            while x < cx + 48 {
                layer.wnCircle(.black.opacity(0.45), x, y, 1.4)
                x += 5
            }
            y += 4.4
            row += 1
        }
        // Dial with its needle following the song.
        layer.wnPill(radioGlass, cx - 48, cy + 14, 96, 12, radius: 3)
        for i in 0 ... 10 {
            let tx = cx - 42 + 84 * CGFloat(i) / 10
            let len: CGFloat = i % 2 == 0 ? 4 : 2.5
            var tick = Path()
            tick.move(to: CGPoint(x: tx, y: cy + 23 - len))
            tick.addLine(to: CGPoint(x: tx, y: cy + 23))
            layer.stroke(tick, with: .color(c.ink.opacity(0.6)), lineWidth: 0.8)
        }
        let nx = cx - 42 + 84 * (0.15 + 0.7 * min(1, max(0, sweep)))
        var needle = Path()
        needle.move(to: CGPoint(x: nx, y: cy + 15.5))
        needle.addLine(to: CGPoint(x: nx, y: cy + 24.5))
        layer.stroke(needle, with: .color(radioNeedle), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    // MARK: Blaze Together

    static func together(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let code = Array("K7Q2")
        let listeners = ["Alex", "Maya", "Sam"]
        let reset = 1 - demoSeg(t, 0.94, 0.99)
        ctx.wnIcon("person.2.fill", 28, 13, 16, c.accent)
        ctx.wnText("Blaze Together", 42, 5, 12, c.ink, bold: true)
        // The room code.
        ctx.wnText(demoText("Room code"), 20, 26, 8.5, c.inkSoft, bold: true, maxWidth: 120)
        for (i, char) in code.enumerated() {
            ctx.wnPill(c.control, 20 + CGFloat(i) * 30, 38, 26, 30, radius: 8)
            ctx.wnCentredText(String(char), 33 + CGFloat(i) * 30, 53, 14, c.onControl)
        }
        // What is playing for everyone.
        ctx.wnSongLines(c, demoSongs[2], 20, 78, titleSize: 10, maxWidth: 118)
        let together = demoSeg(t, 0.55, 0.60) * reset
        if together > 0 { ctx.wnPlayingBars(c, 122, 78, t, alpha: together) }
        // Friends joining.
        let faces: [(Color, Color)] = [(c.accent, c.onAccent), (c.control, c.onControl), (c.ink.wnFade(0.8), c.panel)]
        ctx.wnText(demoText("Listeners"), 156, 26, 8.5, c.inkSoft, bold: true, maxWidth: 110)
        for (i, name) in listeners.enumerated() {
            let join = demoSeg(t, 0.15 + CGFloat(i) * 0.12, 0.25 + CGFloat(i) * 0.12) * reset
            guard join > 0 else { continue }
            let x = 174 + CGFloat(i) * 36
            let (bg, fg) = faces[i]
            ctx.wnAvatar(String(name.prefix(1)), x, 56, 14 * demoOvershoot(join), bg, fg)
            if i == 0 { ctx.wnRing(c.accent.wnFade(join), x, 56, 17, width: 1.6) }
            ctx.wnCentredText(name, x, 80, 8.5, c.inkSoft.wnFade(join), bold: false)
        }
        // One position for everyone.
        let progress = 0.2 + 0.5 * demoSeg(t, 0.55, 1)
        ctx.wnPill(c.line, 20, 112, 240, 3)
        ctx.wnPill(c.accent.wnFade(0.4 + 0.6 * together), 20, 112, 240 * progress, 3)
        // Everyone's place in the song, on the same spot.
        for i in listeners.indices {
            let mark = demoSeg(t, 0.15 + CGFloat(i) * 0.12, 0.25 + CGFloat(i) * 0.12) * reset
            if mark > 0 { ctx.wnCircle(faces[i].0.wnFade(mark), 20 + 240 * progress, 113.5, 6 - CGFloat(i) * 1.5) }
        }
        let k = demoEase(demoSeg(t, 0.03, 0.10))
        ctx.wnFinger(c, demoMix(150, 78, k), demoMix(120, 53, k),
                   visible: demoSeg(t, 0.02, 0.05) * (1 - demoSeg(t, 0.20, 0.26)),
                   tap: demoSeg(t, 0.10, 0.16))
    }

    // MARK: Local music

    static func localMusic(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        // Folder names as a phone's storage has them.
        let folders = ["Music", "Download", "Recordings"]
        let files = [5, 1, 3, 0]
        // The folder list slides away to the left, the folder's songs come in from the right.
        let dx = -DemoBox.width * (demoEase(demoSeg(t, 0.30, 0.40)) - demoEase(demoSeg(t, 0.90, 0.98)))
        ctx.wnText(demoText("Folders"), 20 + dx, 4, 11, c.ink, bold: true)
        for (i, name) in folders.enumerated() {
            let y = 24 + CGFloat(i) * 34
            ctx.wnPill(c.panel, 20 + dx, y, 240, 30, radius: 10)
            ctx.wnIcon("folder.fill", 38 + dx, y + 15, 18, c.accent)
            ctx.wnText(name, 56 + dx, y + 8, 10.5, c.ink, bold: true)
            ctx.wnIcon("chevron.right", 246 + dx, y + 15, 12, c.inkSoft)
        }
        let fx = dx + DemoBox.width
        if fx < DemoBox.width {
            ctx.wnIcon("chevron.left", 27 + fx, 11, 12, c.ink)
            ctx.wnText(folders[0], 40 + fx, 4, 11, c.ink, bold: true)
            let started = t > 0.54 && t < 0.97
            for (i, songIndex) in files.enumerated() {
                let y = 24 + CGFloat(i) * 27
                let current = i == 0 && started
                ctx.wnCover(c, songIndex, 20 + fx, y, 22, radius: 5)
                ctx.wnSongLines(c, demoSongs[songIndex], 50 + fx, y + 0.5, titleSize: 10, maxWidth: 170,
                              titleColor: current ? c.accent : c.ink)
                if current { ctx.wnPlayingBars(c, 238 + fx, y + 5, t) }
            }
        }
        let toFolder = demoEase(demoSeg(t, 0.08, 0.18))
        let toSong = demoEase(demoSeg(t, 0.40, 0.47))
        ctx.wnFinger(c, demoMix(demoMix(220, 140, toFolder), 140, toSong),
                   demoMix(demoMix(122, 39, toFolder), 35, toSong),
                   visible: demoSeg(t, 0.06, 0.10) * (1 - demoSeg(t, 0.62, 0.68)),
                   tap: t < 0.38 ? demoSeg(t, 0.20, 0.26) : demoSeg(t, 0.48, 0.54))
    }

    // MARK: Look & Feel

    /// Colour choices as Look & Feel offers them: the song's own colour first, then fixed seeds.
    private static let seeds: [Color] = [
        Color(red: 1.0, green: 0.655, blue: 0.149),
        Color(red: 0.259, green: 0.647, blue: 0.961),
        Color(red: 0.671, green: 0.278, blue: 0.737),
        Color(red: 0.4, green: 0.733, blue: 0.416),
    ]

    static func lookAndFeel(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let swatches = [c.accent] + seeds
        let back = demoSeg(t, 0.95, 1)
        var accent = swatches[0].mixed(with: swatches[2], Double(demoSeg(t, 0.28, 0.36)))
            .mixed(with: swatches[3], Double(demoSeg(t, 0.54, 0.62)))
        accent = accent.mixed(with: swatches[0], Double(back))
        let pureBlack = demoSeg(t, 0.76, 0.84) * (1 - back)
        let chosen = t < 0.28 || t >= 0.95 ? 0 : (t < 0.54 ? 2 : 3)
        // The live preview.
        let screen = c.panel.mixed(with: .black, Double(pureBlack))
        let onScreen = c.ink.mixed(with: .white, Double(pureBlack))
        let preview = Path(roundedRect: CGRect(x: 24, y: 6, width: 82, height: 120), cornerRadius: 12)
        ctx.fill(preview, with: .color(screen))
        ctx.stroke(preview, with: .color(c.line), lineWidth: 1)
        ctx.wnText("Blazify", 32, 12, 8, onScreen, bold: true)
        for i in 0 ..< 4 {
            ctx.wnCover(c, i, 32 + CGFloat(i % 2) * 34, 28 + CGFloat(i / 2) * 32, 28, radius: 5)
        }
        ctx.wnPill(accent, 28, 96, 74, 24, radius: 8)
        ctx.wnCover(c, 0, note: false, 31, 99, 18, radius: 4)
        ctx.wnPill(.white.opacity(0.8), 53, 104, 30, 3.5)
        ctx.wnPill(.white.opacity(0.55), 53, 111, 20, 3)
        ctx.wnIcon("play.fill", 93, 108, 12, .white)
        // The choices.
        ctx.wnText(demoText("Look & Feel"), 122, 8, 12, c.ink, bold: true, maxWidth: 150)
        for (i, colour) in swatches.enumerated() {
            let x = 134 + CGFloat(i) * 28
            ctx.wnCircle(colour, x, 44, 11)
            if i == chosen { ctx.wnRing(c.ink, x, 44, 14.5, width: 2) }
        }
        ctx.wnText(demoText("Pure black"), 122, 69, 9.5, c.ink, maxWidth: 96)
        ctx.wnPill(c.control.mixed(with: c.accent, Double(pureBlack)), 222, 68, 30, 16)
        ctx.wnCircle(c.onControl.mixed(with: c.onAccent, Double(pureBlack)), 230 + 14 * pureBlack, 76, 6)
        let toBlue = demoEase(demoSeg(t, 0.14, 0.22))
        let toPurple = demoEase(demoSeg(t, 0.40, 0.48))
        let toSwitch = demoEase(demoSeg(t, 0.62, 0.70))
        ctx.wnFinger(c, demoMix(demoMix(demoMix(250, 190, toBlue), 218, toPurple), 237, toSwitch),
                   demoMix(demoMix(demoMix(122, 44, toBlue), 44, toPurple), 76, toSwitch),
                   visible: demoSeg(t, 0.12, 0.16) * (1 - demoSeg(t, 0.84, 0.90)),
                   tap: t < 0.40 ? demoSeg(t, 0.22, 0.28) : (t < 0.62 ? demoSeg(t, 0.48, 0.54) : demoSeg(t, 0.70, 0.76)))
    }

    // MARK: Video Art

    static let videoDark = Color(red: 0x0E / 255, green: 0x0B / 255, blue: 0x14 / 255)

    static func videoArt(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let on = demoEase(demoSeg(t, 0.24, 0.40)) * (1 - demoEase(demoSeg(t, 0.90, 0.98)))
        let classic = demoText("Classic"), video = demoText("Video Art")
        var card = ctx
        card.clip(to: Path(roundedRect: CGRect(x: 20, y: 4, width: 240, height: 124), cornerRadius: 14))
        // The Classic player.
        card.fill(Path(CGRect(x: 20, y: 4, width: 240, height: 124)), with: .color(c.panel))
        card.wnCover(c, 1, 184, 34, 56, radius: 10)
        // The video: moving light over a dark picture.
        if on > 0 {
            card.fill(Path(CGRect(x: 20, y: 4, width: 240, height: 124)), with: .color(videoDark.wnFade(on)))
            for k in 0 ..< 3 {
                let a = t * 2 * .pi + CGFloat(k) * 2.1
                let centre = CGPoint(x: 140 + 80 * sin(a), y: 60 + 30 * cos(a * 1.3))
                let r = 48 + CGFloat(k) * 10
                card.fill(Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2)),
                          with: .radialGradient(Gradient(colors: [c.covers[k].0.wnFade(0.75 * on), .clear]),
                                                center: centre, startRadius: 0, endRadius: r))
            }
            card.fill(Path(CGRect(x: 20, y: 60, width: 240, height: 68)),
                      with: .linearGradient(Gradient(colors: [.clear, Color.black.wnFade(0.55 * on)]),
                                            startPoint: CGPoint(x: 0, y: 60), endPoint: CGPoint(x: 0, y: 128)))
        }
        // Design choice at the top.
        let chosen = t > 0.22 && t < 0.94
        var x: CGFloat = 30
        for (i, name) in [classic, video].enumerated() {
            let selected = (i == 1) == chosen
            let width = ctx.wnTextWidth(name, 8.5, bold: true) + 16
            let fill = selected ? c.accent : c.control.mixed(with: .black, Double(on) * 0.35)
            ctx.wnPill(fill, x, 12, width, 18)
            ctx.wnCentredText(name, x + width / 2, 21, 8.5, selected ? c.onAccent : c.onControl.mixed(with: .white, Double(on)))
            x += width + 6
        }
        // The song and its place, light over the video.
        let words = c.ink.mixed(with: .white, Double(on))
        let soft = c.inkSoft.mixed(with: .white, Double(on)).opacity(0.8 + 0.2 * Double(1 - on))
        ctx.wnText(demoSongs[1].title, 32, 88, 11, words, bold: true, maxWidth: 140)
        ctx.wnText(demoSongs[1].artist, 32, 103, 9, soft, maxWidth: 140)
        ctx.wnPill(soft.opacity(0.4), 32, 119, 216, 2.5)
        ctx.wnPill(words, 32, 119, 216 * (0.3 + 0.4 * t), 2.5)
        let videoChip = 30 + ctx.wnTextWidth(classic, 8.5, bold: true) + 16 + 6 + (ctx.wnTextWidth(video, 8.5, bold: true) + 16) / 2
        let k = demoEase(demoSeg(t, 0.04, 0.12))
        ctx.wnFinger(c, demoMix(200, videoChip, k), demoMix(110, 21, k),
                   visible: demoSeg(t, 0.02, 0.06) * (1 - demoSeg(t, 0.30, 0.36)),
                   tap: demoSeg(t, 0.14, 0.20))
    }

    // MARK: Cast

    static func cast(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        // Sample devices on the same network.
        let devices = ["Living room TV", "Bedroom speaker"]
        let casting = t > 0.50 && t < 0.96
        // The player.
        ctx.wnPill(c.panel, 20, 8, 240, 44, radius: 12)
        ctx.wnCover(c, 4, 26, 14, 32, radius: 6)
        ctx.wnText(demoSongs[4].title, 66, 15, 11, c.ink, bold: true, maxWidth: 140)
        ctx.wnText(casting ? devices[0] : demoSongs[4].artist, 66, 31, 9.5, casting ? c.accent : c.inkSoft,
                 bold: casting, maxWidth: 140)
        ctx.wnIcon(casting ? "tv.fill" : "tv", 236, 30, 20, casting ? c.accent : c.ink)
        // The devices nearby.
        let sheet = demoEaseOut(demoSeg(t, 0.24, 0.34)) * (1 - demoSeg(t, 0.56, 0.64))
        if sheet > 0 {
            let dy = (1 - sheet) * 12
            ctx.wnPill(c.panel.wnFade(sheet), 20, 60 + dy, 240, 66, radius: 12)
            ctx.wnText(demoText("Cast"), 32, 64 + dy, 9, c.inkSoft.wnFade(sheet), bold: true)
            for (i, device) in devices.enumerated() {
                let cy = 89 + CGFloat(i) * 24 + dy
                ctx.wnIcon("tv", 40, cy, 16, c.ink.wnFade(sheet))
                ctx.wnText(device, 56, cy - 7, 10.5, c.ink.wnFade(sheet), bold: true, maxWidth: 180)
            }
        }
        let toButton = demoEase(demoSeg(t, 0.06, 0.16))
        let toDevice = demoEase(demoSeg(t, 0.34, 0.42))
        ctx.wnFinger(c, demoMix(demoMix(200, 236, toButton), 140, toDevice),
                   demoMix(demoMix(122, 30, toButton), 89, toDevice),
                   visible: demoSeg(t, 0.04, 0.08) * (1 - demoSeg(t, 0.56, 0.62)),
                   tap: t < 0.34 ? demoSeg(t, 0.18, 0.24) : demoSeg(t, 0.44, 0.50))
    }

    // MARK: Tap the icon

    static func tapIcon(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors, icon: String) {
        let barWidths: [CGFloat] = [120, 90, 60]
        let on = demoSeg(t, 0.30, 0.36) * (1 - demoSeg(t, 0.90, 0.95))
        let bounce = 1 + 0.08 * demoPress(demoSeg(t, 0.30, 0.40))
        ctx.wnCircle(c.control.mixed(with: c.accent, Double(on)), 140, 54, 30 * bounce)
        ctx.wnIcon(icon, 140, 54, 28, c.onControl.mixed(with: c.onAccent, Double(on)))
        for i in 0 ..< 3 {
            let shown = demoEaseOut(demoSeg(t, 0.40 + CGFloat(i) * 0.06, 0.52 + CGFloat(i) * 0.06)) * (1 - demoSeg(t, 0.90, 0.95))
            let width = barWidths[i]
            ctx.wnPill(c.line.wnFade(shown), 140 - width / 2, 98 + CGFloat(i) * 11 + (1 - shown) * 6, width, 6)
        }
        let k = demoEase(demoSeg(t, 0.06, 0.20))
        ctx.wnFinger(c, demoMix(222, 140, k), demoMix(124, 54, k),
                   visible: demoSeg(t, 0.04, 0.08) * (1 - demoSeg(t, 0.62, 0.68)),
                   tap: demoSeg(t, 0.26, 0.33))
    }
}
