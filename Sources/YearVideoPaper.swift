import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// PAPER: a magazine laid out as spreads side by side. Between songs the text and the pictures
/// slide at slightly different times, so the layers peel apart and meet again; the giant rank
/// number never leaves, it rolls to the next one, and at the end shrinks into the contents page.
/// Each new cover arrives with a hard top-to-bottom wipe, like a page being printed.
final class YVPaperScene: YearScene {
    private static let paper: UInt32 = 0xfff4_efe6
    private static let ink: UInt32 = 0xff14_1210
    private static let ink2: UInt32 = 0xff6b_645a
    private static let rule: UInt32 = 0xffd9_d1c3
    private static let acc: UInt32 = 0xffe8_541e
    private static let w: CGFloat = 1080
    private static let row0: CGFloat = 480
    private static let step: CGFloat = 172

    private let d: YearVideoData
    private let s: YVStrings
    private let songs: [YVSong]
    private let grain = YVGrain(seed: 5)
    private let wordmark: YVWordmark

    private let folioP: YVPaint
    private let capP: YVPaint
    private let capSmall: YVPaint
    private let bodyP: YVPaint

    // Spread 0.
    private let h1: YVText
    private let h2: YVText
    private let h3: YVText
    // Spread 1.
    private let bigNum: YVPaint
    private let statSub: YVText
    private let midNum: YVPaint
    // Spreads 2–6.
    private let arts: [UIImage]
    private let photos: [UIImage?]
    private let titles: [YVText]
    private let artistsL: [YVText]
    private let quotes: [YVLyricStack]
    private let noLyrics: [YVText]
    private let quoteMark: YVPaint
    private let marker = YV.alpha(YVPaperScene.acc, 0.24)
    // Spread 7.
    private let inThisIssue: YVText
    private let rowCovers: [UIImage]
    private let rowNum: YVPaint
    private let rowTitle: YVPaint
    private let rowArtist: YVPaint
    private let aoyName: YVText?
    private let recapL: YVText
    // The numeral.
    private let numP: YVPaint
    private let numCells: [String]

    init(_ d: YearVideoData) {
        let f = YVFonts.shared
        let ink = Self.ink
        let ink2 = Self.ink2
        self.d = d
        s = d.strings
        songs = d.songs
        wordmark = YVWordmark(d.logo, color: ink)
        let strings = d.strings
        func serif(_ size: CGFloat, _ color: UInt32) -> YVPaint { yvPaint(f.serif, size, color, tracking: -0.01) }
        func serifI(_ size: CGFloat, _ color: UInt32) -> YVPaint { yvPaint(f.serifItalic, size, color) }

        let cap = yvPaint(f.mono, 22, ink2, 400, tracking: 0.06)
        let body = yvPaint(f.dmSans, 32, ink2, 500)
        folioP = yvPaint(f.mono, 24, ink2, 400, tracking: 0.06)
        capP = cap
        capSmall = cap.sized(18)
        bodyP = body

        h1 = YVText(strings.introYour + ",", serif(200, ink), width: 1000, spacing: 0.9, maxLines: 1)
        h2 = YVText(strings.introInMusic, serifI(200, Self.acc), width: 1000, spacing: 0.9, maxLines: 1)
        h3 = YVText(strings.issueFor, body, width: 936)

        bigNum = yvPaint(f.serif, 300, ink, tracking: -0.03, tnum: true)
        statSub = YVText(strings.days, serifI(72, ink), width: 936, spacing: 1.0)
        midNum = yvPaint(f.serif, 140, ink)

        arts = d.songs.map { Self.printed($0.cover.yvScaledCrop(616, 616)) }
        photos = d.songs.map { song in
            song.photo.map { Self.printed($0.yvScaledCrop(216, 276).yvFiltered(.grayscale(1.15))) }
        }
        titles = d.songs.map { YVText($0.title, serif(96, ink), width: 936, spacing: 0.95, maxLines: 1) }
        artistsL = d.songs.map { YVText($0.artist, body, width: 936, maxLines: 1) }
        let quoteP = serifI(64, ink)
        quotes = d.songs.enumerated().map { k, song in YVLyricStack(song.lines, quoteP, width: 620, k: k, spacing: 1.08) }
        let noLyricsP = yvPaint(f.mono, 26, ink2, 400, tracking: 0.06)
        noLyrics = d.songs.map { YVText(strings.noLyrics($0.plays).uppercased(), noLyricsP, width: 560) }
        quoteMark = yvPaint(f.serif, 64, Self.acc)

        inThisIssue = YVText(strings.inThisIssue, serif(130, ink), width: 936, maxLines: 1)
        rowCovers = (0..<5).map { i in Self.printed(d.songs[4 - i].cover.yvScaledCrop(130, 130)) }
        rowNum = yvPaint(f.serif, 120, ink, tracking: -0.04)
        rowTitle = yvPaint(f.serif, 56, ink)
        rowArtist = yvPaint(f.dmSans, 26, ink2, 500)
        aoyName = d.topArtist.map { YVText($0, serifI(84, ink), width: 936, maxLines: 1) }
        recapL = YVText(strings.recap, body, width: 936)

        numP = yvPaint(f.serif, 600, ink, tracking: -0.04)
        numCells = [""] + d.songs.map(\.rank)
    }

