import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// NEON: one camera gliding down a street of signs. The frame around each cover is a lit tube: it
/// un-draws as the camera leaves, draws itself onto the next cover from the corner, and flickers
/// once. Glow sits on display type only; lyrics stay plain so they can be read.
final class YVNeonScene: YearScene {
    private static let bg: UInt32 = 0xff07_060d
    private static let bg2: UInt32 = 0xff14_0b26
    private static let cyan: UInt32 = 0xff3c_f2ff
    private static let mag: UInt32 = 0xffff_3ea5
    private static let amber: UInt32 = 0xffff_b347
    private static let text: UInt32 = 0xfff5_f7ff
    private static let sign: CGFloat = 1720
    private static let cols: [UInt32] = [cyan, mag, cyan, mag, amber]

    private static func tube(_ c: UInt32) -> UInt32 { YV.mix(0xffff_ffff, c, 0.45) }

    private struct Sign {
        let back: UIImage?
        let art: UIImage
        let rank: (UIImage, CGFloat)
        let title: (UIImage, CGFloat)
        let artist: YVText
        let lyric: YVLyricStack
        let plays: YVText
        let color: UInt32
    }

    private let d: YearVideoData
    private let s: YVStrings
    private let songs: [YVSong]
    private let grain = YVGrain(seed: 11)
    private let wordmark: YVWordmark
    private let sky = YV.gradient([YVNeonScene.bg, YVNeonScene.bg2], [0, 1])
    /// A faint line every fourth row, like a screen.
    private let scan: [CGRect] = stride(from: CGFloat(3), to: YVTimeline.h, by: 4).map {
        CGRect(x: 0, y: $0, width: YVTimeline.w, height: 1)
    }

    // The cover frame: one outline, glow baked per colour.
    private let frameRect = CGRect(x: 136, y: 312, width: 808, height: 808)
    private let frame: YVOutline
    private var glowFor: [UInt32: UIImage] = [:]

    private let signs: [Sign]
    private let kick: YVText
    private let introYour: (UIImage, CGFloat)
    private let introYear: (UIImage, CGFloat)
    private let introMusic: (UIImage, CGFloat)
    private let introName: YVText
    private let statLabel: (UIImage, CGFloat)
    private let bigNum: YVPaint
    private let statSub: YVText
    private let midNum: YVPaint
    private let monoSmall: YVPaint
    private let head: (UIImage, CGFloat)
    private let rowTitles: [(UIImage, CGFloat)]
    private let rowCovers: [UIImage]
    private let rowOutlines: [YVOutline]
    private let rowArtist: YVPaint
    private let rowRank: YVPaint
    private let aoyName: (UIImage, CGFloat)?
    private let recap: YVText
    private let aoyLabel: YVText

