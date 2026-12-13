import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// A phone with Blazify on it, drawn in code, for the What's new popup: the frame, the app's
/// screens laid out like the real ones (Home with its header, greeting card and search bar, the
/// mini player and tab bar, the player, the sheets), and for each feature a journey that starts
/// on Home, as the person will, and walks to it. Screens are laid out on a 150 × 320 screen,
/// the frame adds 5 all round. The same journeys as the Android app's.

enum PhoneMock {
    static let screenW: CGFloat = 150
    static let screenH: CGFloat = 320
    static let bezel: CGFloat = 5
    static let phoneW = screenW + 2 * bezel
    static let phoneH = screenH + 2 * bezel
    static let bezelColour = Color(red: 0x1B / 255, green: 0x1B / 255, blue: 0x1F / 255)

    // Where the mini player sits, as on the real Home: a pill just above the tab bar.
    static let miniLeft: CGFloat = 4.4
    static let miniTop: CGFloat = 261
    static let miniW: CGFloat = 141.2
    static let miniH: CGFloat = 22.7

    // Centres of the player's buttons, for the finger.
    static let playerMoreX: CGFloat = 131
    static let playerActionsY: CGFloat = 201.5
    static let playerRowY: CGFloat = 293.9
    static let playerRowX: [CGFloat] = [23.75, 57.8, 91.9, 126.25]

    /// Where the Trending shelf's arrow sits on Home, before scrolling.
    static let trendingArrowY: CGFloat = 276.5
    /// How far Home scrolls to bring the Trending shelf above the mini player.
    static let trendingScroll: CGFloat = 120

    /// Sample mood chips, as YouTube Music lists them under Home's search bar.
    static let moods = ["Energize", "Relax", "Feel good", "Commute", "Focus"]
    static let playlist = "Mira Vale Mix"
}

/// Everything one frame of a phone screen is drawn with.
struct Ph {
    let c: DemoColors
    let t: CGFloat
}

/// A journey: how long one loop lasts, the moment shown when still, and the drawing.
struct PhoneJourney {
    let loop: Double
    let stillAt: CGFloat
    let draw: (inout GraphicsContext, Ph) -> Void
}

/// The phone mock-up playing `demo`'s journey from Home. Hidden from VoiceOver: the card's words
/// say what it shows.
struct PhoneDemoView: View {
    let demo: WhatsNewDemo
    let playing: Bool

    static func hasJourney(_ demo: WhatsNewDemo) -> Bool { PhoneJourneys.journey(demo) != nil }

    var body: some View {
        if let journey = PhoneJourneys.journey(demo) {
            DemoCanvas(loop: journey.loop, stillAt: journey.stillAt, playing: playing, draw: { ctx, t, c in
                PhoneScreens.inPhone(&ctx, c) { screen in journey.draw(&screen, Ph(c: c, t: t)) }
            }, box: CGSize(width: PhoneMock.phoneW, height: PhoneMock.phoneH))
        }
    }
}

// MARK: Screens

enum PhoneScreens {
    typealias M = PhoneMock

    /// The phone, and `block` on its screen, clipped to the screen's rounded corners.
    static func inPhone(_ ctx: inout GraphicsContext, _ c: DemoColors, _ block: (inout GraphicsContext) -> Void) {
        let body = CGRect(x: 0, y: 0, width: M.phoneW, height: M.phoneH)
        ctx.fill(Path(roundedRect: body.offsetBy(dx: 2, dy: 7), cornerRadius: 25), with: .color(.black.opacity(0.22)))
        ctx.fill(Path(roundedRect: body, cornerRadius: 25), with: .color(M.bezelColour))
        ctx.stroke(Path(roundedRect: body, cornerRadius: 25), with: .color(.white.opacity(0.14)), lineWidth: 1)
        var screen = ctx
        screen.translateBy(x: M.bezel, y: M.bezel)
        screen.clip(to: Path(roundedRect: CGRect(x: 0, y: 0, width: M.screenW, height: M.screenH), cornerRadius: 20))
        block(&screen)
        // The status bar and the home indicator, on top of whatever the screen shows.
        screen.wnText("9:41", 10, 4, 5.5, c.ink, bold: true)
        screen.wnPill(c.ink, 132, 5, 8, 4, radius: 1)
        screen.wnPill(c.ink.wnFade(0.55), 59, 316.6, 32, 1.6)
        // The Dynamic Island.
        screen.wnPill(.black, 60, 3.5, 30, 8.5)
    }

    /// A bottom sheet `height` tall, `progress` of the way up, over a dimmed screen.
    static func sheet(_ ctx: inout GraphicsContext, _ p: Ph, _ progress: CGFloat, _ height: CGFloat,
                      _ content: (inout GraphicsContext, CGFloat) -> Void) {
        guard progress > 0 else { return }
        ctx.fill(Path(CGRect(x: 0, y: 0, width: M.screenW, height: M.screenH)), with: .color(.black.wnFade(0.32 * progress)))
        let top = M.screenH - height * progress
        ctx.fill(Path(roundedRect: CGRect(x: 0, y: top, width: M.screenW, height: height + 24), cornerRadius: 16),
                 with: .color(p.c.raised))
        ctx.wnPill(p.c.inkSoft.wnFade(0.4), 63, top + 5, 24, 3)
        content(&ctx, top)
    }

