import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// VINYL: a record on a deck. It never stops turning (33⅓ rpm); at each cut the next cover opens
/// on its label like an iris while the old one keeps spinning underneath, the background takes on
/// the new cover's colour, and the rank rolls like an odometer.
final class YVVinylScene: YearScene {
    private static let base: UInt32 = 0xff15_100c
    private static let cream: UInt32 = 0xfff3_e6d0
    private static let orange: UInt32 = 0xffe0_612f
    private static let amber: UInt32 = 0xffff_a726
    private static let disc: CGFloat = 980
    private static let label: CGFloat = 360
    private static let slot: CGFloat = 168
    private static let slotY: CGFloat = 1060

    private let d: YearVideoData
    private let s: YVStrings
    private let songs: [YVSong]
    private let grain = YVGrain()
    private let wordmark: YVWordmark

    // Baked once.
    private let discImage: UIImage
    private let discPad: CGFloat = 70
    private let sheen: UIImage
    private let labels: [UIImage]
    private let polaroids: [UIImage?]
    private let slots: [UIImage]
    private let fly: UIImage

    // Text.
    private let titles: [YVText]
    private let artists: [YVText]
    private let lyrics: [YVLyricStack]
    private let playsL: [YVText]
    private let kicker: YVText
    private let rankP: YVPaint
    private let noP: YVPaint
    private let rankCells: [String]
    private let introKicker: YVText
    private let intro1: YVText
    private let intro2: YVText
    private let statLabel: YVText
    private let bigNum: YVPaint
    private let statSub: YVText
    private let smallNum: YVPaint
    private let statA: YVText
    private let statB: YVText
    private let headP: YVPaint
    private let headYearP: YVPaint
    private let slotNumP: YVPaint
    private let collectLine: YVText
    private let collectStat: YVText

    init(_ d: YearVideoData) {
        let f = YVFonts.shared
        let cream = Self.cream
        let cream65 = YV.alpha(cream, 0.65)
        self.d = d
        s = d.strings
        songs = d.songs
        wordmark = YVWordmark(d.logo, color: cream)

        discImage = Self.bakeDisc()
        sheen = Self.bakeSheen()
        labels = [Self.bakeLogoLabel(d.logoWhite)] + d.songs.map { $0.cover.yvCircle(Self.label) }
        let polaroidName = yvPaint(f.frauncesItalic, 28, 0xff2b_1d12, 500)
        polaroids = d.songs.map { song in song.photo.map { Self.bakePolaroid($0, song.artist, polaroidName) } }
        slots = d.songs.map { $0.cover.yvRounded(Self.slot, Self.slot, 12) }
        fly = d.songs[4].cover.yvScaledCrop(400, 400)

        let titleP = yvPaint(f.fraunces, 76, cream, 650)
        let artistP = yvPaint(f.dmSans, 34, cream65, 500)
        let lyricP = yvPaint(f.dmSans, 58, cream, 700, tracking: -0.01)
        let kickerP = yvPaint(f.dmSans, 28, Self.amber, 700, tracking: 0.12)
        titles = d.songs.map { YVText($0.title, titleP, width: 936, maxLines: 1) }
        artists = d.songs.map { YVText($0.artist, artistP, width: 936, maxLines: 1) }
        lyrics = d.songs.enumerated().map { k, song in YVLyricStack(song.lines, lyricP, width: 936, k: k, spacing: 1.12) }
        let playsP = yvPaint(f.dmSans, 32, cream65, 500, tracking: 0.02)
        let strings = d.strings
        playsL = d.songs.map { YVText(strings.plays($0.plays), playsP, width: 936) }
        kicker = YVText(strings.topSong.uppercased(), kickerP, width: 600)
        rankP = yvPaint(f.frauncesItalic, 200, Self.orange, 700, tracking: -0.02)
        noP = yvPaint(f.fraunces, 64, Self.orange, 500)
        rankCells = [""] + d.songs.map(\.rank) + [""]

        introKicker = YVText(strings.title.uppercased(), kickerP, width: 936)
        intro1 = YVText(strings.introYour, yvPaint(f.fraunces, 150, cream, 650), width: 1000, maxLines: 1)
        intro2 = YVText(strings.introInMusic, yvPaint(f.frauncesItalic, 150, Self.amber, 500), width: 1000, maxLines: 1)

        statLabel = YVText(strings.minutesLabel.uppercased(), kickerP, width: 936)
        bigNum = yvPaint(f.fraunces, 290, cream, 700, tracking: -0.03, tnum: true)
        statSub = YVText(strings.days, yvPaint(f.frauncesItalic, 64, YV.alpha(cream, 0.8), 400), width: 936)
        smallNum = yvPaint(f.fraunces, 64, cream, 700)
        statA = YVText(strings.songsPlayed, artistP, width: 440)
        statB = YVText(strings.artists, artistP, width: 440)

        headP = yvPaint(f.fraunces, 104, cream, 650)
        headYearP = yvPaint(f.frauncesItalic, 104, Self.amber, 650)
        slotNumP = yvPaint(f.dmSans, 26, cream65, 500, tracking: 0.08)
        collectLine = YVText(d.topArtist.map(strings.artistOfYearLine) ?? "",
                             yvPaint(f.frauncesItalic, 56, cream, 500), width: 936)
        collectStat = YVText(strings.recap, artistP, width: 936)
    }