    init(_ d: YearVideoData) {
        let f = YVFonts.shared
        let text = Self.text
        let text70 = YV.alpha(text, 0.7)
        self.d = d
        s = d.strings
        songs = d.songs
        wordmark = YVWordmark(d.logo, color: text)
        frame = YVOutline(CGRect(x: 136, y: 312, width: 808, height: 808), radius: 28)

        let strings = d.strings
        let lyricP = yvPaint(f.dmSans, 56, text, 700, tracking: -0.01)
        signs = d.songs.enumerated().map { k, song in
            let c = Self.cols[k]
            return Sign(
                back: song.photo.map { Self.bakeBackdrop($0, c) },
                art: song.cover.yvRounded(760, 760, 20),
                rank: yvGlowText("#" + song.rank, yvPaint(f.bigShoulders, 96, text, tracking: 0.02), glow: c),
                title: Self.fitGlow(song.title.uppercased(), yvPaint(f.bigShoulders, 112, text, tracking: 0.02), 936, c),
                artist: YVText(song.artist, yvPaint(f.dmSans, 34, text70, 500), width: 936, align: .center, maxLines: 1),
                lyric: YVLyricStack(song.lines, lyricP, width: 936, k: k, align: .center, spacing: 1.15),
                plays: YVText(strings.plays(song.plays).uppercased(), yvPaint(f.mono, 30, YV.alpha(text, 0.6), 500, tracking: 0.06),
                              width: 936, align: .center),
                color: c
            )
        }
        kick = YVText(strings.topSong.uppercased(), yvPaint(f.mono, 28, text70, 500, tracking: 0.08), width: 700)

        let yearText = String(d.year)
        let your = strings.introYour.components(separatedBy: yearText).first?
            .trimmingCharacters(in: .whitespaces).uppercased() ?? ""
        introYour = yvGlowText(your.isEmpty ? strings.introYour.uppercased() : your,
                               yvPaint(f.bigShoulders, 210, text), glow: Self.cyan)
        introYear = yvGlowText(yearText, yvPaint(f.bigShoulders, 400, text), glow: Self.amber, strength: 1.4)
        var music = strings.introInMusic
        while music.hasSuffix(".") { music.removeLast() }
        introMusic = yvGlowText(music.uppercased(), yvPaint(f.bigShoulders, 210, text), glow: Self.cyan)
        introName = YVText(strings.title.uppercased() + " · BLAZIFY", yvPaint(f.mono, 30, text70, 500, tracking: 0.08), width: 936)

        statLabel = yvGlowText(strings.minutesLabel.uppercased(), yvPaint(f.mono, 32, text, 500, tracking: 0.08),
                               glow: Self.cyan, strength: 0.6)
        bigNum = yvPaint(f.bigShoulders, 360, Self.tube(Self.amber), tnum: true)
        statSub = YVText(strings.days.uppercased(), yvPaint(f.mono, 32, text70, 500, tracking: 0.08), width: 936)
        midNum = yvPaint(f.bigShoulders, 150, text)
        let mono = yvPaint(f.mono, 28, YV.alpha(text, 0.65), 500, tracking: 0.08)
        monoSmall = mono

        head = yvGlowText(strings.title.uppercased(), yvPaint(f.bigShoulders, 130, text), glow: Self.amber)
        rowTitles = (0..<5).map { i in
            let k = 4 - i
            return Self.fitGlow(d.songs[k].title.uppercased(), yvPaint(f.bigShoulders, 60, text, tracking: 0.02), 640,
                                Self.cols[k], strength: 0.6)
        }
        rowCovers = (0..<5).map { i in d.songs[4 - i].cover.yvRounded(140, 140, 10) }
        rowOutlines = (0..<5).map { i in
            let y = 440 + CGFloat(i) * 176
            return YVOutline(CGRect(x: 158, y: y - 7, width: 164, height: 164), radius: 16)
        }
        rowArtist = yvPaint(f.dmSans, 28, YV.alpha(text, 0.65), 500)
        rowRank = yvPaint(f.mono, 30, YV.alpha(text, 0.6), 500)
        aoyName = d.topArtist.map { Self.fitGlow($0.uppercased(), yvPaint(f.bigShoulders, 100, text), 936, Self.cyan) }
        recap = YVText(strings.recap.uppercased(), mono, width: 936)
        aoyLabel = YVText(strings.artistOfYear.uppercased(), mono, width: 936)
    }

    func draw(_ c: CGContext, _ t: CGFloat) {
        c.yvLinear(sky, 0, YVTimeline.h)
        var moves = [YVMove(start: YVTimeline.stats, to: 1, dur: 0.7, ease: YVEase.quint)]
        for k in songs.indices {
            moves.append(YVMove(start: YVTimeline.moveStart(k), to: CGFloat(k) + 2, dur: 0.7, ease: YVEase.quint))
        }
        moves.append(YVMove(start: YVTimeline.collect, to: 7, dur: 0.7, ease: YVEase.quint))
        let cam = YV.keyed(t, 0, moves)

        for i in 0...7 {
            let top = (CGFloat(i) - cam) * Self.sign
            if top > YVTimeline.h || top < -Self.sign - 200 { continue }
            c.saveGState()
            c.translateBy(x: 0, y: top)
            switch i {
            case 0: drawIntro(c, t)
            case 1: drawStats(c, t)
            case 7: drawFinale(c, t)
            default: drawSong(c, t, i - 2, cam)
            }
            c.restoreGState()
        }
        c.setFillColor(YV.cg(0x08ff_ffff))
        c.fill(scan)
        wordmark.draw(c, t)
        grain.draw(c, t, alpha: 0.045)
    }

    private func drawIntro(_ c: CGContext, _ t: CGFloat) {
        let p = YV.an(t, 0, 0.5, YVEase.expo)
        if p > 0 {
            c.saveGState()
            c.yvShadow(10, YV.alpha(Self.amber, 0.8))
            c.setStrokeColor(YV.cg(Self.tube(Self.amber)))
            c.setLineWidth(4)
            c.setLineCap(.round)
            c.move(to: CGPoint(x: 72, y: 1212))
            c.addLine(to: CGPoint(x: 72 + 936 * p, y: 1212))
            c.strokePath()
            c.restoreGState()
        }
        let items: [((UIImage, CGFloat), CGFloat)] = [(introYour, 440), (introYear, 620), (introMusic, 980)]
        for (i, item) in items.enumerated() {
            let l = YV.land(t, 0.2 + CGFloat(i) * 0.07, nil, dy: 30)
            c.yvImage(item.0.0, 72 - item.0.1, item.1 - item.0.1 + l.dy, alpha: l.alpha)
        }
        let l = YV.land(t, 0.54, nil, dy: 20)
        introName.draw(c, 72, 1250 + l.dy, alpha: l.alpha)
    }

