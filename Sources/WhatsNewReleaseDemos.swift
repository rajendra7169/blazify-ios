import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Real-screen demos for the 0.7.0 cards: Lyrics as a video, Wrapped, the year video and Report a
/// problem. One screen shows at a time and every word comes from the app's own strings.
extension WhatsNewDemos {
    /// Sample lyrics written for the demo, as in the lyrics demo.
    private static let lyricVideoLines = [
        "City lights are fading slow",
        "I can hear the river call",
        "Hold the moment, let it glow",
    ]

    /// The year a Wrapped belongs to: last year in January, this year otherwise.
    private static var wrappedYear: Int {
        let now = Date()
        let calendar = Calendar.current
        let year = calendar.component(.year, from: now)
        return calendar.component(.month, from: now) == 1 ? year - 1 : year
    }

    // MARK: Lyrics as a video

    /// The lyrics screen: a finger taps Make video, the editor comes up with the video big on the
    /// left and its words lighting up, the Looks row and the tool bar beside it; then Poster is
    /// picked and the words take the Poster style.
    static func lyricVideo(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let w = DemoBox.width
        let sources = demoText("Sources")
        let make = demoText("Make video")
        let looks = ["Cover", "Photos", "Poster", "Paper"].map { demoText($0) }
        let tools: [(String, String)] = [
            ("play.rectangle", demoText("Animation")),
            ("textformat", demoText("Font")),
            ("paintpalette", demoText("Colour")),
            ("timer", demoText("Length")),
        ]
        // At the end the editor goes first, then the lyrics come back.
        let reset = 1 - demoEase(demoSeg(t, 0.93, 0.96))
        // How far the editor has come up over the lyrics.
        let editor = demoEase(demoSeg(t, 0.30, 0.38)) * reset
        // The lyrics go first, so the two screens never show at once.
        let lyricsAlpha = min(1, (1 - demoEase(demoSeg(t, 0.25, 0.30))) + demoEase(demoSeg(t, 0.96, 0.99)))
        let sw = ctx.wnTextWidth(sources, 8, bold: true) + 26
        let mw0 = ctx.wnTextWidth(make, 8, bold: true) + 26
        let capsLeft = (w - sw - mw0 - 6) / 2
        let makeX = capsLeft + sw + 6 + mw0 / 2

        // The lyrics screen, with the Sources and Make video capsules at the top.
        if lyricsAlpha > 0 {
            let capsule = c.control.wnFade(lyricsAlpha)
            let onCapsule = c.onControl.wnFade(lyricsAlpha)
            ctx.wnPill(capsule, capsLeft, 6, sw, 18)
            ctx.wnIcon("quote.bubble", capsLeft + 10, 15, 10, onCapsule)
            ctx.wnText(sources, capsLeft + 18, 9.5, 8, onCapsule, bold: true)
            let mx = capsLeft + sw + 6
            let pressMake = demoPress(demoSeg(t, 0.17, 0.24))
            ctx.wnPill(capsule, mx - pressMake, 6 - pressMake * 0.5, mw0 + pressMake * 2, 18 + pressMake)
            ctx.wnIcon("film", mx + 10, 15, 10, onCapsule)
            ctx.wnText(make, mx + 18, 9.5, 8, onCapsule, bold: true)
            for (i, line) in lyricVideoLines.enumerated() {
                let active = i == 1
                let tint = active ? c.ink : c.inkSoft.wnFade(0.45)
                ctx.wnCentredText(line, w / 2, 48 + CGFloat(i) * 28, active ? 14 : 11, tint.wnFade(lyricsAlpha))
            }
        }

        if editor > 0 {
            let lift = (1 - editor) * 40
            let chosen = (t > 0.60 && t < 0.97) ? 2 : 0
            let k = demoEase(demoSeg(t, 0.60, 0.66))
            let sung = demoSeg(t, 0.40, 0.94)

            // The video, big, with its words.
            lyricPreview(&ctx, c, k: k, sung: sung, x: 20, y: 4 + lift, w: 68, h: 122, alpha: editor)

            // Make video, top right.
            let mw = ctx.wnTextWidth(make, 8, bold: true) + 20
            ctx.wnPill(c.accent.wnFade(editor), w - 12 - mw, 4 + lift, mw, 18)
            ctx.wnCentredText(make, w - 12 - mw / 2, 13 + lift, 8, c.onAccent.wnFade(editor))

            // The Looks row.
            let tx: CGFloat = 100
            for (i, name) in looks.enumerated() {
                let x = tx + CGFloat(i) * 42
                let y = 28 + lift
                lookThumb(&ctx, c, i, x, y, 36, 54, editor)
                let ring: CGFloat = i == chosen ? 1 : 0
                let ringAlpha: CGFloat = i == 2 ? k : (i == 0 ? 1 - k : ring)
                if ringAlpha > 0 {
                    ctx.stroke(Path(roundedRect: CGRect(x: x - 2, y: y - 2, width: 40, height: 58), cornerRadius: 7),
                               with: .color(c.accent.wnFade(editor * ringAlpha)), lineWidth: 1.6)
                }
                ctx.wnCentredText(name, x + 18, y + 63, 7,
                                  (ringAlpha > 0.5 ? c.accent : c.inkSoft).wnFade(editor), bold: ringAlpha > 0.5)
            }

            // The tool bar at the foot, the first tool open.
            for (i, tool) in tools.enumerated() {
                let cx = tx + 18 + CGFloat(i) * 42
                let y = 104 + lift
                if i == 0 { ctx.wnPill(c.control.wnFade(editor), cx - 13, y - 6, 26, 13) }
                ctx.wnIcon(tool.0, cx, y + 0.5, 9, (i == 0 ? c.onControl : c.inkSoft).wnFade(editor))
                ctx.wnCentredText(tool.1, cx, y + 14, 6.5, (i == 0 ? c.ink : c.inkSoft).wnFade(editor), bold: i == 0)
            }
        }

        // The finger: Make video, then Poster.
        let toMake = demoEase(demoSeg(t, 0.05, 0.15))
        let toPoster = demoEase(demoSeg(t, 0.46, 0.56))
        let visible = demoSeg(t, 0.03, 0.07) * (1 - demoSeg(t, 0.25, 0.30))
            + demoSeg(t, 0.44, 0.48) * (1 - demoSeg(t, 0.70, 0.76))
        ctx.wnFinger(c,
                     demoMix(demoMix(220, makeX, toMake), 100 + 2 * 42 + 18, toPoster),
                     demoMix(demoMix(110, 15, toMake), 55, toPoster),
                     visible: visible,
                     tap: t < 0.4 ? demoSeg(t, 0.17, 0.24) : demoSeg(t, 0.58, 0.65))
    }

