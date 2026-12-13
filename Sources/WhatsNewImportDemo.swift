import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The Import playlist card's demo, as the real screen is.
extension WhatsNewDemos {
    /// The link that gets pasted: a made-up Spotify playlist.
    private static let importLink = "open.spotify.com/playlist/37i9dQ…"
    private static let importLogos = [
        "import_logo_spotify", "import_logo_applemusic", "import_logo_ytmusic",
        "import_logo_jiosaavn", "import_logo_deezer", "import_logo_gaana",
    ]
    private static let spotifyGreen = Color(hex: 0x1ED760)
    private static let tickInk = Color(hex: 0x2A1700)

    /// Import playlist as it is: the six apps' marks above one link field; a Spotify link goes in,
    /// its mark pops into the field and lifts out of the row, the finger taps Import. Then
    /// Blazify's flame fills with the amber wave while the songs come in beside it, each with its
    /// tick (one with a cross, as in a real import), and the tick lands on the flame at the end.
    static func playlistImport(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let w = DemoBox.width
        let h = DemoBox.height
        let title = demoText("Import playlist")
        let paste = demoText("Paste the link")
        let action = demoText("Import")
        let reset = 1 - demoSeg(t, 0.95, 0.99)
        ctx.wnPill(c.raised, 0, 0, w, h, radius: 12)

        // ---- First the dialog: the apps, the field, the link going in, Import.
        let first = 1 - demoSeg(t, 0.40, 0.46)
        if first > 0 {
            let typed = demoEase(demoSeg(t, 0.10, 0.22))
            let found = demoOvershoot(demoSeg(t, 0.22, 0.30))
            // The row of marks; Spotify's lifts and the rest fade back once the link is read.
            let size: CGFloat = 18
            let step = size * 0.62
            let rowX = w / 2 - (size + step * 5) / 2
            for (i, logo) in importLogos.enumerated() {
                let picked = i == 0
                let scale = picked ? 1 + 0.22 * found : 1
                let lift = picked ? 3.5 * found : 0
                let a = (picked ? 1 : 1 - 0.65 * demoSeg(t, 0.22, 0.28)) * first
                roundMark(&ctx, logo, rowX + step * CGFloat(i) + size / 2, 16 - lift, size / 2 * scale, c.raised, a)
            }
            ctx.wnCentredText(title, w / 2, 38, 11, c.ink.wnFade(first))

            // The field and its Import button, joined with nearly square inner edges.
            let fy: CGFloat = 54
            let fh: CGFloat = 22
            let bw: CGFloat = 50
            let fw = w - 32 - bw - 3
            halfPill(&ctx, c.panel.wnFade(first), 16, fy, fw, fh, roundLeft: true)
            if found > 0 {
                roundMark(&ctx, importLogos[0], 28, fy + fh / 2, 6.5 * min(found, 1.15), c.panel, first)
            } else {
                ctx.wnIcon("link", 28, fy + fh / 2, 10, c.inkSoft.wnFade(first))
            }
            if typed <= 0 {
                ctx.wnText(paste, 38, fy + 6.5, 7.5, c.inkSoft.wnFade(first), maxWidth: fw - 30)
            } else {
                let shown = String(importLink.prefix(max(1, Int(CGFloat(importLink.count) * typed))))
                ctx.wnText(shown, 38, fy + 6.5, 7.5, c.ink.wnFade(first), maxWidth: fw - 30)
            }
            let bx = 16 + fw + 3
            let ready = demoSeg(t, 0.24, 0.28)
            let tap = demoPress(demoSeg(t, 0.32, 0.38))
            let button = (ready > 0.5 ? c.accent : c.line).wnFade(first * (1 - 0.15 * tap))
            halfPill(&ctx, button, bx, fy, bw, fh, roundLeft: false)
            ctx.wnCentredText(action, bx + bw / 2, fy + fh / 2, 7.5, (ready > 0.5 ? c.onAccent : c.inkSoft).wnFade(first))

            let k = demoEase(demoSeg(t, 0.26, 0.32))
            ctx.wnFinger(c, demoMix(250, bx + bw / 2, k), demoMix(118, fy + fh / 2, k),
                         visible: demoSeg(t, 0.25, 0.28) * (1 - demoSeg(t, 0.38, 0.42)),
                         tap: demoSeg(t, 0.32, 0.38))
        }

        // ---- Then the import: the filling flame on the left, the songs on the right.
        let second = demoSeg(t, 0.42, 0.48) * reset
        if second > 0 {
            let fill = demoEase(demoSeg(t, 0.46, 0.86))
            let done = demoSeg(t, 0.86, 0.90)
            let cx: CGFloat = 60
            let cy: CGFloat = 68
            let r: CGFloat = 36
            fillingFlame(&ctx, c, cx, cy, r, fill: fill, done: done, t: t, alpha: second)
            // The tick landing on the window's edge.
            let pop = demoOvershoot(demoSeg(t, 0.86, 0.92))
            if pop > 0 {
                ctx.wnCircle(c.raised.wnFade(second), cx + r * 0.72, cy + r * 0.72, 8.5 * pop)
                ctx.wnCircle(Blaze.amber.wnFade(second), cx + r * 0.72, cy + r * 0.72, 7 * pop)
                ctx.wnIcon("checkmark", cx + r * 0.72, cy + r * 0.72, 8 * pop, tickInk.wnFade(second))
            }

            // Songs arriving one after another, each with its cover and a tick or a cross.
            let listX: CGFloat = 116
            let rowH: CGFloat = 30
            for (i, song) in demoSongs.prefix(4).enumerated() {
                let arrive = demoEase(demoSeg(t, 0.50 + CGFloat(i) * 0.08, 0.56 + CGFloat(i) * 0.08))
                if arrive <= 0 { continue }
                // Older rows slide up as new ones come in, so three stay in view.
                let shift = demoEase(demoSeg(t, 0.74, 0.80)) * rowH
                let y = 20 + CGFloat(i) * rowH - shift + (1 - arrive) * 8
                let edge: CGFloat = y < 14 ? min(1, max(0, (y - 4) / 10)) : 1
                let a = arrive * second * edge
                if a <= 0 { continue }
                ctx.wnCover(c, i, listX, y, 22, radius: 5, alpha: a)
                ctx.wnSongLines(c, song, listX + 28, y + 2, titleSize: 8, maxWidth: 100, alpha: a)
                let settled = demoSeg(t, 0.54 + CGFloat(i) * 0.08, 0.58 + CGFloat(i) * 0.08)
                let markX = w - 20
                let markY = y + 11
                if settled <= 0 {
                    // Still being looked for.
                    ctx.wnArc(Blaze.amber.wnFade(a), markX, markY, 6, start: Double(t) * 2400, sweep: 260, width: 1.6)
                } else {
                    let s = demoOvershoot(settled)
                    let missing = i == 2
                    ctx.wnCircle((missing ? c.line : Blaze.amber).wnFade(a), markX, markY, 6.5 * s)
                    ctx.wnIcon(missing ? "xmark" : "checkmark", markX, markY, 7 * s,
                               (missing ? c.inkSoft : tickInk).wnFade(a))
                }
            }
        }
    }