    private func drawStats(_ c: CGContext, _ t: CGFloat) {
        let stats = YVTimeline.stats
        var l = YV.land(t, stats + 0.3, nil, dy: 20)
        c.yvImage(statLabel.0, 72 - statLabel.1, 380 - statLabel.1 + l.dy, alpha: l.alpha)
        l = YV.land(t, stats + 0.3, nil, dy: 30)
        let counted = Int(CGFloat(d.minutes) * YV.an(t, stats + 0.35, 0.9, YVEase.expo))
        c.saveGState()
        c.yvShadow(24, YV.alpha(Self.amber, 0.5 * l.alpha))
        c.yvText(YV.fmt(counted), 60, 440 + 330 + l.dy, bigNum, alpha: l.alpha)
        c.restoreGState()
        l = YV.land(t, stats + 1.1, nil, dy: 20)
        statSub.draw(c, 72, 800 + l.dy, alpha: l.alpha)
        smallStat(c, t, stats + 1.1, YV.fmt(d.songsPlayed), s.songsPlayed, 72)
        smallStat(c, t, stats + 1.17, YV.fmt(d.artistCount), s.artists, 560)
    }

    private func smallStat(_ c: CGContext, _ t: CGFloat, _ at: CGFloat, _ n: String, _ label: String, _ x: CGFloat) {
        let l = YV.land(t, at, nil, dy: 20)
        c.yvText(n, x, 960 + 135 + l.dy, midNum, alpha: l.alpha)
        c.yvText(label.uppercased(), x, 960 + 180 + l.dy, monoSmall, alpha: l.alpha)
    }

    private func glow(_ color: UInt32) -> UIImage {
        if let hit = glowFor[color] { return hit }
        let made = bakeFrameGlow(color)
        glowFor[color] = made
        return made
    }

    private func drawSong(_ c: CGContext, _ t: CGFloat, _ k: Int, _ cam: CGFloat) {
        let g = signs[k]
        // The artist's photo, duotoned, drifting slower than the street.
        if let back = g.back {
            c.yvImage(back, 0, -100 + (CGFloat(k + 2) - cam) * 520, w: YVTimeline.w, h: YVTimeline.h)
        }

        let push = 1 + 0.04 * YV.seg(t, YVTimeline.song[k], YVTimeline.songEnd(k))
        c.saveGState()
        c.translateBy(x: 540, y: 720)
        c.scaleBy(x: push, y: push)
        c.translateBy(x: -540, y: -720)
        c.yvImage(g.art, 160, 340)
        c.restoreGState()

        let m = YVTimeline.moveStart(k)
        let next = k < 4 ? YVTimeline.moveStart(k + 1) : YVTimeline.collect
        let on = YV.an(t, m + 0.2, 0.35, YVEase.expo)
        let off = YV.an(t, next, 0.35, YVEase.accel)
        let fl = flicker(t, m + 0.55)
        let lit = on * (1 - off) * fl
        if on > 0 && off < 1 {
            let len = frame.length
            let path = off > 0 ? frame.segment(len * off, len) : frame.segment(0, len * on)
            c.saveGState()
            c.setAlpha(fl)
            c.setStrokeColor(YV.cg(Self.tube(g.color)))
            c.setLineWidth(4)
            c.setLineCap(.round)
            c.addPath(path)
            c.strokePath()
            c.restoreGState()
            c.yvImage(glow(g.color), frameRect.minX - 60, frameRect.minY - 60, alpha: lit)
        }
        let textOn = 0.25 + 0.75 * on * fl
        c.yvImage(g.rank.0, 72 - g.rank.1, 150 - g.rank.1, alpha: textOn)
        if k == 4 { kick.draw(c, 250, 180) }
        c.yvImage(g.title.0, 540 - g.title.0.size.width / 2, 1160 - g.title.1, alpha: textOn)
        g.artist.draw(c, 72, 1284)
        if g.lyric.isEmpty {
            let l = YV.land(t, YVTimeline.song[k] + 0.3, nil, dy: 20)
            g.plays.draw(c, 72, 1360 + l.dy, alpha: l.alpha)
        } else {
            g.lyric.draw(c, 72, 1350, t, mode: .fade)
        }
    }

