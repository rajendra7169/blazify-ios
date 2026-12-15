import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The colours of the song that is playing, as the Wrapped card's Open button wears them, like the
/// song recognition button: `start` is the artwork's colour, `end` the same a little darker, `ink`
/// the text colour that reads on both. With nothing playing it is the accent.
struct WrappedSongColors: Equatable {
    let start: Color
    let end: Color
    let ink: Color

    static func of(_ color: Color, dark: Bool) -> WrappedSongColors {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        let k: CGFloat = dark ? 0.30 : 0.20
        let end = Color(red: Double(r * (1 - k)), green: Double(g * (1 - k)), blue: Double(b * (1 - k)))
        func linear(_ c: CGFloat) -> CGFloat { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        return WrappedSongColors(start: color, end: end, ink: luminance > 0.6 ? .black : .white)
    }
}

/// The wall's tile size, gap, column stagger and tilt, in points and degrees, and where the words
/// end and the wall begins to show.
private enum WrappedWall {
    static let tile: CGFloat = 92
    static let gap: CGFloat = 8
    static let stagger: CGFloat = 34
    static let tilt: CGFloat = -9
    static let textZone: CGFloat = 220
    /// How far the wall drifts each way along its columns, and how long one way takes.
    static let drift: CGFloat = 18
    static let driftPeriod: Double = 14
    /// Extra wall drawn past every edge of the card, so the drift never reaches a bare edge.
    static let margin: CGFloat = 24
    /// The drift runs along the tilted columns.
    static let driftX: CGFloat = sin(-tilt * .pi / 180)
    static let driftY: CGFloat = cos(-tilt * .pi / 180)

    /// The last wall drawn, so the card coming back into view shows it at once.
    @MainActor static var last: (key: String, image: UIImage)?

    /// Tiles in staggered columns, tilted, starting a little left of where the words end so the
    /// fade runs over them, and reaching past every edge so no corner of the card shows through.
    static func draw(_ images: [UIImage], size: CGSize, scale: CGFloat, placeholder: UIColor,
                     margin: CGFloat = 0) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let step = tile + gap
            let left = textZone - 110 + margin
            // The tilt turns the grid about the card's centre; this much extra on each side keeps it covering.
            let spread = size.height * 0.6 + step
            let cols = Int(((size.width - left + spread) / step).rounded(.up)) + 1
            let rows = Int(((size.height + 2 * spread) / step).rounded(.up)) + 1
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            cg.rotate(by: tilt * .pi / 180)
            cg.translateBy(x: -size.width / 2, y: -size.height / 2)
            for col in 0..<max(cols, 0) {
                let x = left + CGFloat(col) * step
                let shift = col % 2 == 1 ? -stagger : 0
                for row in 0..<max(rows, 0) {
                    let y = -spread + CGFloat(row) * step + shift
                    let rect = CGRect(x: x, y: y, width: tile, height: tile)
                    let rounded = UIBezierPath(roundedRect: rect, cornerRadius: 10)
                    if images.isEmpty {
                        placeholder.setFill()
                        rounded.fill()
                        continue
                    }
                    // Side by side and one above the other, two tiles never show the same cover
                    // (unless there is only one): down a column covers go one by one, across a row
                    // they skip by a step that never comes back round to the same one.
                    let k = images.count <= 2 ? 1 : images.count / 2 + 1
                    let image = images[(row + col * k) % images.count]
                    let scale = max(tile / max(image.size.width, 1), tile / max(image.size.height, 1))
                    let w = image.size.width * scale
                    let h = image.size.height * scale
                    cg.saveGState()
                    rounded.addClip()
                    image.draw(in: CGRect(x: x + (tile - w) / 2, y: y + (tile - h) / 2, width: w, height: h))
                    cg.restoreGState()
                }
            }
        }
    }
}