    func draw(_ c: CGContext, _ t: CGFloat) {
        let ms = YVTimeline.moveStart
        let song = YVTimeline.song
        let collect = YVTimeline.collect
        let stats = YVTimeline.stats

        // Background: 40 % of the cover's colour mixed into the deck, crossing over 600 ms at each cut.
        let restTint = YV.mix(Self.amber, Self.base, 0.72)
        var tint = restTint
        for (k, sg) in songs.enumerated() {
            tint = YV.mix(tint, YV.mix(sg.color, Self.base, 0.6), YV.an(t, ms(k), 0.6, YVEase.sine))
        }
        tint = YV.mix(tint, restTint, YV.an(t, collect, 0.6, YVEase.sine))
        c.yvFill(CGRect(x: 0, y: 0, width: YVTimeline.w, height: YVTimeline.h), Self.base)
        c.yvRadial(YV.gradient([tint, Self.base], [0, 0.72]), 842, 614, 1300)
        c.yvRadial(YV.gradient([0, 0, 0x7300_0000], [0, 0.45, 1]), 540, 864, 1500)

        // Polaroids of the artists sit behind the record: odd ranks low, even ranks high.
        for k in songs.indices {
            guard let pol = polaroids[k] else { continue }
            let pi = YV.an(t, song[k] + 0.6, 0.5, YVEase.expo)
            let po = YV.an(t, YVTimeline.songEnd(k), 0.3, YVEase.accel)
            if pi <= 0 || po >= 1 { continue }
            let yRest: CGFloat = k % 2 == 1 ? 470 : 880
            c.yvImage(pol, 720 + (1 - pi) * 420 - 40, yRest + po * 700 - 40)
        }

        drawRecord(c, t)

        // Rank, top right.
        let no = YV.an(t, song[0] - 0.19, 0.38, YVEase.expo) * (1 - YV.an(t, collect, 0.2, YVEase.accel))
        let idx = YV.rankIndex(t) + YV.an(t, collect, 0.38, YVEase.expo)
        let digitsW = rankP.width("00")
        c.yvOdometer(rankCells, idx, 1008 - digitsW - 10, 228, 200, rankP, digitsW + 10, rightAlign: true,
                     colorOf: { $0 == 5 ? Self.amber : Self.orange }, baseline: 172)
        if no > 0 {
            c.yvText("№", 1008 - digitsW - 24 - noP.width("№"), 228 + 94, noP, alpha: no)
        }
        var l = YV.land(t, song[4] + 0.1, collect)
        kicker.draw(c, 72, 250 + l.dy, alpha: l.alpha)

        // Each song's words.
        for k in songs.indices {
            let tin = song[k] - 0.05
            let out = YVTimeline.songEnd(k)
            if t < tin - 0.1 || t > out + 0.3 { continue }
            l = YV.land(t, tin, out)
            titles[k].draw(c, 72, 1316 + l.dy, alpha: l.alpha)
            l = YV.land(t, tin + 0.07, out)
            artists[k].draw(c, 72, 1404 + l.dy, alpha: l.alpha)
            if lyrics[k].isEmpty {
                l = YV.land(t, song[k] + 0.3, out)
                playsL[k].draw(c, 72, 1478 + l.dy, alpha: l.alpha)
            } else {
                lyrics[k].draw(c, 72, 1462, t, mode: .fade)
            }
        }

        // Opening.
        if t < stats + 0.5 {
            l = YV.land(t, 0.4, stats)
            introKicker.draw(c, 72, 1220 + l.dy, alpha: l.alpha)
            intro1.draw(c, 72, 1268 + l.dy, alpha: l.alpha)
            l = YV.land(t, 0.47, stats)
            intro2.draw(c, 72, 1420 + l.dy, alpha: l.alpha)
        }

        // Minutes.
        if t > stats && t < ms(0) + 0.4 {
            let out = ms(0)
            l = YV.land(t, stats + 0.2, out)
            statLabel.draw(c, 72, 300 + l.dy, alpha: l.alpha)
            let counted = Int(CGFloat(d.minutes) * YV.an(t, stats + 0.25, 0.9, YVEase.expo))
            c.yvText(YV.fmt(counted), 64, 350 + 250 + l.dy, bigNum, alpha: l.alpha)
            l = YV.land(t, stats + 1, out)
            statSub.draw(c, 72, 690 + l.dy, alpha: l.alpha)
            l = YV.land(t, stats + 1.1, out)
            smallStat(c, YV.fmt(d.songsPlayed), statA, 72, l)
            l = YV.land(t, stats + 1.17, out)
            smallStat(c, YV.fmt(d.artistCount), statB, 520, l)
        }

        if t > collect { drawCollect(c, t) }
        wordmark.draw(c, t)
        grain.draw(c, t, alpha: 0.06)
    }