    func draw(_ c: CGContext, _ t: CGFloat) {
        c.yvFill(CGRect(x: 0, y: 0, width: Self.w, height: YVTimeline.h), Self.paper)
        let camT = cam(t)
        let camI = cam(t - 0.06) // the picture layer peels 60 ms behind the words

        // The giant numeral sits under the pictures.
        let fl = YV.an(t, YVTimeline.collect + 0.1, 0.55, YVEase.expo)
        c.saveGState()
        c.translateBy(x: YV.lerp(58, 72, fl), y: YV.lerp(300, Self.row0 + 23, fl))
        c.scaleBy(x: YV.lerp(1, 0.2, fl), y: YV.lerp(1, 0.2, fl))
        c.yvOdometer(numCells, YV.rankIndex(t), 0, 0, 520, numP, 760,
                     colorOf: { $0 == 5 ? Self.acc : Self.ink }, baseline: 468)
        c.restoreGState()

        // Pictures.
        for i in 2...7 {
            let x = (CGFloat(i) - camI) * Self.w
            if x <= -Self.w || x >= Self.w { continue }
            c.saveGState()
            c.translateBy(x: x, y: 0)
            if i == 7 { drawContentsPictures(c) } else { drawPictures(c, t, i - 2) }
            c.restoreGState()
        }
        // Words.
        for i in 0...7 {
            let x = (CGFloat(i) - camT) * Self.w
            if x <= -Self.w || x >= Self.w { continue }
            c.saveGState()
            c.translateBy(x: x, y: 0)
            switch i {
            case 0: drawIntro(c, t)
            case 1: drawStats(c, t)
            case 7: drawContents(c, t)
            default: drawSongWords(c, t, i - 2)
            }
            c.restoreGState()
        }
        grain.draw(c, t, alpha: 0.035)
        wordmark.draw(c, t)
    }

    private func cam(_ t: CGFloat) -> CGFloat {
        var moves = [YVMove(start: YVTimeline.stats, to: 1, dur: 0.65, ease: YVEase.sine)]
        for k in songs.indices {
            moves.append(YVMove(start: YVTimeline.moveStart(k), to: CGFloat(k) + 2, dur: YVTimeline.moveDur(k), ease: YVEase.sine))
        }
        moves.append(YVMove(start: YVTimeline.collect, to: 7, dur: 0.65, ease: YVEase.sine))
        return YV.keyed(t, 0, moves)
    }

    private func folio(_ c: CGContext, _ left: String, _ right: String, ruleP: CGFloat = 1) {
        c.yvText(left, 72, 252, folioP)
        c.yvText(right, 1008 - folioP.width(right), 252, folioP)
        c.yvFill(CGRect(x: 72, y: 276, width: 936 * ruleP, height: 2), Self.rule)
    }

    private func drawIntro(_ c: CGContext, _ t: CGFloat) {
        folio(c, s.folio, "VOL. \(d.year)", ruleP: YV.an(t, 0, 0.5, YVEase.expo))
        var l = YV.land(t, 0.4, nil)
        h1.draw(c, 72, 560 + l.dy, alpha: l.alpha)
        l = YV.land(t, 0.47, nil)
        h2.draw(c, 72, 740 + l.dy, alpha: l.alpha)
        l = YV.land(t, 0.6, nil, dy: 20)
        h3.draw(c, 72, 1000 + l.dy, alpha: l.alpha)
    }

    private func drawStats(_ c: CGContext, _ t: CGFloat) {
        let stats = YVTimeline.stats
        folio(c, "\(s.folio) \(d.year)", s.numbers)
        let counted = Int(CGFloat(d.minutes) * YV.an(t, stats + 0.35, 0.9, YVEase.expo))
        c.yvText(YV.fmt(counted), 64, 400 + 250, bigNum)
        let l = YV.land(t, stats + 1, nil, dy: 20)
        statSub.draw(c, 72, 700 + l.dy, alpha: l.alpha)
        c.yvFill(CGRect(x: 72, y: 940, width: 936, height: 2), Self.rule)
        stat(c, t, stats + 1.1, s.songsPlayed, YV.fmt(d.songsPlayed), 72)
        stat(c, t, stats + 1.17, s.artists, YV.fmt(d.artistCount), 560)
    }