/// The Home card that offers Wrapped: a tilted wall of the person's own most-played covers fading
/// into the card, the year big in the scoreboard face the Wrapped pages use, their minutes and top
/// artist, and Open in the colours of the song that's playing, like the song recognition button.
///
/// The wall is drawn once, off the main thread, into one picture with its corners already rounded,
/// and kept for the next time the card scrolls into view: a tilted, clipped cover per tile drawn
/// live on every frame is what made Search stutter on slower phones. The card grows with the text
/// size and the wall fills whatever width it is given, phone or tablet, upright or on its side.
struct WrappedHomeCard: View {
    let ready: Bool
    let covers: [URL]
    let minutes: Int
    let topArtist: String?
    let song: WrappedSongColors
    let onOpen: () -> Void
    /// Opens Wrapped on its last page with the year video maker up.
    let onVideo: () -> Void
    let onHide: () -> Void

    @Environment(\.palette) private var appPalette
    @State private var size: CGSize = .zero
    @State private var wall: UIImage?
    /// Where the wall is in its drift, −1…1; it rests at 0.
    @State private var drift: CGFloat = 0

    var body: some View {
        let palette = WrappedPalette.of(dark: appPalette.dark)
        let year = WrappedYear.year()
        let container = appPalette.surface
        let onContainer = appPalette.onSurface
        ZStack(alignment: .bottomLeading) {
            container
            if let wall {
                // The wall drifts slowly along its columns, once each time the card comes
                // into view, and then rests. Only the finished picture moves: nothing is
                // drawn again and the card's body is not run per frame. It used to swing
                // for ever, which kept Home drawing every frame for as long as it was open.
                let shift: CGFloat = drift * WrappedWall.drift
                Color.clear
                    .overlay(alignment: .topLeading) {
                        Image(uiImage: wall)
                            .offset(x: -WrappedWall.margin + shift * WrappedWall.driftX,
                                    y: -WrappedWall.margin + shift * WrappedWall.driftY)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity.animation(.easeInOut(duration: 0.4)))
            }
            // The wall fades out where the words are: solid behind them, gone at the right.
            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let zone = WrappedWall.textZone
                let stop: (CGFloat) -> CGFloat = { x in min(max(x / w, 0), 1) }
                ZStack {
                    LinearGradient(stops: [
                        .init(color: container, location: 0),
                        .init(color: container, location: stop(zone * 0.75)),
                        .init(color: container.opacity(0.8), location: stop(zone * 1.05)),
                        .init(color: container.opacity(0.1), location: stop(zone * 1.05 + 200)),
                        .init(color: container.opacity(0.1), location: 1),
                    ], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0.6),
                        .init(color: container.opacity(0.7), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    Image(bundleImage: "blaze_logo_white")
                        .renderingMode(.template)
                        .resizable().scaledToFit()
                        .foregroundStyle(palette.accent)
                        .frame(width: 16, height: 16)
                    Text(verbatim: "BLAZIFY · " + String(localized: "Wrapped").uppercased() + " \(year)")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.8)
                        .foregroundStyle(onContainer.opacity(0.7))
                        .lineLimit(1)
                }
                Text(verbatim: String(year))
                    .font(WrappedSport.font(64))
                    .foregroundStyle(palette.accent)
                    .lineLimit(1)
                    .padding(.top, 4)
                Text(statLine)
                    .font(.system(size: 12.5))
                    .foregroundStyle(onContainer.opacity(0.72))
                    .lineLimit(1)
                Spacer().frame(height: 11)
                HStack(spacing: 14) {
                    Button(action: onOpen) {
                        Group {
                            if ready {
                                Text("Open").font(.system(size: 15, weight: .bold)).foregroundStyle(song.ink).lineLimit(1)
                            } else {
                                BlazeLoader(size: 18, tint: song.ink)
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 9)
                        .frame(minHeight: 40)
                        .background(LinearGradient(colors: [song.start, song.end], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .clipShape(Capsule())
                        .shadow(color: song.start.opacity(0.6), radius: 6, y: 2)
                        .opacity(ready ? 1 : 0.6)
                    }
                    .buttonStyle(.plain)
                    .disabled(!ready)
                    .animation(.easeInOut(duration: 0.5), value: song)
                    if ready {
                        Button(action: onVideo) {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill").font(.system(size: 14))
                                Text("Video").font(.system(size: 14, weight: .bold)).lineLimit(1)
                            }
                            .foregroundStyle(onContainer.opacity(0.85))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 8)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Your year as a video"))
                    }
                }
            }
            .frame(maxWidth: 300, alignment: .leading)
            .padding(.leading, 18)
            .padding(.trailing, 18)
            .padding(.top, 18)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, minHeight: 186)
        .overlay(alignment: .topTrailing) {
            // Hides the card for this year; Settings › Content brings it back.
            Button(action: onHide) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(onContainer.opacity(0.8))
                    .frame(width: 32, height: 32)
                    .background(container.opacity(0.75))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Hide Wrapped for this year"))
            .padding(10)
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { size = geo.size }
                    .onChange(of: geo.size) { _, new in size = new }
            }
        }
        // Only a little rounded, like the song and playlist covers around it on Home.
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        // The whole card opens Wrapped; the ✕, Open and Video keep their own taps.
        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onTapGesture(perform: onOpen)
        .padding(16)
        .task(id: wallKey) { await drawWall() }
        .task(id: wall != nil) {
            // Still on low-end phones, in Low Power Mode and with Reduce Motion on;
            // and only once there is a wall to move.
            guard wall != nil, !WrappedMotion.calm() else { return }
            // −1 to 1, then back to the middle where it rests. Leaving the screen
            // cancels this, and the wall is put back to rest at once.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { drift = -1 }
            withAnimation(.easeInOut(duration: WrappedWall.driftPeriod)) { drift = 1 }
            try? await Task.sleep(nanoseconds: UInt64(WrappedWall.driftPeriod * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: WrappedWall.driftPeriod / 2)) { drift = 0 }
        }
        .onDisappear {
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { drift = 0 }
        }
    }