    private func drawFinale(_ c: CGContext, _ t: CGFloat) {
        let collect = YVTimeline.collect
        c.yvImage(head.0, 72 - head.1, 236 - head.1)
        for i in 0..<5 {
            let k = 4 - i
            let y = 440 + CGFloat(i) * 176
            let p = YV.an(t, collect + 0.35 + CGFloat(i) * 0.07, 0.35, YVEase.expo)
            let a = 0.25 + 0.75 * p
            c.yvText(songs[k].rank, 72, y + 86, rowRank, alpha: a)
            c.yvImage(rowCovers[i], 170, y + 5, alpha: a)
            // A small tube draws round each cover, one after another.
            let outline = rowOutlines[i]
            if p > 0 {
                c.saveGState()
                c.yvShadow(8, YV.alpha(Self.cols[k], 0.7))
                c.setStrokeColor(YV.cg(Self.tube(Self.cols[k])))
                c.setLineWidth(3)
                c.setLineCap(.round)
                c.addPath(outline.segment(0, outline.length * p))
                c.strokePath()
                c.restoreGState()
            }
            let tt = rowTitles[i]
            c.yvImage(tt.0, 350 - tt.1, y + 22 - tt.1, alpha: a)
            c.yvText(songs[k].artist, 350, y + 120, rowArtist, alpha: a)
        }
        var l = YV.land(t, collect + 0.75, nil, dy: 20)
        if let aoyName {
            aoyLabel.draw(c, 72, 1340 + l.dy, alpha: l.alpha)
            l = YV.land(t, collect + 0.8, nil, dy: 20)
            c.yvImage(aoyName.0, 72 - aoyName.1, 1382 - aoyName.1 + l.dy, alpha: l.alpha)
        }
        l = YV.land(t, collect + 0.87, nil, dy: 20)
        recap.draw(c, 72, 1494 + l.dy, alpha: l.alpha)
    }

    private func flicker(_ t: CGFloat, _ t0: CGFloat) -> CGFloat {
        let x = t - t0
        if x < 0 || x > 0.14 { return 1 }
        let steps: [CGFloat] = [1, 0.35, 1, 0.6, 1]
        return steps[min(Int(x / 0.028), 4)]
    }

    // MARK: Baking

    /// Shrinks the type until `text` fits `max`, then bakes it with its glow.
    private static func fitGlow(_ text: String, _ p: YVPaint, _ max: CGFloat, _ c: UInt32,
                                strength: CGFloat = 1) -> (UIImage, CGFloat) {
        var q = p
        while q.width(text) > max && q.font.pointSize > 24 { q = q.sized(q.font.pointSize * 0.94) }
        return yvGlowText(text, q, glow: c, strength: strength)
    }

    private func bakeFrameGlow(_ color: UInt32) -> UIImage {
        let r = CGRect(x: 60, y: 60, width: frameRect.width, height: frameRect.height)
        return YV.bake(frameRect.width + 120, frameRect.height + 120) { c in
            let path = CGPath(roundedRect: r, cornerWidth: 28, cornerHeight: 28, transform: nil)
            c.setLineWidth(6)
            c.saveGState()
            c.yvShadow(24, YV.alpha(color, 0.6))
            c.setStrokeColor(YV.cg(YV.alpha(color, 0.35)))
            c.addPath(path)
            c.strokePath()
            c.restoreGState()
            c.saveGState()
            c.yvShadow(6, YV.alpha(color, 0.8))
            c.setStrokeColor(YV.cg(YV.alpha(color, 0.7)))
            c.addPath(path)
            c.strokePath()
            c.restoreGState()
        }
    }

    /// Grey photo, shadows dark, highlights in the sign's colour, soft, fading out at top and bottom, at 18 %.
    private static func bakeBackdrop(_ photo: UIImage, _ tint: UInt32) -> UIImage {
        let duo = YVColorMatrix.grayscale(1.2, brightness: 0.9)
            .then(.scale(CGFloat((tint >> 16) & 0xff) / 255, CGFloat((tint >> 8) & 0xff) / 255, CGFloat(tint & 0xff) / 255))
        let g = photo.yvScaledCrop(540, 960).yvFiltered(duo).yvSoftBlur(6)
        return YV.bake(540, 960) { c in
            g.draw(in: CGRect(x: 0, y: 0, width: 540, height: 960), blendMode: .normal, alpha: 0.18)
            c.setBlendMode(.destinationIn)
            c.yvLinear(YV.gradient([0, 0xff00_0000, 0xff00_0000, 0], [0, 0.22, 0.7, 1]), 0, 960)
        }
    }
}