    /// The video as the editor shows it: Cover (the song's cover behind) or Poster.
    private static func lyricPreview(_ ctx: inout GraphicsContext, _ c: DemoColors, k: CGFloat, sung: CGFloat,
                                     x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, alpha: CGFloat) {
        let (from, to) = c.covers[0]
        let shape = Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 8)
        let top = CGPoint(x: x, y: y)
        let bottom = CGPoint(x: x, y: y + h)
        // Cover look underneath, Poster fading in over it.
        var under = ctx
        under.opacity = Double(min(1, alpha))
        under.fill(shape, with: .linearGradient(Gradient(colors: [from.opacity(0.75), Color.black.opacity(0.9)]),
                                                startPoint: top, endPoint: bottom))
        let song = demoSongs[0]
        let coverAlpha = alpha * (1 - k)
        ctx.wnCover(c, 0, note: false, x + 6, y + 7, 18, radius: 3, alpha: coverAlpha)
        ctx.wnText(song.title, x + 27, y + 9, 6, Color.white.wnFade(coverAlpha), bold: true, maxWidth: w - 30)
        ctx.wnText(song.artist, x + 27, y + 17, 5, Color.white.wnFade(0.7 * coverAlpha), maxWidth: w - 30)
        ctx.wnPill(Color.white.wnFade(0.25 * coverAlpha), x + 6, y + 30, w - 12, 1.6)
        ctx.wnPill(Color.white.wnFade(0.8 * coverAlpha), x + 6, y + 30, (w - 12) * (0.3 + 0.4 * sung), 1.6)
        if k > 0 {
            var poster = ctx
            poster.opacity = Double(min(1, alpha * k))
            poster.fill(shape, with: .linearGradient(Gradient(colors: [c.accent, to]), startPoint: top, endPoint: bottom))
            ctx.wnCover(c, 0, note: false, x + 6, y + h - 24, 14, radius: 2, alpha: alpha * k)
            ctx.wnText(song.title, x + 23, y + h - 22, 5, c.onAccent.wnFade(alpha * k), bold: true, maxWidth: w - 26)
        }