    /// The player growing out of the mini player, as it does when the mini player is tapped.
    static func fromMiniPlayer(_ ctx: inout GraphicsContext, _ progress: CGFloat, _ content: (inout GraphicsContext) -> Void) {
        guard progress > 0 else { return }
        let rect = CGRect(x: demoMix(M.miniLeft, 0, progress), y: demoMix(M.miniTop, 0, progress),
                          width: demoMix(M.miniW, M.screenW, progress), height: demoMix(M.miniH, M.screenH, progress))
        var clipped = ctx
        clipped.clip(to: Path(roundedRect: rect, cornerRadius: demoMix(M.miniH / 2, 20, progress)))
        clipped.wnFaded(min(1, progress * 2.5)) { layer in content(&layer) }
    }

    /// The finger, sized for the phone.
    static func tapAt(_ ctx: inout GraphicsContext, _ p: Ph, _ x: CGFloat, _ y: CGFloat, visible: CGFloat, tap: CGFloat) {
        ctx.wnFinger(p.c, x, y, visible: visible, tap: tap, size: 8)
    }

    /// The same greeting Home's card shows for the time of day.
    static var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5 ..< 12: "Good Morning 🌅"
        case 12 ..< 17: "Good Afternoon ☀️"
        case 17 ..< 21: "Good Evening 🌆"
        default: "Good Night 🌙"
        }
    }

    /// Home as Blazify draws it: header, greeting card with the hero picture, search bar, mood
    /// chips, Quick picks, and further down the Trending shelf; scrolled up by `scroll`.
    static func home(_ ctx: inout GraphicsContext, _ p: Ph, scroll: CGFloat = 0, account: Int = 0) {
        let c = p.c
        ctx.fill(Path(CGRect(x: 0, y: 0, width: M.screenW, height: M.screenH)), with: .color(c.panel))
        var page = ctx
        page.translateBy(x: 0, y: -scroll)
        // Header: account | logo + Blazify | settings, the two icons in the theme's colour.
        if account == 0 {
            page.wnIcon("person.crop.circle", 14.4, 27.7, 10, c.accent)
        } else {
            page.wnAvatar(String(WhatsNewDemos.accountNames[account].prefix(1)), 14.4, 27.7, 6.5, c.control, c.onControl)
        }
        page.wnPicture("blaze_logo", 49, 21.4, 12.6, 12.6)
        page.wnText("Blazify", 64, 20.6, 10.5, c.ink, bold: true)
        page.wnIcon("gearshape", 135.3, 27.7, 10, c.accent)

        // The greeting card in the song's colour, its words left, the hero spilling over its top.
        let card = CGRect(x: 5.6, y: 45, width: 138.4, height: 57)
        page.fill(Path(roundedRect: card, cornerRadius: 7.5),
                  with: .linearGradient(Gradient(colors: [c.accent, c.accent.mixed(with: .black, 0.3)]),
                                        startPoint: CGPoint(x: card.minX, y: card.minY),
                                        endPoint: CGPoint(x: card.maxX, y: card.maxY)))
        let onCard: Color = c.accent.isLight ? .black : .white
        page.wnText(greeting, 13, 49.5, 9, onCard, bold: true, maxWidth: 62, lines: 2)
        page.wnText("Music Lover", 13, 71.5, 7.5, onCard, bold: true, maxWidth: 60)
        page.wnPill(.black.opacity(0.28), 13, 85, 35, 11.5, radius: 4)
        page.wnCover(p.c, 4, note: false, 14.6, 86.6, 8.3, radius: 2)
        page.wnIcon("play.fill", 18.75, 90.75, 4.6, .white)
        page.wnText(demoText("For you"), 25.6, 87, 5.6, onCard, bold: true, maxWidth: 21)
        page.wnCover(p.c, 5, note: false, 51, 85, 11.5, radius: 3)
        var hero = page
        hero.clip(to: Path(CGRect(x: 0, y: 0, width: M.screenW, height: 102)))
        hero.wnPicture(c.dark ? "blaze_home_dark" : "blaze_home_light", 72, 18, 66, 84)

        // The search bar, with the recognition button at its end.
        page.wnPill(c.raised, 5.6, 111, 138.4, 20)
        page.wnIcon("magnifyingglass", 17, 121, 8, c.ink.wnFade(0.85))
        page.wnText(demoText("Search songs, albums, artists…"), 26, 117.8, 5.6, c.inkSoft, maxWidth: 92)
        page.wnIcon("mic.fill", 132, 121, 7, c.inkSoft)

        // Mood chips, running off the edge.
        var chipX: CGFloat = 4.4
        for mood in M.moods {
            let width = page.wnTextWidth(mood, 5) + 10
            page.wnPill(c.raised, chipX, 141, width, 11)
            page.wnCentredText(mood, chipX + width / 2, 146.5, 5, c.ink, bold: false)
            chipX += width + 3.5
        }

        // Quick picks: the title in the theme's colour, Play all, and a column of songs with the
        // next column peeking in from the right.
        page.wnText(demoText("Quick picks"), 4.7, 160.3, 7.5, c.accent, bold: true, maxWidth: 100)
        let playAllLabel = demoText("Play all")
        let playAll = page.wnTextWidth(playAllLabel, 4.5) + 9
        page.stroke(Path(roundedRect: CGRect(x: 145.3 - playAll, y: 160.6, width: playAll, height: 8.4), cornerRadius: 4.2),
                    with: .color(c.inkSoft.wnFade(0.7)), lineWidth: 0.6)
        page.wnCentredText(playAllLabel, 145.3 - playAll / 2, 164.8, 4.5, c.ink, bold: false)
        for i in 0 ..< 4 {
            let y = 176 + CGFloat(i) * 23
            page.wnCover(p.c, i, 5.3, y, 17, radius: 2)
            page.wnSongLines(c, demoSongs[i], 27.2, y + 2, titleSize: 5.6, maxWidth: 90)
            page.wnIcon("ellipsis", 123.4, y + 8.5, 6, c.ink)
            page.wnCover(p.c, i + 2, 140, y, 17, radius: 2)
        }

        // Trending, further down.
        page.wnText(demoText("Trending"), 4.7, 272, 7.5, c.accent, bold: true, maxWidth: 100)
        page.wnIcon("arrow.right", 140, M.trendingArrowY, 7, c.ink)
        for i in 0 ..< 3 {
            let y = 288 + CGFloat(i) * 23
            page.wnCentredText("\(i + 1)", 9, y + 8.5, 6.5, c.accent)
            page.wnCover(p.c, i + 3, 15.5, y, 17, radius: 2)
            page.wnSongLines(c, demoSongs[i + 3], 37.5, y + 2, titleSize: 5.6, maxWidth: 90)
        }

        // The shuffle button floats over the list.
        ctx.wnCircle(c.accent, 133.85, 245.1, 9.8)
        ctx.wnIcon("shuffle", 133.85, 245.1, 7.5, c.onAccent)
        miniPlayer(&ctx, p)
        tabBar(&ctx, p)
    }

    /// The mini player: a pill in the song's colour, the round cover ringed by the song's progress.
    static func miniPlayer(_ ctx: inout GraphicsContext, _ p: Ph) {
        let c = p.c
        let rect = CGRect(x: M.miniLeft, y: M.miniTop, width: M.miniW, height: M.miniH)
        ctx.fill(Path(roundedRect: rect, cornerRadius: M.miniH / 2),
                 with: .linearGradient(Gradient(colors: [c.accent, c.accent.mixed(with: .black, 0.62)]),
                                       startPoint: CGPoint(x: rect.minX, y: 0), endPoint: CGPoint(x: rect.maxX, y: 0)))
        let onMini: Color = c.accent.isLight ? .black : .white
        let cy = M.miniTop + M.miniH / 2
        ctx.wnCover(c, 0, note: false, 7.6, cy - 9, 18, radius: 9)
        ctx.wnCircle(.black.opacity(0.25), 16.6, cy, 9)
        ctx.wnArc(onMini.wnFade(0.9), 16.6, cy, 10.3, sweep: 120 + 40 * Double(p.t), width: 1.2)
        ctx.wnIcon("play.fill", 16.6, cy, 6, onMini)
        ctx.wnText(demoSongs[0].title, 31, M.miniTop + 3.4, 5.4, onMini, bold: true, maxWidth: 60)
        ctx.wnText(demoSongs[0].artist, 31, M.miniTop + 12, 4.6, onMini.wnFade(0.75), maxWidth: 60)
        for (i, button) in ["dot.radiowaves.left.and.right", "plus", "heart"].enumerated() {
            let cx = 100 + CGFloat(i) * 17.5
            ctx.wnRing(onMini.wnFade(0.35), cx, cy, 7, width: 0.6)
            ctx.wnIcon(button, cx, cy, 6, onMini)
        }
    }

    /// Home, Explore, Yours and Library, Home chosen.
    static func tabBar(_ ctx: inout GraphicsContext, _ p: Ph) {
        let c = p.c
        ctx.fill(Path(CGRect(x: 0, y: 287, width: M.screenW, height: 33)), with: .color(c.panel))
        let tabs = [("house.fill", "Home"), ("safari.fill", "Explore"), ("sparkles", "Yours"), ("books.vertical.fill", "Library")]
        for (i, tab) in tabs.enumerated() {
            let cx = 17.8 + CGFloat(i) * 38.13
            let active = i == 0
            ctx.wnIcon(tab.0, cx, 297.1, 7.5, active ? c.accent : c.inkSoft)
            ctx.wnCentredText(demoText(tab.1), cx, 306.8, 4.8, active ? c.accent : c.inkSoft, bold: active)
        }
    }

    /// The Classic player as Blazify draws it: Now playing over the playlist, the cover, the song
    /// with like and more, the seek bar, the controls, and Queue, Cast, Sleep timer and Lyrics
    /// along the bottom. `video` fades the song's video in behind it, as Video Art does.
    static func player(_ ctx: inout GraphicsContext, _ p: Ph, video: CGFloat = 0) {
        let c = p.c
        let full = CGRect(x: 0, y: 0, width: M.screenW, height: M.screenH)
        ctx.fill(Path(full), with: .color(c.panel))
        ctx.fill(Path(full), with: .linearGradient(Gradient(colors: [c.accent.mixed(with: c.panel, 0.45), c.panel]),
                                                   startPoint: .zero, endPoint: CGPoint(x: 0, y: 300)))
        if video > 0 { videoBackdrop(&ctx, p, video) }
        let words = c.ink.mixed(with: .white, Double(video))
        let soft = c.inkSoft.mixed(with: .white, Double(video))

        ctx.wnCentredText(demoText("Now playing"), 75, 19.4, 5.8, words)
        ctx.wnCentredText(M.playlist, 75, 27.7, 5, soft, bold: false)
        ctx.wnCover(c, 0, 11.6, 51.4, 126.8, radius: 12.5, alpha: 1 - video)

        ctx.wnText(demoSongs[0].title, 11.6, 192.6, 7.5, words, bold: true, maxWidth: 72)
        ctx.wnText(demoSongs[0].artist, 11.6, 202.6, 5.6, soft, maxWidth: 72)
        ctx.wnIcon("heart", 92.8, M.playerActionsY, 8, words)
        ctx.wnCircle(words, 112, M.playerActionsY, 7.2)
        ctx.wnIcon("paintpalette.fill", 112, M.playerActionsY, 6.4, c.panel)
        ctx.wnCircle(words, M.playerMoreX, M.playerActionsY, 7.2)
        ctx.wnIcon("ellipsis", M.playerMoreX, M.playerActionsY, 6.4, c.panel)

        ctx.wnPill(soft.wnFade(0.35), 11.6, 224.6, 126.8, 3.7)
        ctx.wnPill(video > 0.5 ? words : c.accent.mixed(with: .white, 0.35), 11.6, 224.6, 126.8 * (0.22 + 0.06 * p.t), 3.7)
        ctx.wnText("0:45", 12.5, 234.6, 4.8, words)
        ctx.wnText("3:49", 138.4 - ctx.wnTextWidth("3:49", 4.8), 234.6, 4.8, words)

        ctx.wnIcon("shuffle", 23.4, 263.4, 8, words)
        ctx.wnIcon("backward.fill", 47.2, 263.4, 8.5, words)
        ctx.wnPill(c.accent.mixed(with: .white, 0.5), 61.8, 250.4, 26, 26, radius: 8.5)
        ctx.wnIcon("pause.fill", 74.8, 263.4, 10, c.accent.mixed(with: .black, 0.65))
        ctx.wnIcon("forward.fill", 102.8, 263.4, 8.5, words)
        ctx.wnIcon("repeat", 126.25, 263.4, 8, words)

        let row = [("list.bullet", "Queue"), ("tv", "Cast"), ("moon", "Sleep timer"), ("quote.bubble", "Lyrics")]
        for (i, item) in row.enumerated() {
            ctx.wnIcon(item.0, M.playerRowX[i], M.playerRowY, 7, words)
            ctx.wnCentredText(demoText(item.1), M.playerRowX[i], 303.7, 4.6, words, bold: false)
        }
    }

    /// The song's video, in the mock: soft light drifting over a dark picture.
    static func videoBackdrop(_ ctx: inout GraphicsContext, _ p: Ph, _ video: CGFloat) {
        let full = CGRect(x: 0, y: 0, width: M.screenW, height: M.screenH)
        ctx.fill(Path(full), with: .color(WhatsNewDemos.videoDark.wnFade(video)))
        for k in 0 ..< 3 {
            let angle = p.t * 2 * .pi + CGFloat(k) * 2.1
            let centre = CGPoint(x: 75 + 55 * sin(angle), y: 100 + 50 * cos(angle * 1.3))
            let r = 60 + CGFloat(k) * 14
            ctx.fill(Path(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: r * 2, height: r * 2)),
                     with: .radialGradient(Gradient(colors: [p.c.covers[k].0.wnFade(0.8 * video), .clear]),
                                           center: centre, startRadius: 0, endRadius: r))
        }
        ctx.fill(Path(CGRect(x: 0, y: 120, width: M.screenW, height: M.screenH - 120)),
                 with: .linearGradient(Gradient(colors: [.clear, Color.black.wnFade(0.6 * video)]),
                                       startPoint: CGPoint(x: 0, y: 120), endPoint: CGPoint(x: 0, y: M.screenH)))
    }

    /// The player menu's last rows: sleep timer, equalizer, and 3D sound with its three modes.
    static func playerMenu(_ ctx: inout GraphicsContext, _ p: Ph, _ top: CGFloat, chosen: Int) {
        let c = p.c
        ctx.wnIcon("moon", 18, top + 22, 10, c.ink)
        ctx.wnText(demoText("Sleep timer"), 30, top + 18, 7.5, c.ink, maxWidth: 110)
        ctx.wnIcon("slider.vertical.3", 18, top + 44, 10, c.ink)
        ctx.wnText(demoText("Equaliser"), 30, top + 40, 7.5, c.ink, maxWidth: 110)
        ctx.wnIcon("headphones", 18, top + 66, 10, c.accent)
        ctx.wnText(demoText("3D sound"), 30, top + 62, 7.5, c.ink, bold: true, maxWidth: 110)
        for (i, mode) in [demoText("Off"), demoText("Surround"), "8D"].enumerated() {
            let x = 14 + CGFloat(i) * 42
            let selected = i == chosen
            ctx.wnPill(selected ? c.accent : c.control, x, top + 78, 38, 18)
            ctx.wnCentredText(mode, x + 19, top + 87, 6.5, selected ? c.onAccent : c.onControl)
        }
    }

    /// Centre of 3D sound's mode `index` in the menu, for the finger.
    static func spatialModeX(_ index: Int) -> CGFloat { 33 + CGFloat(index) * 42 }

    /// A note circling the cover, behind it and in front of it, as 8D sounds.
    static func orbitAroundCover(_ ctx: inout GraphicsContext, _ p: Ph, _ strength: CGFloat) {
        guard strength > 0 else { return }
        let cx: CGFloat = 75, cy: CGFloat = 114.8
        ctx.stroke(Path(ellipseIn: CGRect(x: cx - 70, y: cy - 18, width: 140, height: 36)),
                   with: .color(p.c.accent.wnFade(0.5 * strength)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
        let angle = p.t * 6 * .pi
        let depth = sin(angle)
        let size = 12 * (0.8 + 0.3 * (depth + 1) / 2)
        ctx.wnIcon("music.note", cx + 70 * cos(angle), cy + 18 * depth, size, p.c.accent.wnFade(strength * (depth > 0 ? 1 : 0.4)))
    }

    /// Search with no connection: the field, the notice, and the songs saved on the phone.
    static func offlineSearch(_ ctx: inout GraphicsContext, _ p: Ph, typed: String, caret: Bool, results: CGFloat) {
        let c = p.c
        ctx.fill(Path(CGRect(x: 0, y: 0, width: M.screenW, height: M.screenH)), with: .color(c.panel))
        ctx.wnPill(c.raised, 8, 16, 134, 22)
        ctx.wnIcon("chevron.left", 18, 27, 8, c.ink)
        if typed.isEmpty {
            ctx.wnText(demoText("Search songs on this phone…"), 27, 23.5, 6.5, c.inkSoft, maxWidth: 108)
        } else {
            ctx.wnText(typed, 27, 22.5, 7.5, c.ink, bold: true)
        }
        if caret {
            let width = typed.isEmpty ? 0 : ctx.wnTextWidth(typed, 7.5, bold: true)
            ctx.fill(Path(CGRect(x: 27.5 + width, y: 22, width: 1.4, height: 10)), with: .color(c.accent))
        }
        ctx.wnIcon("icloud.slash", 15, 52, 9, c.inkSoft)
        ctx.wnText(demoText("No connection. Showing songs that play offline: downloaded, cached and on this device."),
                 25, 45, 5.8, c.inkSoft, maxWidth: 118, lines: 3)
        for (i, song) in WhatsNewDemos.offlineResults.enumerated() {
            let shown = demoEaseOut(demoSeg(results, CGFloat(i) * 0.25, 0.5 + CGFloat(i) * 0.25))
            guard shown > 0 else { continue }
            let y = 76 + CGFloat(i) * 26 + (1 - shown) * 6
            ctx.wnCover(c, i, 10, y, 18, radius: 3, alpha: shown)
            ctx.wnSongLines(c, song, 33, y + 1, titleSize: 7.5, maxWidth: 90, alpha: shown)
            ctx.wnIcon("arrow.down.circle.fill", 136, y + 9, 9, c.accent.wnFade(shown))
        }
    }

    /// The Trending chart the shelf's arrow opens.
    static func trendingChart(_ ctx: inout GraphicsContext, _ p: Ph) {
        let c = p.c
        ctx.fill(Path(CGRect(x: 0, y: 0, width: M.screenW, height: M.screenH)), with: .color(c.panel))
        ctx.wnIcon("chevron.left", 14, 25, 9, c.ink)
        ctx.wnText(demoText("Trending"), 26, 20, 9, c.ink, bold: true)
        let banner = CGRect(x: 8, y: 38, width: 134, height: 58)
        ctx.fill(Path(roundedRect: banner, cornerRadius: 12),
                 with: .linearGradient(Gradient(colors: [c.accent, c.artEnd]),
                                       startPoint: CGPoint(x: banner.minX, y: banner.minY),
                                       endPoint: CGPoint(x: banner.maxX, y: banner.maxY)))
        ctx.wnIcon("chart.line.uptrend.xyaxis", 28, 67, 18, c.onAccent)
        ctx.wnText(demoText("Trending"), 44, 60, 11, c.onAccent, bold: true, maxWidth: 66)
        ctx.wnCircle(c.onAccent, 126, 67, 11)
        ctx.wnIcon("play.fill", 126, 67, 10, c.accent)
        for i in 0 ..< 6 {
            let y = 106 + CGFloat(i) * 26
            ctx.wnCentredText("\(i + 1)", 13, y + 9, 8, c.accent)
            ctx.wnCover(c, (i + 3) % 6, 22, y, 18, radius: 3)
            ctx.wnSongLines(c, demoSongs[(i + 3) % 6], 46, y + 1, titleSize: 7.5, maxWidth: 90)
        }
    }

    /// Song recognition: listening, then the song it found.
    static func listening(_ ctx: inout GraphicsContext, _ p: Ph, found: CGFloat) {
        let c = p.c, t = p.t
        let full = CGRect(x: 0, y: 0, width: M.screenW, height: M.screenH)
        ctx.fill(Path(full), with: .color(c.panel))
        let centre = CGPoint(x: 75, y: 128)
        ctx.fill(Path(full), with: .radialGradient(Gradient(colors: [c.accent.wnFade(0.28), .clear]),
                                                   center: centre, startRadius: 0, endRadius: 120))
        ctx.wnIcon("chevron.down", 14, 22, 9, c.ink)
        for k in 0 ..< 3 {
            let ring = (t * 3 + CGFloat(k) / 3).truncatingRemainder(dividingBy: 1)
            ctx.wnRing(c.accent.wnFade((1 - ring) * 0.45), centre.x, centre.y, 28 + ring * 44, width: 1.5)
        }
        ctx.wnCircle(c.accent, centre.x, centre.y, 26 + 1.5 * sin(t * 12 * .pi))
        ctx.wnIcon("waveform", 75, 128, 22, c.onAccent)
        for i in 0 ..< 11 {
            let phase: CGFloat = t * 2 * CGFloat.pi * 6 + CGFloat(i) * 0.7
            let h: CGFloat = 4 + 16 * abs(sin(phase))
            ctx.wnPill(c.accent.wnFade(0.8), 47.5 + CGFloat(i) * 5.2, 182 - h / 2, 2.6, h)
        }
        ctx.wnCentredText(demoText("Listening…"), 75, 204, 7, c.inkSoft, bold: false)
        if found > 0 {
            let y = 232 + (1 - found) * 70
            ctx.fill(Path(roundedRect: CGRect(x: 10, y: y, width: 130, height: 64), cornerRadius: 12), with: .color(c.raised))
            ctx.wnCover(c, 2, 18, y + 10, 44, radius: 8)
            ctx.wnSongLines(c, demoSongs[2], 68, y + 14, titleSize: 8, maxWidth: 66)
            ctx.wnCircle(c.accent, 124, y + 46, 9)
            ctx.wnIcon("play.fill", 124, y + 46, 8, c.onAccent)
        }
    }

    /// One row of the queue.
    static func queueRow(_ ctx: inout GraphicsContext, _ p: Ph, _ song: Int, _ y: CGFloat, current: Bool,
                         alpha: CGFloat = 1, dx: CGFloat = 0) {
        let c = p.c
        guard alpha > 0 else { return }
        ctx.fill(Path(CGRect(x: 6 + dx, y: y - 2, width: 138, height: 22)), with: .color(c.raised.wnFade(alpha)))
        ctx.wnCover(c, song, 10 + dx, y, 18, radius: 3, alpha: alpha)
        ctx.wnSongLines(c, demoSongs[song], 33 + dx, y + 0.5, titleSize: 7.5, maxWidth: 88, alpha: alpha,
                      titleColor: current ? c.accent : c.ink)
        if current {
            ctx.wnPlayingBars(c, 126 + dx, y + 3, p.t, alpha: alpha)
        } else {
            ctx.wnPill(c.inkSoft.wnFade(0.5 * alpha), 128 + dx, y + 8, 10, 1.6)
        }
    }

    /// The account sheet: who is signed in, and the accounts kept on this phone.
    static func accountSheet(_ ctx: inout GraphicsContext, _ p: Ph, _ top: CGFloat, current: Int) {
        let c = p.c
        let names = WhatsNewDemos.accountNames, handles = WhatsNewDemos.accountHandles
        ctx.wnAvatar(String(names[current].prefix(1)), 75, top + 30, 16,
                   current == 0 ? c.accent : c.control, current == 0 ? c.onAccent : c.onControl)
        ctx.wnCentredText(names[current], 75, top + 55, 8.5, c.ink)
        ctx.wnCentredText(handles[current], 75, top + 66, 6.5, c.inkSoft, bold: false)
        ctx.wnText(demoText("Accounts"), 12, top + 78, 6, c.inkSoft, bold: true, maxWidth: 126)
        for who in 0 ..< 2 {
            let y = top + 98 + CGFloat(who) * 22
            ctx.wnAvatar(String(names[who].prefix(1)), 20, y, 7,
                       who == 0 ? c.accent : c.control, who == 0 ? c.onAccent : c.onControl)
            ctx.wnText(names[who], 32, y - 5, 7.5, c.ink, bold: true)
            if who == current { ctx.wnIcon("checkmark", 136, y, 8, c.accent) }
        }
    }
}

// MARK: Journeys

/// Each journey starts on Home and walks to the feature: the taps, the screens they open, and
/// the feature doing its thing. One clock runs 0 to 1 over the loop, and the last moments fade
/// back to Home so the loop starts where it ends.
enum PhoneJourneys {
    typealias S = PhoneScreens
    typealias M = PhoneMock

    static func journey(_ demo: WhatsNewDemo) -> PhoneJourney? {
        switch demo {
        case .spatialSound: PhoneJourney(loop: 8.0, stillAt: 0.60, draw: spatialSound)
        case .searchOffline: PhoneJourney(loop: 7.6, stillAt: 0.64, draw: offlineSearch)
        case .trending: PhoneJourney(loop: 7.6, stillAt: 0.62, draw: trending)
        case .keepsPlaying: PhoneJourney(loop: 8.4, stillAt: 0.76, draw: keepsPlaying)
        case .videoArt: PhoneJourney(loop: 7.6, stillAt: 0.66, draw: videoArt)
        case .accounts: PhoneJourney(loop: 7.2, stillAt: 0.55, draw: accounts)
        case .queueSwipe: PhoneJourney(loop: 8.0, stillAt: 0.60, draw: queueSwipe)
        case .recognition: PhoneJourney(loop: 7.6, stillAt: 0.45, draw: recognition)
        default: nil
        }
    }

    /// The last moments of every loop: Home fades back in over everything.
    static func backToHome(_ ctx: inout GraphicsContext, _ p: Ph) {
        ctx.wnFaded(demoSeg(p.t, 0.94, 1)) { layer in S.home(&layer, p) }
    }

    /// Home, then the player growing out of the mini player after the finger taps it.
    static func homeThenPlayer(_ ctx: inout GraphicsContext, _ p: Ph, open: CGFloat, video: CGFloat = 0) {
        S.home(&ctx, p)
        S.fromMiniPlayer(&ctx, open) { layer in S.player(&layer, p, video: video) }
    }

    /// 3D sound: player › menu › 8D, and the note circles the cover.
    static func spatialSound(_ ctx: inout GraphicsContext, _ p: Ph) {
        let t = p.t
        homeThenPlayer(&ctx, p, open: demoEase(demoSeg(t, 0.18, 0.30)))
        S.orbitAroundCover(&ctx, p, demoSeg(t, 0.70, 0.78) * (1 - demoSeg(t, 0.92, 0.96)))
        let menu = demoEaseOut(demoSeg(t, 0.42, 0.50)) * (1 - demoEase(demoSeg(t, 0.64, 0.72)))
        S.sheet(&ctx, p, menu, 128) { layer, top in S.playerMenu(&layer, p, top, chosen: t > 0.60 ? 2 : 0) }
        let toMini = demoEase(demoSeg(t, 0.06, 0.14))
        let toMore = demoEase(demoSeg(t, 0.32, 0.38))
        let toMode = demoEase(demoSeg(t, 0.52, 0.58))
        let tap: CGFloat = t < 0.30 ? demoSeg(t, 0.14, 0.18) : (t < 0.50 ? demoSeg(t, 0.38, 0.42) : demoSeg(t, 0.58, 0.62))
        S.tapAt(&ctx, p,
                demoMix(demoMix(demoMix(120, 60, toMini), M.playerMoreX, toMore), S.spatialModeX(2), toMode),
                demoMix(demoMix(demoMix(230, 272.4, toMini), M.playerActionsY, toMore), 192 + 87, toMode),
                visible: demoSeg(t, 0.04, 0.07) * (1 - demoSeg(t, 0.66, 0.70)), tap: tap)
        backToHome(&ctx, p)
    }

    /// Search with no connection: Home's search bar › type › the saved songs come up.
    static func offlineSearch(_ ctx: inout GraphicsContext, _ p: Ph) {
        let t = p.t
        let open = demoEase(demoSeg(t, 0.20, 0.30))
        var away = ctx
        away.translateBy(x: -open * 40, y: 0)
        S.home(&away, p)
        if open > 0 {
            var search = ctx
            search.translateBy(x: (1 - open) * M.screenW, y: 0)
            let typed = String("mira".prefix(Int(demoSeg(t, 0.34, 0.48) * 4)))
            let caret = t < 0.50 || Int(t * 7600 / 450) % 2 == 0
            S.offlineSearch(&search, p, typed: typed, caret: caret, results: demoSeg(t, 0.50, 0.68))
        }
        let k = demoEase(demoSeg(t, 0.06, 0.15))
        S.tapAt(&ctx, p, demoMix(110, 60, k), demoMix(230, 121, k),
                visible: demoSeg(t, 0.04, 0.07) * (1 - demoSeg(t, 0.24, 0.28)), tap: demoSeg(t, 0.16, 0.20))
        backToHome(&ctx, p)
    }

    /// Trending: scroll Home down to the shelf › its arrow › the country's chart.
    static func trending(_ ctx: inout GraphicsContext, _ p: Ph) {
        let t = p.t
        let scroll = demoEase(demoSeg(t, 0.10, 0.28)) * M.trendingScroll
        let open = demoEase(demoSeg(t, 0.44, 0.56))
        var away = ctx
        away.translateBy(x: -open * 40, y: 0)
        S.home(&away, p, scroll: scroll)
        if open > 0 {
            var chart = ctx
            chart.translateBy(x: (1 - open) * M.screenW, y: 0)
            S.trendingChart(&chart, p)
        }
        let drag = demoEase(demoSeg(t, 0.10, 0.28))
        let toArrow = demoEase(demoSeg(t, 0.32, 0.38))
        let holding: CGFloat = t >= 0.09 && t <= 0.29 ? 1 : 0
        S.tapAt(&ctx, p, demoMix(75, 140, toArrow),
                demoMix(demoMix(232, 232 - M.trendingScroll, drag), M.trendingArrowY - M.trendingScroll, toArrow),
                visible: demoSeg(t, 0.05, 0.08) * (1 - demoSeg(t, 0.48, 0.52)),
                tap: t < 0.30 ? 0.35 * holding : demoSeg(t, 0.40, 0.44))
        backToHome(&ctx, p)
    }

    /// Music keeps playing: player › queue › the album ends and similar songs carry on.
    static func keepsPlaying(_ ctx: inout GraphicsContext, _ p: Ph) {
        let t = p.t
        homeThenPlayer(&ctx, p, open: demoEase(demoSeg(t, 0.18, 0.30)))
        let queue = demoEaseOut(demoSeg(t, 0.42, 0.50))
        S.sheet(&ctx, p, queue, 170) { layer, top in
            layer.wnText(demoText("Queue"), 12, top + 12, 8.5, p.c.ink, bold: true)
            let carriedOn = t > 0.72
            S.queueRow(&layer, p, 0, top + 30, current: false, alpha: 0.6)
            S.queueRow(&layer, p, 1, top + 54, current: !carriedOn)
            let progress = carriedOn ? 1 : demoMix(0.6, 1, demoSeg(t, 0.50, 0.70))
            layer.wnPill(p.c.line, 33, top + 74, 104, 1.6)
            layer.wnPill(p.c.accent, 33, top + 74, 104 * progress, 1.6)
            layer.wnText(demoText("Similar songs"), 12, top + 82, 6.5, p.c.accent.wnFade(demoSeg(t, 0.60, 0.64)), bold: true)
            for i in 0 ..< 2 {
                let shown = demoEaseOut(demoSeg(t, 0.62 + CGFloat(i) * 0.05, 0.72 + CGFloat(i) * 0.05))
                S.queueRow(&layer, p, i == 0 ? 2 : 5, top + 98 + CGFloat(i) * 24 + (1 - shown) * 8,
                           current: i == 0 && carriedOn, alpha: shown)
            }
        }
        let toMini = demoEase(demoSeg(t, 0.06, 0.14))
        let toQueue = demoEase(demoSeg(t, 0.32, 0.38))
        S.tapAt(&ctx, p, demoMix(demoMix(120, 60, toMini), M.playerRowX[0], toQueue),
                demoMix(demoMix(230, 272.4, toMini), M.playerRowY, toQueue),
                visible: demoSeg(t, 0.04, 0.07) * (1 - demoSeg(t, 0.46, 0.50)),
                tap: t < 0.30 ? demoSeg(t, 0.14, 0.18) : demoSeg(t, 0.38, 0.42))
        backToHome(&ctx, p)
    }

    /// Video Art finds the real video: player › the song's own video fades in behind it.
    static func videoArt(_ ctx: inout GraphicsContext, _ p: Ph) {
        let t = p.t
        let video = demoEase(demoSeg(t, 0.40, 0.54))
        homeThenPlayer(&ctx, p, open: demoEase(demoSeg(t, 0.18, 0.30)), video: video)
        if video > 0, t < 0.94 {
            let label = demoText("Video Art")
            let width = ctx.wnTextWidth(label, 6.5, bold: true) + 14
            ctx.wnPill(p.c.accent.wnFade(video), 75 - width / 2, 36, width, 11)
            ctx.wnCentredText(label, 75, 41.5, 6, p.c.onAccent.wnFade(video))
        }
        let k = demoEase(demoSeg(t, 0.06, 0.14))
        S.tapAt(&ctx, p, demoMix(120, 60, k), demoMix(230, 272.4, k),
                visible: demoSeg(t, 0.04, 0.07) * (1 - demoSeg(t, 0.22, 0.26)), tap: demoSeg(t, 0.14, 0.18))
        backToHome(&ctx, p)
    }

    /// Accounts: the account button › the kept accounts › switch to the other one.
    static func accounts(_ ctx: inout GraphicsContext, _ p: Ph) {
        let t = p.t
        let current = t > 0.56 && t < 0.96 ? 1 : 0
        S.home(&ctx, p, account: t > 0.70 ? current : 0)
        let open = demoEaseOut(demoSeg(t, 0.22, 0.32)) * (1 - demoEase(demoSeg(t, 0.66, 0.74)))
        S.sheet(&ctx, p, open, 150) { layer, top in S.accountSheet(&layer, p, top, current: current) }
        let toButton = demoEase(demoSeg(t, 0.06, 0.14))
        let toMaya = demoEase(demoSeg(t, 0.40, 0.48))
        S.tapAt(&ctx, p, demoMix(demoMix(110, 14.4, toButton), 75, toMaya),
                demoMix(demoMix(230, 27.7, toButton), M.screenH - 150 + 120, toMaya),
                visible: demoSeg(t, 0.04, 0.07) * (1 - demoSeg(t, 0.60, 0.64)),
                tap: t < 0.40 ? demoSeg(t, 0.16, 0.20) : demoSeg(t, 0.50, 0.56))
        backToHome(&ctx, p)
    }

    /// The queue: player › queue › swipe a song right and it moves up to play next.
    static func queueSwipe(_ ctx: inout GraphicsContext, _ p: Ph) {
        let t = p.t
        homeThenPlayer(&ctx, p, open: demoEase(demoSeg(t, 0.18, 0.30)))
        let queue = demoEaseOut(demoSeg(t, 0.38, 0.46))
        let swipe = demoEase(demoSeg(t, 0.50, 0.62)) * (1 - demoEase(demoSeg(t, 0.66, 0.72)))
        let moved = demoEase(demoSeg(t, 0.72, 0.82))
        S.sheet(&ctx, p, queue, 170) { layer, top in
            layer.wnText(demoText("Queue"), 12, top + 12, 8.5, p.c.ink, bold: true)
            S.queueRow(&layer, p, 0, top + 30, current: true)
            S.queueRow(&layer, p, 3, top + demoMix(54, 78, moved), current: false)
            S.queueRow(&layer, p, 5, top + 102, current: false)
            let swipedY = top + demoMix(78, 54, moved)
            if swipe > 0.01 {
                layer.fill(Path(CGRect(x: 6, y: swipedY - 2, width: 138, height: 22)), with: .color(p.c.accent))
                layer.wnIcon("text.line.first.and.arrowtriangle.forward", 16, swipedY + 9, 9, p.c.onAccent)
                layer.wnText(demoText("Play next"), 25, swipedY + 5, 6.5, p.c.onAccent, bold: true, maxWidth: 70)
            }
            S.queueRow(&layer, p, 4, swipedY, current: false, dx: swipe * 80)
            if t > 0.72, t < 0.94 { layer.wnPill(p.c.accent, 6, swipedY + 2, 2, 14) }
        }
        let toMini = demoEase(demoSeg(t, 0.06, 0.14))
        let toQueue = demoEase(demoSeg(t, 0.30, 0.36))
        let toRow = demoEase(demoSeg(t, 0.44, 0.50))
        let rowY = M.screenH - 170 + 78 + 8
        let tap: CGFloat = t < 0.30 ? demoSeg(t, 0.14, 0.18) : (t < 0.44 ? demoSeg(t, 0.36, 0.40) : demoSeg(t, 0.50, 0.54) * 0.4)
        S.tapAt(&ctx, p, demoMix(demoMix(demoMix(120, 60, toMini), M.playerRowX[0], toQueue), 40, toRow) + swipe * 80,
                demoMix(demoMix(demoMix(230, 272.4, toMini), M.playerRowY, toQueue), rowY, toRow),
                visible: demoSeg(t, 0.04, 0.07) * (1 - demoSeg(t, 0.64, 0.68)), tap: tap)
        backToHome(&ctx, p)
    }

    /// Song recognition: the microphone in Home's search bar › listening › the song it found.
    static func recognition(_ ctx: inout GraphicsContext, _ p: Ph) {
        let t = p.t
        S.home(&ctx, p)
        ctx.wnFaded(demoSeg(t, 0.22, 0.30)) { layer in S.listening(&layer, p, found: demoEaseOut(demoSeg(t, 0.58, 0.70))) }
        let k = demoEase(demoSeg(t, 0.06, 0.14))
        S.tapAt(&ctx, p, demoMix(100, 132, k), demoMix(230, 121, k),
                visible: demoSeg(t, 0.04, 0.07) * (1 - demoSeg(t, 0.24, 0.28)), tap: demoSeg(t, 0.16, 0.20))
        backToHome(&ctx, p)
    }
}