    /// The field (round on the left) or the Import button (round on the right) in one shape, so a
    /// see-through colour has no darker strip where two shapes would overlap. The inner edge keeps
    /// a small corner, as in the dialog.
    private static func halfPill(_ ctx: inout GraphicsContext, _ color: Color, _ x: CGFloat, _ y: CGFloat,
                                 _ w: CGFloat, _ h: CGFloat, roundLeft: Bool) {
        let round = h / 2
        let inner = h * 0.14
        let shape = UnevenRoundedRectangle(cornerRadii: RectangleCornerRadii(
            topLeading: roundLeft ? round : inner,
            bottomLeading: roundLeft ? round : inner,
            bottomTrailing: roundLeft ? inner : round,
            topTrailing: roundLeft ? inner : round))
        ctx.fill(shape.path(in: CGRect(x: x, y: y, width: w, height: h)), with: .color(color))
    }

    /// One app's mark as a round coin with a thin ring of `ring` around it.
    private static func roundMark(_ ctx: inout GraphicsContext, _ logo: String, _ cx: CGFloat, _ cy: CGFloat,
                                  _ radius: CGFloat, _ ring: Color, _ alpha: CGFloat) {
        guard alpha > 0, radius > 0 else { return }
        ctx.wnCircle(ring.wnFade(alpha), cx, cy, radius + 1.2)
        var coin = ctx
        coin.opacity = Double(min(1, alpha))
        coin.clip(to: Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)))
        coin.wnPicture(logo, cx - radius, cy - radius, radius * 2, radius * 2)
    }

    /// The import's round window: dark, filling with the amber wave, the flame white under it.
    private static func fillingFlame(_ ctx: inout GraphicsContext, _ c: DemoColors,
                                     _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat,
                                     fill: CGFloat, done: CGFloat, t: CGFloat, alpha: CGFloat) {
        let level = 0.06 + 0.94 * fill
        let surfaceY = cy + r - level * 2 * r
        let amp = r * 0.09 * (1 - 0.65 * done)
        let phase = t * 2 * .pi * 6
        func wave(_ shift: CGFloat) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: cx - r, y: cy + r))
            var x = -r
            while x <= r {
                path.addLine(to: CGPoint(x: cx + x, y: surfaceY + sin(x / r * 3 + phase + shift) * amp))
                x += r / 20
            }
            path.addLine(to: CGPoint(x: cx + r, y: cy + r))
            path.closeSubpath()
            return path
        }
        let windowRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
        let window = Path(ellipseIn: windowRect)
        let front = wave(0)
        let a = Double(min(1, alpha))
        var inside = ctx
        inside.clip(to: window)
        inside.fill(Path(windowRect), with: .color(c.panel.wnFade(alpha)))
        inside.fill(wave(2), with: .linearGradient(
            Gradient(colors: [spotifyGreen.opacity(0.5 * a), spotifyGreen.opacity(0.3 * a)]),
            startPoint: CGPoint(x: cx, y: surfaceY), endPoint: CGPoint(x: cx, y: cy + r)))
        inside.fill(front, with: .linearGradient(
            Gradient(colors: [Blaze.amber.opacity(0.92 * a), Blaze.orange.opacity(0.95 * a)]),
            startPoint: CGPoint(x: cx, y: surfaceY), endPoint: CGPoint(x: cx, y: cy + r)))
        ctx.wnRing(c.line.wnFade(alpha), cx, cy, r, width: 1.2)
        let z = r * 1.43
        var flame = ctx
        flame.opacity = a
        flame.wnPicture("blaze_logo", cx - z / 2, cy - z / 2, z, z)
        var white = flame
        white.clip(to: front)
        white.wnPicture("blaze_logo_white", cx - z / 2, cy - z / 2, z, z)
        // Notes dripping in from the app's mark on the rim.
        let bx = cx - r * 0.74
        let by = cy - r * 0.74
        if done < 1 {
            for i in 0 ..< 3 {
                let p = (t * 5 + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                let e = demoEase(p)
                let na = sin(.pi * p) * (1 - done) * alpha
                ctx.wnIcon("music.note", bx + (cx - bx) * e * 0.75, by + (cy - by) * e * 0.9, 8, spotifyGreen.wnFade(na))
            }
        }
        roundMark(&ctx, importLogos[0], bx, by, 8, c.raised, alpha)
    }
}