        // The line being sung lights up; Poster sets it in big capitals.
        let isPoster = k > 0.5
        let words = isPoster ? lyricVideoLines[1].uppercased() : lyricVideoLines[1]
        let size: CGFloat = isPoster ? 10 : 8.5
        let font = Font.system(size: size, weight: isPoster ? .black : .bold)
        let ink: Color = isPoster ? c.onAccent : .white
        let left = x + 6
        let textTop = y + (isPoster ? 26 : 46)
        let boxWidth = w - 12
        let dim = ctx.resolve(Text(verbatim: words).font(font).foregroundColor(ink.wnFade(0.35 * alpha)))
        let measured = dim.measure(in: CGSize(width: boxWidth, height: 400))
        let box = CGRect(x: left, y: textTop, width: boxWidth, height: measured.height)
        ctx.draw(dim, in: box)
        // Fill each text line in turn, the way the karaoke words light up.
        let lineCount = max(1, Int((measured.height / (size * 1.19)).rounded()))
        let row = measured.height / CGFloat(lineCount)
        let lit = ctx.resolve(Text(verbatim: words).font(font).foregroundColor(ink.wnFade(alpha)))
        for i in 0 ..< lineCount {
            let per = 1 / CGFloat(lineCount)
            let fill = demoSeg(sung, CGFloat(i) * per, CGFloat(i + 1) * per)
            if fill <= 0 { continue }
            var clipped = ctx
            clipped.clip(to: Path(CGRect(x: left, y: textTop + CGFloat(i) * row, width: boxWidth * fill, height: row)))
            clipped.draw(lit, in: box)
        }
        if !isPoster {
            // The next line only where it fits above the mark.
            let nextTop = textTop + measured.height + 4
            let room = (y + h - 16) - nextTop
            let next = ctx.resolve(Text(verbatim: lyricVideoLines[2])
                .font(.system(size: 8.5, weight: .bold))
                .foregroundColor(Color.white.wnFade(0.3 * alpha)))
            let nextSize = next.measure(in: CGSize(width: boxWidth, height: 400))
            let nextLines = max(1, Int((nextSize.height / (8.5 * 1.19)).rounded()))
            let nextRow = nextSize.height / CGFloat(nextLines)
            let fit = nextRow > 0 ? min(nextLines, Int(floor(room / nextRow))) : 0
            if fit > 0 {
                var clipped = ctx
                clipped.clip(to: Path(CGRect(x: left, y: nextTop, width: boxWidth, height: nextRow * CGFloat(fit))))
                clipped.draw(next, in: CGRect(x: left, y: nextTop, width: boxWidth, height: nextSize.height))
            }
        }
        // Blazify's mark in the corner, as on every video.
        ctx.wnCentredText("Blazify", x + 18, y + h - 8, 5, (isPoster ? c.onAccent : Color.white).wnFade(0.85 * alpha))
    }

    /// A look's thumbnail in the Looks row.
    private static func lookThumb(_ ctx: inout GraphicsContext, _ c: DemoColors, _ look: Int,
                                  _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ alpha: CGFloat) {
        let (from, to) = c.covers[0]
        let shape = Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 5)
        let top = CGPoint(x: x, y: y)
        let bottom = CGPoint(x: x, y: y + h)
        var layer = ctx
        layer.opacity = Double(min(1, alpha))
        switch look {
        case 0:
            layer.fill(shape, with: .linearGradient(Gradient(colors: [from.opacity(0.7), .black]), startPoint: top, endPoint: bottom))
        case 1:
            layer.fill(shape, with: .linearGradient(Gradient(colors: [c.covers[2].0, c.covers[3].1]),
                                                    startPoint: top, endPoint: CGPoint(x: x + w, y: y + h)))
        case 2:
            layer.fill(shape, with: .linearGradient(Gradient(colors: [c.accent, to]), startPoint: top, endPoint: bottom))
        default:
            layer.fill(shape, with: .linearGradient(Gradient(colors: [Color(hex: 0xF3EDE2), Color(hex: 0xE9E1D3)]),
                                                    startPoint: top, endPoint: bottom))
        }
        let ink: Color = look == 3 ? Color(hex: 0x3A3328) : (look == 2 ? c.onAccent : .white)
        switch look {
        case 0:
            ctx.wnPill(from.wnFade(alpha), x + 4, y + 4, 9, 9, radius: 1.5)
            ctx.wnPill(ink.wnFade(0.8 * alpha), x + 4, y + 26, w - 10, 3)
            ctx.wnPill(ink.wnFade(0.4 * alpha), x + 4, y + 32, w - 16, 3)
        case 1:
            ctx.wnPill(ink.wnFade(0.85 * alpha), x + 6, y + 26, w - 12, 3)
            ctx.wnPill(ink.wnFade(0.5 * alpha), x + 9, y + 32, w - 18, 3)
        case 2:
            ctx.wnPill(ink.wnFade(0.9 * alpha), x + 4, y + 10, w - 8, 4.5, radius: 1)
            ctx.wnPill(ink.wnFade(0.9 * alpha), x + 4, y + 16, w - 14, 4.5, radius: 1)
            ctx.wnPill(from.wnFade(alpha), x + 4, y + h - 11, 7, 7, radius: 1.5)
        default:
            ctx.wnPill(Color.white.wnFade(alpha), x + 9, y + 5, w - 18, 16, radius: 1)
            ctx.wnPill(from.wnFade(alpha), x + 11, y + 7, w - 22, 12, radius: 1)
            ctx.wnPill(ink.wnFade(0.7 * alpha), x + 6, y + 30, w - 12, 2.5)
            ctx.wnPill(ink.wnFade(0.5 * alpha), x + 9, y + 35, w - 18, 2.5)
        }
    }

    // MARK: Wrapped

    /// Wrapped's own colours: black with white type in dark, near-white in light, amber only as
    /// an accent.
    private struct WrappedLook {
        let background: Color
        let text: Color
        let soft: Color
        let card: Color
        let accent: Color
        let onAccent: Color

        init(dark: Bool) {
            if dark {
                background = .black
                text = .white
                soft = Color.white.opacity(0.62)
                card = Color(hex: 0x141414)
                accent = Color(hex: 0xFFA726)
                onAccent = Color(hex: 0x1A0E00)
            } else {
                background = Color(hex: 0xFAFAFA)
                text = Color(hex: 0x121212)
                soft = Color(hex: 0x121212).opacity(0.62)
                card = Color(hex: 0xEFEFEF)
                accent = Color(hex: 0xEF6C00)
                onAccent = .white
            }
        }
    }

    /// The sample year's numbers: minutes listened and the minutes on the top song.
    private static let yearMinutes = 12_480
    private static let songMinutes = 342

    /// Wrapped as it is: the Home card (the year in amber over a tilted wall of covers, the
    /// minutes and top artist, Open), a finger taps Open, and the most played song page comes up
    /// with the disc sliding out from behind the cover and the minutes counting up, embers
    /// drifting. In Wrapped's own colours, black or near-white with the theme.
    static func wrapped(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let p = WrappedLook(dark: c.dark)
        let w = DemoBox.width
        let h = DemoBox.height
        let year = wrappedYear
        let song = demoSongs[0]
        let eyebrow = "BLAZIFY · " + demoText("Wrapped").uppercased() + " \(year)"
        let minutes = String(format: demoText("%@ minutes"), yearMinutes.formatted())
        let onTop = String(format: demoText("%@ on top"), song.artist)
        let open = demoText("Open")
        let topSong = demoText("Your most played song is")

        // One screen at a time: the card goes, then the page comes; at the end the reverse.
        let reset = 1 - demoEase(demoSeg(t, 0.93, 0.965))
        let page = demoEase(demoSeg(t, 0.39, 0.46)) * reset
        let card = min(1, (1 - demoEase(demoSeg(t, 0.34, 0.39))) + demoEase(demoSeg(t, 0.965, 0.995)))

        // The Wrapped screen behind both.
        ctx.wnPill(p.background, 0, 0, w, h, radius: 12)

        if card > 0 {
            let rect = CGRect(x: 8, y: 8, width: w - 16, height: h - 16)
            let shape = Path(roundedRect: rect, cornerRadius: 10)
            ctx.fill(shape, with: .color(p.card.wnFade(card)))
            // The wall of the year's covers, tilted, drifting up slowly.
            var wall = ctx
            wall.clip(to: shape)
            var tilted = wall
            tilted.translateBy(x: 210, y: 66)
            tilted.rotate(by: .degrees(-14))
            tilted.translateBy(x: -210, y: -66)
            let drift = (t * 18).truncatingRemainder(dividingBy: 40)
            for col in 0 ..< 4 {
                for row in -1 ..< 4 {
                    let cx = 150 + CGFloat(col) * 40
                    let cy = CGFloat(row) * 40 - drift + (col % 2 == 0 ? 0 : 20)
                    tilted.wnCover(c, col * 3 + row + 6, cx, cy, 36, radius: 5, alpha: 0.9 * card)
                }
            }
            var fade = wall
            fade.opacity = Double(card)
            fade.fill(Path(rect), with: .linearGradient(
                Gradient(stops: [
                    .init(color: p.card, location: 0),
                    .init(color: p.card, location: 0.48),
                    .init(color: p.card.opacity(0.75), location: 0.62),
                    .init(color: p.card.opacity(0.1), location: 1),
                ]),
                startPoint: CGPoint(x: rect.minX, y: rect.midY),
                endPoint: CGPoint(x: rect.maxX, y: rect.midY)))
            ctx.wnText(eyebrow, 20, 18, 6.5, p.soft.wnFade(card), bold: true, maxWidth: 140)
            let yearText = ctx.resolve(Text(verbatim: "\(year)")
                .font(.system(size: 34, weight: .black).italic())
                .foregroundColor(p.accent.wnFade(card)))
            ctx.draw(yearText, at: CGPoint(x: 18, y: 26), anchor: .topLeading)
            ctx.wnText(minutes + " · " + onTop, 20, 72, 7.5, p.soft.wnFade(card), maxWidth: 150)
            let tap = demoPress(demoSeg(t, 0.22, 0.30))
            let ow = max(52, ctx.wnTextWidth(open, 8.5, bold: true) + 24)
            ctx.wnPill(p.accent.wnFade(card), 20 - tap, 90 - tap * 0.5, ow + tap * 2, 20 + tap)
            ctx.wnCentredText(open, 20 + ow / 2, 100, 8.5, p.onAccent.wnFade(card))
        }

        if page > 0 {
            let rise = (1 - page) * 16
            // Embers: amber notes and sparks drifting up and fading.
            for i in 0 ..< 9 {
                let seed = CGFloat(i) * 37.3
                let ex = (seed * 7.1).truncatingRemainder(dividingBy: w)
                let cycle = (t * 0.9 + CGFloat(i) / 9).truncatingRemainder(dividingBy: 1)
                let ey = h - cycle * (h + 10)
                let glow = sin(cycle * .pi) * page
                if i % 3 == 0 {
                    ctx.wnIcon("music.note", ex, ey, 7, p.accent.wnFade(0.45 * glow))
                } else {
                    ctx.wnCircle(p.accent.wnFade(0.55 * glow), ex, ey, 1 + CGFloat(i % 2))
                }
            }
            ctx.wnCentredText(topSong, w / 2, 12 + rise, 10, p.text.wnFade(page))

            // The cover with the disc sliding out from behind it.
            let side: CGFloat = 54
            let cx = w / 2 - 18
            let top = 24 + rise
            let out = demoEaseOut(demoSeg(t, 0.50, 0.64)) * reset
            let disc = side * 0.92
            let dx = cx - side / 2 + (side - disc) / 2 + side * 0.48 * out
            let dy = top + (side - disc) / 2
            ctx.wnFaded(page) { layer in
                compactDisc(&layer, dx + disc / 2, dy + disc / 2, disc / 2, turn: 180 + Double(t) * 720, hole: p.background)
            }
            ctx.wnCover(c, 0, cx - side / 2, top, side, radius: side * 0.08, alpha: page)
            ctx.wnCentredText(song.title, w / 2, top + side + 9, 10, p.text.wnFade(page))
            ctx.wnCentredText(song.artist, w / 2, top + side + 20, 7.5, p.soft.wnFade(page), bold: false)
            let count = Int(CGFloat(songMinutes) * demoEaseOut(demoSeg(t, 0.56, 0.78)))
            let line = String(format: demoText("You've listened for %lld minutes!"), count)
            // Shown once the count starts, so it never reads "0 minutes".
            let shown = demoEase(demoSeg(t, 0.56, 0.59))
            ctx.wnCentredText(line, w / 2, top + side + 32, 7.5, p.accent.wnFade(page * shown))
        }

        let k = demoEase(demoSeg(t, 0.06, 0.18))
        ctx.wnFinger(c, demoMix(200, 46, k), demoMix(120, 100, k),
                     visible: demoSeg(t, 0.04, 0.08) * (1 - demoSeg(t, 0.32, 0.38)),
                     tap: demoSeg(t, 0.22, 0.30))
    }

    /// A compact disc: a silver face with a soft rainbow sheen that turns, track rings, and a
    /// clear hub with its hole.
    private static func compactDisc(_ ctx: inout GraphicsContext, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat,
                                    turn: Double, hole: Color) {
        let face = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        let centre = CGPoint(x: cx, y: cy)
        ctx.fill(face, with: .radialGradient(
            Gradient(colors: [Color(hex: 0xF4F5F7), Color(hex: 0xCDD0D6), Color(hex: 0xE8EAEE), Color(hex: 0xB8BCC4)]),
            center: centre, startRadius: 0, endRadius: r))
        ctx.fill(face, with: .conicGradient(
            Gradient(colors: [
                Color.clear, Color(hex: 0xFF9AD5).opacity(0.28), Color.clear,
                Color(hex: 0x8FE3FF).opacity(0.28), Color.clear, Color(hex: 0xFFE38F).opacity(0.24), Color.clear,
            ]),
            center: centre, angle: .degrees(turn)))
        ctx.wnRing(Color.black.opacity(0.08), cx, cy, r * 0.78, width: 0.5)
        ctx.wnRing(Color.black.opacity(0.06), cx, cy, r * 0.58, width: 0.5)
        ctx.wnCircle(Color.white.opacity(0.55), cx, cy, r * 0.3)
        ctx.wnRing(Color.black.opacity(0.12), cx, cy, r * 0.3, width: 0.5)
        ctx.wnCircle(hole, cx, cy, r * 0.1)
    }

    // MARK: Year video

    private static let yearAmber = Color(hex: 0xFFA726)
    private static let yearInk = Color(hex: 0x0E0B09)
    private static let yearOnAmber = Color(hex: 0x1A0E00)
    private static let yearSoft = Color.white.opacity(0.68)
    private static let neonTop = Color(hex: 0x1B1030)
    private static let neonBottom = Color(hex: 0x0C0716)
    private static let neonGold = Color(hex: 0xFFD27A)
    private static let vinylTop = Color(hex: 0x1B2A44)
    private static let paper = Color(hex: 0xF2ECE1)
    private static let paperRed = Color(hex: 0xE5541E)

    /// The year video picker as it is: Vinyl, Neon and Paper side by side, a finger picks Neon and
    /// taps Make video, the wait screen counts up with its step, then the finished video with
    /// Share. Always in the picker's own dark amber colours, as the real screen is.
    static func yearVideo(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let w = DemoBox.width
        let h = DemoBox.height
        let eyebrow = "BLAZIFY · " + demoText("Wrapped").uppercased() + " \(wrappedYear)"
        let title = demoText("Your year as a video")
        let themes = ["Vinyl", "Neon", "Paper"].map { demoText($0) }
        let make = demoText("Make video")
        let verb = demoText("Mixing") + "…"
        let step = demoText("Lining up your top five")
        let ready = demoText("Ready")
        let share = demoText("Share")
        let save = demoText("Save to Photos")

        // At the end the result goes first, then the picker comes back.
        let reset = 1 - demoEase(demoSeg(t, 0.93, 0.96))
        ctx.wnPill(yearInk, 0, 0, w, h, radius: 12)
        // One screen at a time: the picker goes, then the wait screen comes, then the result.
        let waiting = demoEase(demoSeg(t, 0.40, 0.45)) * (1 - demoEase(demoSeg(t, 0.72, 0.75)))
        let finished = demoEase(demoSeg(t, 0.75, 0.79)) * reset
        let picker = min(1, (1 - demoEase(demoSeg(t, 0.35, 0.39))) + demoEase(demoSeg(t, 0.96, 0.99)))
        let chosen = (t > 0.16 && t < 0.97) ? 1 : 0

        if picker > 0 {
            let a = picker
            ctx.wnText(eyebrow, 14, 10, 6, yearAmber.wnFade(a), bold: true, maxWidth: 110)
            ctx.wnText(title, 14, 22, 14, Color.white.wnFade(a), bold: true, maxWidth: 104, lines: 3)
            let mp = demoPress(demoSeg(t, 0.29, 0.35))
            ctx.wnPill(yearAmber.wnFade(a), 14 - mp, 100 - mp * 0.5, 98 + mp * 2, 20 + mp)
            ctx.wnCentredText(make, 63, 110, 8.5, yearOnAmber.wnFade(a))
            for (i, name) in themes.enumerated() {
                let x = 124 + CGFloat(i) * 50
                themeStill(&ctx, c, i, x, 12, 44, 76, a)
                if i == chosen {
                    ctx.stroke(Path(roundedRect: CGRect(x: x - 2, y: 10, width: 48, height: 80), cornerRadius: 7),
                               with: .color(yearAmber.wnFade(a)), lineWidth: 1.8)
                }
                ctx.wnCentredText(name, x + 22, 100, 8, (i == chosen ? yearAmber : Color.white).wnFade(a))
            }
        }

        if waiting > 0 {
            let progress = demoSeg(t, 0.44, 0.72)
            themeStill(&ctx, c, 1, 119, 4, 42, 72, waiting)
            let percent = "\(Int(progress * 100))%"
            let vw = ctx.wnTextWidth(verb, 9, bold: true)
            let pw = ctx.wnTextWidth(percent, 8, bold: true)
            let left = w / 2 - (vw + pw + 16) / 2
            ctx.wnCentredText("✳", left + 4, 90, 9, yearAmber.wnFade(waiting))
            ctx.wnText(verb, left + 12, 84, 9, Color.white.wnFade(waiting), bold: true)
            ctx.wnText(percent, left + 16 + vw, 85, 8, yearAmber.wnFade(waiting), bold: true)
            ctx.wnCentredText(step, w / 2, 101, 7, yearSoft.wnFade(waiting), bold: false)
            ctx.wnPill(Color.white.wnFade(0.15 * waiting), 80, 110, 120, 3)
            ctx.wnPill(yearAmber.wnFade(waiting), 80, 110, 120 * progress, 3)
            let secondsLeft = max(1, Int((1 - progress) * 9))
            ctx.wnCentredText(String(format: demoText("About %lld s left"), secondsLeft), w / 2, 120, 6.5,
                              yearSoft.wnFade(waiting), bold: false)
        }

        if finished > 0 {
            themeStill(&ctx, c, 1, 40, 8, 66, 116, finished)
            let rw = max(22, ctx.wnTextWidth(ready, 5, bold: true) + 8)
            ctx.wnPill(yearAmber.wnFade(finished), 104 - rw, 12, rw, 10)
            ctx.wnCentredText(ready, 104 - rw / 2, 17, 5, yearOnAmber.wnFade(finished))
            let sp = demoPress(demoSeg(t, 0.84, 0.90))
            let sw = ctx.wnTextWidth(share, 9, bold: true) + 34
            ctx.wnPill(yearAmber.wnFade(finished), 126 - sp, 40 - sp * 0.5, sw + sp * 2, 22 + sp)
            ctx.wnIcon("square.and.arrow.up", 140, 50, 11, yearOnAmber.wnFade(finished))
            ctx.wnText(share, 150, 45.5, 9, yearOnAmber.wnFade(finished), bold: true)
            let vw = ctx.wnTextWidth(save, 9, bold: true) + 24
            ctx.stroke(Path(roundedRect: CGRect(x: 126, y: 70, width: vw, height: 22), cornerRadius: 11),
                       with: .color(Color.white.wnFade(0.35 * finished)), lineWidth: 1)
            ctx.wnText(save, 138, 75.5, 9, Color.white.wnFade(finished), bold: true)
        }

        // The finger: Neon, Make video, then Share.
        let toNeon = demoEase(demoSeg(t, 0.04, 0.12))
        let toMake = demoEase(demoSeg(t, 0.20, 0.27))
        let toShare = demoEase(demoSeg(t, 0.78, 0.83))
        let fx = t < 0.5 ? demoMix(demoMix(250, 196, toNeon), 63, toMake) : demoMix(200, 150, toShare)
        let fy = t < 0.5 ? demoMix(demoMix(120, 50, toNeon), 110, toMake) : demoMix(120, 51, toShare)
        let tap: CGFloat = t < 0.2 ? demoSeg(t, 0.13, 0.19) : (t < 0.5 ? demoSeg(t, 0.29, 0.35) : demoSeg(t, 0.84, 0.90))
        ctx.wnFinger(c, fx, fy,
                     visible: demoSeg(t, 0.02, 0.05) * (1 - demoSeg(t, 0.36, 0.40))
                        + demoSeg(t, 0.77, 0.80) * (1 - demoSeg(t, 0.93, 0.96)),
                     tap: tap)
    }

    /// A still of one look, as on its card: Vinyl, Neon or Paper.
    private static func themeStill(_ ctx: inout GraphicsContext, _ c: DemoColors, _ theme: Int,
                                   _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ alpha: CGFloat) {
        let s = w / 44
        let shape = Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 6)
        let top = CGPoint(x: x, y: y)
        let bottom = CGPoint(x: x, y: y + h)
        var layer = ctx
        layer.opacity = Double(min(1, alpha))
        switch theme {
        case 0:
            layer.fill(shape, with: .linearGradient(Gradient(colors: [vinylTop, Color(hex: 0x101318)]),
                                                    startPoint: top, endPoint: bottom))
            ctx.wnCircle(Color(hex: 0x0B0B0D).wnFade(alpha), x + 16 * s, y + 34 * s, 17 * s)
            ctx.wnRing(Color(hex: 0x2A2A2E).wnFade(alpha), x + 16 * s, y + 34 * s, 13 * s, width: 0.6)
            ctx.wnCover(c, 0, note: false, x + 10 * s, y + 28 * s, 12 * s, radius: 6 * s, alpha: alpha)
            ctx.wnCover(c, 1, note: false, x + 28 * s, y + 40 * s, 12 * s, radius: 1, alpha: alpha)
            let number = ctx.resolve(Text(verbatim: "01")
                .font(.system(size: 10 * s, weight: .black).italic())
                .foregroundColor(yearAmber.wnFade(alpha)))
            ctx.draw(number, at: CGPoint(x: x + 28 * s, y: y + 6 * s), anchor: .topLeading)
            ctx.wnPill(Color.white.wnFade(0.8 * alpha), x + 4 * s, y + 58 * s, 22 * s, 2.5 * s)
            ctx.wnPill(Color.white.wnFade(0.4 * alpha), x + 4 * s, y + 63 * s, 30 * s, 2 * s)
        case 1:
            layer.fill(shape, with: .linearGradient(Gradient(colors: [neonTop, neonBottom]),
                                                    startPoint: top, endPoint: bottom))
            ctx.wnText("#01", x + 3 * s, y + 3 * s, 5 * s, neonGold.wnFade(alpha), bold: true)
            ctx.stroke(Path(roundedRect: CGRect(x: x + 5 * s, y: y + 13 * s, width: 34 * s, height: 32 * s), cornerRadius: 1.5),
                       with: .color(neonGold.wnFade(0.8 * alpha)), lineWidth: 0.8)
            ctx.wnCover(c, 0, x + 6 * s, y + 14 * s, 32 * s, radius: 1, alpha: alpha)
            ctx.wnPill(neonGold.wnFade(alpha), x + 9 * s, y + 50 * s, 26 * s, 3.5 * s, radius: 0.6)
            ctx.wnPill(Color.white.wnFade(0.6 * alpha), x + 15 * s, y + 56 * s, 14 * s, 1.6 * s)
            ctx.wnPill(Color.white.wnFade(0.85 * alpha), x + 6 * s, y + 61 * s, 32 * s, 2 * s)
        default:
            layer.fill(shape, with: .color(paper))
            ctx.wnText("01", x + 2 * s, y + 6 * s, 18 * s, paperRed.wnFade(alpha))
            ctx.wnCover(c, 0, note: false, x + 18 * s, y + 9 * s, 22 * s, radius: 0.5, alpha: alpha)
            ctx.wnPill(Color(hex: 0x3A3328).wnFade(0.8 * alpha), x + 4 * s, y + 40 * s, 24 * s, 2.5 * s)
            ctx.wnPill(Color(hex: 0x3A3328).wnFade(0.5 * alpha), x + 4 * s, y + 46 * s, 18 * s, 2 * s)
            ctx.wnCover(c, 1, note: false, x + 28 * s, y + 50 * s, 11 * s, radius: 0.5, alpha: alpha)
        }
    }

    // MARK: Report a problem

    /// The choice the finger makes, as a place in the list of kinds.
    private static let reportPick = 2

    /// Report a problem as it is: What's wrong? with its five one-tap choices, a finger picks
    /// "Stops or skips by itself", what is sent appears under it, then Copy it to the clipboard
    /// and the note that nothing else is needed.
    static func report(_ ctx: inout GraphicsContext, _ t: CGFloat, _ c: DemoColors) {
        let w = DemoBox.width
        let h = DemoBox.height
        let title = demoText("Report a problem")
        let what = demoText("What's wrong?")
        let kinds = BugReport.Kind.allCases.map { demoText($0.rawValue) }
        let copy = demoText("Copy it to the clipboard")
        let email = demoText("Send it as an email")
        let copied = demoText("Report copied. Paste it in your message, nothing else needed.")
        // The first lines of a real report: the choice, then the version and the phone.
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let details = [
            kinds[reportPick],
            "Blazify \(WhatsNewText.appVersion)",
            "iOS \(os.majorVersion).\(os.minorVersion)",
        ]
        let reset = 1 - demoSeg(t, 0.95, 0.99)
        ctx.wnPill(c.raised, 0, 0, w, h, radius: 12)
        ctx.wnIcon("ladybug", w / 2, 10, 10, c.accent)
        ctx.wnCentredText(title, w / 2, 24, 11, c.ink, bold: false)
        ctx.wnText(what, 12, 33, 7.5, c.inkSoft)

        // The five choices, wrapped like chips.
        let picked = demoSeg(t, 0.20, 0.24) * reset
        var x: CGFloat = 12
        var y: CGFloat = 44
        var pickCentre = CGPoint.zero
        for (i, kind) in kinds.enumerated() {
            let chip = ctx.wnTextWidth(kind, 7.5) + 14
            if x + chip > w - 12 {
                x = 12
                y += 19
            }
            let on = i == reportPick
            if on, picked > 0 { ctx.wnPill(c.control.wnFade(picked), x, y, chip, 15, radius: 4) }
            ctx.stroke(Path(roundedRect: CGRect(x: x, y: y, width: chip, height: 15), cornerRadius: 4),
                       with: .color(c.line), lineWidth: 1)
            ctx.wnText(kind, x + 7, y + 3, 7.5, (on && picked > 0.5) ? c.onControl : c.ink)
            if on { pickCentre = CGPoint(x: x + chip / 2, y: y + 7.5) }
            x += chip + 5
        }

        // What is sent, appearing once a choice is made.
        let shown = demoEase(demoSeg(t, 0.28, 0.40)) * reset
        // Copied: the note that nothing else is needed; the lines under it step aside.
        let toast = demoSeg(t, 0.64, 0.68) * (1 - demoSeg(t, 0.90, 0.94))
        // The ways to send it sit at a fixed height. Languages with long choices wrap them onto a
        // third row, so the report lines start closer and only those that fit are drawn, instead
        // of running into Copy.
        let ay: CGFloat = 112
        let lineH: CGFloat = 8.5
        let roomEnd = ay - 2
        let glyphH: CGFloat = 7.5
        let linesTop = y + 22 + glyphH <= roomEnd ? y + 22 : y + 19
        for (i, line) in details.enumerated() {
            let ly = linesTop + CGFloat(i) * lineH
            if ly + glyphH > roomEnd { continue }
            let a = demoSeg(shown, CGFloat(i) * 0.25, CGFloat(i) * 0.25 + 0.5) * (1 - toast)
            ctx.wnText(line, 12, ly, 6.5, c.inkSoft.wnFade(a), maxWidth: 160)
        }
        let cp = demoPress(demoSeg(t, 0.58, 0.64))
        if cp > 0 {
            ctx.wnPill(c.accent.wnFade(0.12 * cp), 8, ay - 3, ctx.wnTextWidth(copy, 8, bold: true) + 10, 15, radius: 4)
        }
        ctx.wnText(copy, 13, ay, 8, c.accent.wnFade(shown), bold: true, maxWidth: 130)
        ctx.wnText(email, 152, ay, 8, c.accent.wnFade(shown), bold: true, maxWidth: 120)

        if toast > 0 {
            ctx.wnPill(c.ink.wnFade(0.92 * toast), 20, 84, w - 40, 20, radius: 6)
            ctx.wnText(copied, 28, 88.5, 6.8, c.panel.wnFade(toast), maxWidth: w - 56)
        }

        // The finger: the choice, then Copy.
        let toPick = demoEase(demoSeg(t, 0.06, 0.16))
        let toCopy = demoEase(demoSeg(t, 0.46, 0.55))
        ctx.wnFinger(c,
                     demoMix(demoMix(240, pickCentre.x, toPick), 50, toCopy),
                     demoMix(demoMix(122, pickCentre.y, toPick), ay + 4.5, toCopy),
                     visible: demoSeg(t, 0.04, 0.08) * (1 - demoSeg(t, 0.74, 0.80)),
                     tap: t < 0.4 ? demoSeg(t, 0.18, 0.24) : demoSeg(t, 0.58, 0.64))
    }
}