    private var statLine: String {
        guard ready, minutes > 0 else { return String(localized: "Time to see what you loved all this year…") }
        let m = String(localized: "\(minutes.formatted()) minutes")
        guard let topArtist, !topArtist.isEmpty else { return m }
        return m + " · " + String(localized: "\(topArtist) on top")
    }

    private var wallKey: String {
        covers.map(\.absoluteString).joined(separator: ",") + "|\(Int(size.width))x\(Int(size.height))|\(appPalette.dark)"
    }

    /// The wall as one picture the size of the card. Before the covers are known (or while they
    /// load) it is the same wall of plain tiles, so the card never jumps from empty to full.
    @MainActor private func drawWall() async {
        guard size.width > 0, size.height > 0 else { return }
        let key = wallKey
        if let last = WrappedWall.last, last.key == key {
            wall = last.image
            return
        }
        var images: [UIImage] = []
        for url in covers {
            let data: Data?
            if url.isFileURL {
                data = try? Data(contentsOf: url)
            } else {
                data = await ArtFetch.data(from: url)
            }
            if let data, let image = UIImage(data: data) { images.append(image) }
            if Task.isCancelled { return }
        }
        let placeholder = UIColor(appPalette.onSurface.opacity(appPalette.dark ? 0.07 : 0.06))
        // Drawn bigger than the card by a margin on every side, so the drift never shows an edge.
        let margin = WrappedWall.margin
        let drawSize = CGSize(width: size.width + 2 * margin, height: size.height + 2 * margin)
        let scale = UIScreen.main.scale
        let drawn = await Task.detached(priority: .utility) {
            WrappedWall.draw(images, size: drawSize, scale: scale, placeholder: placeholder, margin: margin)
        }.value
        if Task.isCancelled { return }
        if !images.isEmpty { WrappedWall.last = (key, drawn) }
        withAnimation(.easeInOut(duration: 0.4)) { wall = drawn }
    }
}