    private func smallStat(_ c: CGContext, _ n: String, _ label: YVText, _ x: CGFloat, _ l: YVLanding) {
        c.yvText(n, x, 830 + 60 + l.dy, smallNum, alpha: l.alpha)
        label.draw(c, x, 830 + 78 + l.dy, alpha: l.alpha)
    }

    private func drawRecord(_ c: CGContext, _ t: CGFloat) {
        let m0 = YVTimeline.moveStart(0)
        let stats = YVTimeline.stats
        let collect = YVTimeline.collect
        let x = YV.keyed(t, -620, [YVMove(start: 0, to: 370, dur: 0.6, ease: YVEase.expo),
                                   YVMove(start: stats, to: 300, dur: 0.65, ease: YVEase.sine),
                                   YVMove(start: m0, to: 370, dur: 0.65, ease: YVEase.sine),
                                   YVMove(start: collect, to: 540, dur: 0.55, ease: YVEase.expo)])
        let y = YV.keyed(t, 780, [YVMove(start: 0, to: 780, dur: 0.6, ease: YVEase.expo),
                                  YVMove(start: stats, to: 1560, dur: 0.65, ease: YVEase.sine),
                                  YVMove(start: m0, to: 780, dur: 0.65, ease: YVEase.sine),
                                  YVMove(start: collect, to: 660, dur: 0.55, ease: YVEase.expo)])
        let dia = YV.keyed(t, 980, [YVMove(start: collect, to: 640, dur: 0.55, ease: YVEase.expo)])
        let sc = dia / Self.disc
        let angle = (t * 200).truncatingRemainder(dividingBy: 360) // 33⅓ rpm, never stops
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: sc, y: sc)
        let half = Self.disc / 2
        c.yvImage(discImage, -half - discPad, -half - discPad)
        c.saveGState()
        c.rotate(by: -t * 12 * .pi / 180)
        c.yvImage(sheen, -half, -half)
        c.restoreGState()
        // Labels: #1's is 11 % larger while it plays.
        let lab = 1 + 0.11 * YV.an(t, YVTimeline.moveStart(4), 0.75, YVEase.expo) - 0.11 * YV.an(t, collect, 0.55, YVEase.expo)
        c.rotate(by: angle * .pi / 180)
        c.scaleBy(x: lab, y: lab)
        drawLabel(c, 0, Self.label / 2)
        for k in songs.indices {
            let p = YV.an(t, YVTimeline.song[k] - 0.21, 0.42, YVEase.expo)
            if p > 0 { drawLabel(c, k + 1, p * Self.label / 2) }
        }
        c.setFillColor(YV.cg(Self.base))
        c.fillEllipse(in: CGRect(x: -10, y: -10, width: 20, height: 20))
        c.restoreGState()
    }

    /// The label as an iris: a circle of radius `r` showing the middle of the label picture.
    private func drawLabel(_ c: CGContext, _ i: Int, _ r: CGFloat) {
        if r <= 0.5 { return }
        c.saveGState()
        c.addEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        c.clip()
        c.yvImage(labels[i], -Self.label / 2, -Self.label / 2)
        c.restoreGState()
    }

    private func slotX(_ k: Int) -> CGFloat { 72 + CGFloat(4 - k) * (Self.slot + 24) }

    private func drawCollect(_ c: CGContext, _ t: CGFloat) {
        let collect = YVTimeline.collect
        var l = YV.land(t, collect + 0.1, nil)
        let head = s.title
        let yr = String(d.year)
        let base = 236 + 92 + l.dy
        if let r = head.range(of: yr) {
            let before = String(head[..<r.lowerBound])
            let after = String(head[r.upperBound...])
            var x: CGFloat = 72
            c.yvText(before, x, base, headP, alpha: l.alpha)
            x += headP.width(before)
            c.yvText(yr, x, base, headYearP, alpha: l.alpha)
            x += headYearP.width(yr)
            c.yvText(after, x, base, headP, alpha: l.alpha)
        } else {
            c.yvText(head, 72, base, headP, alpha: l.alpha)
        }

        for k in songs.indices.reversed() {
            if k == 4 {
                // #1 flies out of the label into the first slot.
                let p = YV.an(t, collect, 0.55, YVEase.expo)
                let x = YV.lerp(170, slotX(k), p)
                let y = YV.lerp(580, Self.slotY, p)
                let w = YV.lerp(400, Self.slot, p)
                let r = YV.lerp(200, 12, p)
                shadowBox(c, CGRect(x: x + 4, y: y + 16, width: w - 8, height: w), alpha: 1)
                c.saveGState()
                c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: w),
                                 cornerWidth: min(r, w / 2), cornerHeight: min(r, w / 2), transform: nil))
                c.clip()
                c.yvImage(fly, x, y, w: w, h: w)
                c.restoreGState()
            } else {
                let p = YV.an(t, collect + 0.12 + CGFloat(3 - k) * 0.07, 0.5, YVEase.expo)
                if p > 0 {
                    let y = Self.slotY + (1 - p) * 160
                    shadowBox(c, CGRect(x: slotX(k) + 4, y: y + 16, width: Self.slot - 8, height: Self.slot), alpha: p)
                    c.yvImage(slots[k], slotX(k), y, alpha: p)
                }
            }
            l = YV.land(t, collect + 0.3 + CGFloat(4 - k) * 0.04, nil, dy: 16)
            c.yvText(songs[k].rank, slotX(k), Self.slotY + Self.slot + 14 + 26 + l.dy, slotNumP, alpha: l.alpha)
        }
        l = YV.land(t, collect + 0.55, nil)
        collectLine.draw(c, 72, 1300 + l.dy, alpha: l.alpha)
        l = YV.land(t, collect + 0.62, nil)
        collectStat.draw(c, 72, 1440 + l.dy, alpha: l.alpha)
    }

    /// The soft shadow under a cover: a blurred dark rounded box.
    private func shadowBox(_ c: CGContext, _ r: CGRect, alpha: CGFloat) {
        c.saveGState()
        c.yvShadow(30, YV.alpha(0xff00_0000, 0.4 * alpha))
        c.setFillColor(YV.cg(YV.alpha(0xff00_0000, 0.4 * alpha)))
        c.addPath(CGPath(roundedRect: r, cornerWidth: 12, cornerHeight: 12, transform: nil))
        c.fillPath()
        c.restoreGState()
    }

    // MARK: Baking

    private static func bakeDisc() -> UIImage {
        let pad: CGFloat = 70
        let size = disc + pad * 2
        let cx = size / 2
        let r = disc / 2
        return YV.bake(size, size) { c in
            c.saveGState()
            c.yvShadow(45, 0x9900_0000, dy: 50)
            c.setFillColor(YV.cg(0xff0c_0c0c))
            c.fillEllipse(in: CGRect(x: cx - r, y: cx - r, width: r * 2, height: r * 2))
            c.restoreGState()
            func ring(_ radius: CGFloat, _ width: CGFloat, _ color: UInt32) {
                c.setStrokeColor(YV.cg(color))
                c.setLineWidth(width)
                c.strokeEllipse(in: CGRect(x: cx - radius, y: cx - radius, width: radius * 2, height: radius * 2))
            }
            // Grooves: fine rings, a little lighter every 4 px.
            var g = r * 0.39
            while g < r * 0.965 {
                ring(g, 1.4, 0xff1a_1a1a)
                g += 4
            }
            // The smooth run-in at the edge and the ring around the label.
            ring(r * 0.982, r * 0.024, 0x12ff_ffff)
            ring(r * 0.381, 3, 0x0dff_ffff)
            ring(r - 1, 2, 0xff05_0505)
        }
    }

    /// The record's light: two soft wedges of white, a sweep baked into a picture that turns.
    private static func bakeSheen() -> UIImage {
        let r = disc / 2 - 2
        let stops: [(CGFloat, CGFloat)] = [(0, 0), (0.105, 0x17), (0.18, 0), (0.545, 0), (0.605, 0x12), (0.68, 0), (1, 0)]
        func alphaAt(_ f: CGFloat) -> CGFloat {
            for i in 1..<stops.count where f <= stops[i].0 {
                let a = stops[i - 1]
                let b = stops[i]
                return YV.lerp(a.1, b.1, YV.seg(f, a.0, b.0)) / 255
            }
            return 0
        }
        return YV.bake(disc, disc) { c in
            let cx = disc / 2
            for i in 0..<360 {
                let a0 = CGFloat(i) * .pi / 180
                let a1 = CGFloat(i + 1) * .pi / 180 + 0.002
                let alpha = alphaAt((CGFloat(i) + 0.5) / 360)
                if alpha <= 0 { continue }
                c.setFillColor(UIColor(white: 1, alpha: alpha).cgColor)
                c.move(to: CGPoint(x: cx, y: cx))
                c.addArc(center: CGPoint(x: cx, y: cx), radius: r, startAngle: a0, endAngle: a1, clockwise: false)
                c.closePath()
                c.fillPath()
            }
        }
    }

    private static func bakeLogoLabel(_ logoWhite: UIImage) -> UIImage {
        let size = label
        return YV.bake(size, size) { c in
            c.saveGState()
            c.addEllipse(in: CGRect(x: 0, y: 0, width: size, height: size))
            c.clip()
            c.yvRadial(YV.gradient([0xffff_b74d, amber, 0xfff5_7c00], [0, 0.55, 1]), size / 2, size / 2, size / 2)
            c.restoreGState()
            let lw = size * 0.46
            logoWhite.draw(in: CGRect(x: (size - lw) / 2, y: (size - lw) / 2, width: lw, height: lw))
            c.setStrokeColor(YV.cg(0x2e00_0000))
            c.setLineWidth(20)
            c.strokeEllipse(in: CGRect(x: 10, y: 10, width: size - 20, height: size - 20))
        }
    }

    private static func bakePolaroid(_ photo: UIImage, _ name: String, _ tp: YVPaint) -> UIImage {
        let pad: CGFloat = 40
        return YV.bake(300 + pad * 2, 380 + pad * 2) { c in
            c.saveGState()
            c.yvShadow(24, 0x7300_0000, dy: 18)
            c.yvFill(CGRect(x: pad, y: pad, width: 300, height: 380), cream)
            c.restoreGState()
            let img = photo.yvScaledCrop(276, 300).yvFiltered(.saturation(0.85))
            img.draw(at: CGPoint(x: pad + 12, y: pad + 12))
            var text = name
            while tp.width(text) > 270 && text.count > 3 { text = String(text.dropLast(2)) + "…" }
            c.yvText(text, pad + 150 - tp.width(text) / 2, pad + 312 + 46, tp)
        }
    }
}