    private func stat(_ c: CGContext, _ t: CGFloat, _ at: CGFloat, _ label: String, _ n: String, _ x: CGFloat) {
        let l = YV.land(t, at, nil, dy: 20)
        c.yvText(label.uppercased(), x, 1004 + l.dy, capP, alpha: l.alpha)
        c.yvText(n, x, 1130 + l.dy, midNum, alpha: l.alpha)
    }

    private func drawPictures(_ c: CGContext, _ t: CGFloat, _ k: Int) {
        let even = k % 2 == 1
        // Hard print wipe, top to bottom, with a slow push-in inside it.
        let p = YV.an(t, YVTimeline.moveStart(k) + 0.15, 0.5, YVEase.expo)
        if p > 0 {
            c.saveGState()
            c.clip(to: CGRect(x: 392, y: 380, width: 616, height: 616 * p))
            let push = 1 + 0.04 * YV.seg(t, YVTimeline.song[k], YVTimeline.songEnd(k))
            c.translateBy(x: 700, y: 688)
            c.scaleBy(x: push, y: push)
            c.translateBy(x: -700, y: -688)
            c.yvImage(arts[k], 392, 380)
            c.restoreGState()
        }
        if let photo = photos[k] { c.yvImage(photo, even ? 72 : 792, 1252) }
    }

    private func drawSongWords(_ c: CGContext, _ t: CGFloat, _ k: Int) {
        let song = songs[k]
        let even = k % 2 == 1
        folio(c, "\(s.folio) \(d.year)", k == 4 ? s.topSong.uppercased() : s.number(song.rank))
        titles[k].draw(c, 72, 1034)
        artistsL[k].draw(c, 72, 1140)
        c.yvText(s.plays(song.plays).uppercased(), 72, 1216, capP)
        if photos[k] != nil {
            c.yvText(String(song.artist.uppercased().prefix(22)), even ? 72 : 792, 1556, capSmall)
        }
        let qx: CGFloat = even ? 380 : 72
        if quotes[k].isEmpty {
            noLyrics[k].draw(c, qx, 1250)
        } else {
            let v = quotes[k].visibility(t)
            c.yvText("“", qx - 44, 1236 + 52, quoteMark, alpha: v)
            quotes[k].draw(c, qx, 1236, t, mode: .marker, marker: marker)
        }
    }

    private func drawContentsPictures(_ c: CGContext) {
        for (i, b) in rowCovers.enumerated() { c.yvImage(b, 242, Self.row0 + CGFloat(i) * Self.step + 10) }
    }

    private func drawContents(_ c: CGContext, _ t: CGFloat) {
        let collect = YVTimeline.collect
        folio(c, "\(s.folio) \(d.year)", s.contents)
        inThisIssue.draw(c, 72, 300)
        for i in 0..<5 {
            let k = 4 - i
            let song = songs[k]
            let y = Self.row0 + CGFloat(i) * Self.step
            c.yvFill(CGRect(x: 72, y: y, width: 936, height: 2), Self.rule)
            if i > 0 { c.yvText(song.rank, 72, y + 23 + 94, rowNum) }
            var title = song.title
            while rowTitle.width(title) > 470 && title.count > 4 {
                title = String(title.dropLast(2)).trimmingCharacters(in: .whitespaces) + "…"
            }
            c.yvText(title, 400, y + 70, rowTitle)
            c.yvText(song.artist, 400, y + 112, rowArtist)
            let pl = s.playsShort(song.plays).uppercased()
            c.yvText(pl, 1008 - capP.width(pl), y + 84, capP)
        }
        var l = YV.land(t, collect + 0.7, nil, dy: 20)
        if let aoyName {
            c.yvText(s.artistOfYear.uppercased(), 72, 1362 + l.dy, capP, alpha: l.alpha)
            l = YV.land(t, collect + 0.75, nil, dy: 20)
            aoyName.draw(c, 72, 1372 + l.dy, alpha: l.alpha)
        }
        l = YV.land(t, collect + 0.82, nil, dy: 20)
        recapL.draw(c, 72, 1478 + l.dy, alpha: l.alpha)
    }

    /// Pictures printed onto the paper: multiplied into its colour, so whites take the paper's tone.
    private static func printed(_ src: UIImage) -> UIImage {
        YV.bake(src.size.width, src.size.height, opaque: true) { c in
            c.yvFill(CGRect(origin: .zero, size: src.size), paper)
            src.draw(at: .zero, blendMode: .multiply, alpha: 1)
        }
    }
}
