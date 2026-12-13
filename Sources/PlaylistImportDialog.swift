import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

extension ImportSource {
    /// The app's own colour, used only for the glow and the songs leaving its mark.
    var colour: Color { Color(hex: colourHex) }
}

/// The apps a playlist can come from, their real marks overlapping in a row, so it is plain
/// at a glance where playlists can be brought in from. Each mark gets a thin ring of `ring` so
/// the overlaps read as separate coins.
struct ImportLogoStack: View {
    let size: CGFloat
    let ring: Color
    var sources: [ImportSource] = ImportSource.allCases
    /// The app a pasted link belongs to: its mark lifts and grows while the others fade back.
    var highlight: ImportSource? = nil

    var body: some View {
        let step = size * 0.62
        ZStack(alignment: .leading) {
            ForEach(Array(sources.enumerated()), id: \.element) { index, source in
                let picked = highlight == source
                Image(bundleImage: source.logo)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(ring, lineWidth: size / 16))
                    .scaleEffect(picked ? 1.22 : 1)
                    .offset(x: step * CGFloat(index), y: picked ? -size * 0.18 : 0)
                    .opacity(highlight == nil || picked ? 1 : 0.35)
                    .zIndex(picked ? 1 : 0)
            }
        }
        .frame(width: size + step * CGFloat(max(sources.count - 1, 0)), height: size, alignment: .leading)
        .animation(.spring(response: 0.42, dampingFraction: 0.55), value: highlight)
    }
}

/// Paste a link from another music app, get the playlist here.
///
/// One field takes a link from any of the six apps: which app it is from is read off the link
/// itself, so nothing needs picking first, and its mark pops into the field. The work is a search per song, so it takes a while: songs travel from
/// the app's mark to Blazify's, and at the end it says plainly how many were found.
struct PlaylistImportDialog: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var player: Player
    /// Called once a playlist has been created, so the list behind the sheet
    /// shows it without waiting for a sign-in change.
    var onImported: () -> Void = {}
    @ObservedObject private var auth = Auth.shared

    @State private var link = ""
    @State private var running = false
    @State private var done = 0
    @State private var total = 0
    /// Songs that are done (found or not), in the order they finished, and the one most recently
    /// started: four searches run at once, so listing every spinner would push the finished
    /// songs, with their covers and ticks, out of sight before anyone saw them.
    @State private var finishedSongs: [SpotifyImport.Song] = []
    @State private var searching: SpotifyImport.Song?
    @State private var outcome: SpotifyImport.Outcome?
    @State private var failure: String?
    @State private var working: ImportSource?
    /// The card's contents at their own height, so the card is never taller than
    /// them but can shrink to the room above the keyboard and scroll instead.
    @State private var contentHeight: CGFloat = 0

    /// Held apart from the presentation so the scrim and the card can fade in
    /// after the cover itself is up: a cover slides in from the bottom, which is
    /// a sheet's entrance, not a dialog's.
    @State private var shown = false

    var body: some View {
        ZStack {
            // Tapping away closes it, unless the work is already under way: half of
            // it is network calls that cannot be taken back.
            Color.black.opacity(shown ? 0.45 : 0)
                .ignoresSafeArea()
                .onTapGesture { if !running { close() } }

            VStack(spacing: 12) {
                // Held to the room above the keyboard, the card scrolls rather than slide
                // up whole and leave the field half under it.
                ScrollView(showsIndicators: false) {
                    contents
                        .background(GeometryReader { geo in
                            Color.clear.preference(key: ImportContentHeight.self, value: geo.size.height)
                        })
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: contentHeight > 0 ? contentHeight : nil)
                .onPreferenceChange(ImportContentHeight.self) { contentHeight = $0 }

                buttons.padding(.top, 2)
            }
            .padding(24)
            .frame(maxWidth: 380)
            .background(palette.surfaceHigh)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
            .padding(.horizontal, 20)
            .scaleEffect(shown ? 1 : 0.92)
            .opacity(shown ? 1 : 0)
        }
        .presentationBackground(.clear)
        .onAppear {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { shown = true }
        }
    }

    private var contents: some View {
        VStack(spacing: 12) {
            if let from = working, running || outcome != nil {
                ImportFillingFlame(
                    source: from,
                    reading: running && total == 0,
                    finished: outcome != nil,
                    fraction: total > 0 ? Double(done) / Double(total) : 0)
            } else {
                ImportLogoStack(size: 40, ring: palette.surfaceHigh, highlight: ImportSource.of(link))
                    .padding(.top, 10)
            }

            Text("Import playlist")
                .font(.blaze(22, .bold))
                .foregroundStyle(palette.onSurface)
                .multilineTextAlignment(.center)

            if let result = outcome {
                finished(result)
            } else if running {
                progress
            } else {
                form
            }
        }
    }

    /// Fades out before it goes, so closing is as quiet as opening.
    private func close() {
        withAnimation(.easeOut(duration: 0.18)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { dismiss() }
    }

    // MARK: - The three states

    private var form: some View {
        // Which app the link is from is read off the link itself.
        let detected = ImportSource.of(link)
        let wrong = !link.trimmingCharacters(in: .whitespaces).isEmpty && detected == nil
        return VStack(spacing: 10) {
            if !auth.isLoggedIn {
                note("Sign in to import a playlist — it is kept on your account.")
            }
            note("Paste a playlist link from Spotify, Apple Music, YouTube Music, JioSaavn, Deezer or Gaana.")
            ImportLinkField(link: $link, detected: detected, failed: failure != nil,
                            enabled: auth.isLoggedIn, onImport: start)
                .padding(.top, 2)
            Group {
                if let failure {
                    Text(verbatim: failure)
                } else if wrong {
                    Text("This isn't a playlist or album link from one of these apps.")
                } else if let detected {
                    Text("Link from \(detected.label). Tap Import to bring it over.")
                } else {
                    Text("In the other app, open the playlist, tap Share, then Copy link. It has to be public.")
                }
            }
            .font(.blaze(12))
            .foregroundStyle(failure != nil || wrong ? Color.red : palette.onSurfaceVariant)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
        }
        .onChange(of: link) { failure = nil }
    }

    private var progress: some View {
        VStack(spacing: 10) {
            if !finishedSongs.isEmpty || searching != nil {
                ImportSongList(finished: finishedSongs, searching: searching,
                               source: working ?? .spotify, rows: 3)
            }
            Group {
                if total == 0 {
                    Text("Reading the playlist…")
                } else {
                    Text("\(done) of \(total) checked")
                }
            }
            .font(.blaze(12))
            .foregroundStyle(palette.onSurfaceVariant)
            .multilineTextAlignment(.center)
        }
    }

    private func finished(_ result: SpotifyImport.Outcome) -> some View {
        VStack(spacing: 10) {
            Text("Found \(result.matched) of \(result.total) songs.")
                .font(.blaze(14))
                .foregroundStyle(palette.onSurface)
            if !result.missing.isEmpty {
                note("Not found: \(result.missing.prefix(5).joined(separator: ", "))")
            }
            if result.mayHaveMore, let from = working {
                if from == .spotify {
                    note("Spotify only shares the first 100 songs of a playlist, so anything after that was not imported.")
                } else {
                    note("\(from.label) only shares the first \(result.total) songs of this list, so anything after that was not imported.")
                }
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if let result = outcome {
                if !result.songs.isEmpty {
                    textButton("Play", enabled: true) {
                        player.play(result.songs, startAt: 0)
                        close()
                    }
                }
                textButton("OK", enabled: true) { close() }
            } else {
                textButton("Cancel", enabled: !running) { close() }
            }
        }
    }

    /// The flat text buttons the Android dialogs use, in the corner of the card.
    private func textButton(_ title: LocalizedStringKey, enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.blaze(15, .semibold))
                .foregroundStyle(enabled ? palette.accent : palette.onSurfaceVariant.opacity(0.5))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.blaze(12))
            .foregroundStyle(palette.onSurfaceVariant)
            .multilineTextAlignment(.center)
    }

    private func start() {
        guard let from = ImportSource.of(link) else { return }
        let pasted = link
        working = from
        running = true
        failure = nil
        done = 0
        total = 0
        finishedSongs = []
        searching = nil
        // On the main actor throughout: the progress counters, the song list and the outcome
        // are view state, changed one update after another, and the searches are network calls
        // that suspend anyway.
        Task { @MainActor in
            do {
                let result = try await SpotifyImport.run(source: from, link: pasted) { progress in
                    done = progress.done
                    total = progress.total
                    if let song = progress.song {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            if song.state == .searching {
                                searching = song
                            } else {
                                finishedSongs.append(song)
                                if searching?.index == song.index { searching = nil }
                            }
                        }
                    }
                }
                outcome = result
                onImported()
            } catch {
                failure = error.localizedDescription
            }
            running = false
        }
    }
}

/// The link field and the Import button as one connected pair: each keeps a round outer end
/// and a nearly square inner edge, with a thin gap between them. Slim, so it reads as one line.
struct ImportLinkField: View {
    @Environment(\.palette) private var palette
    @Binding var link: String
    /// The app the link is from: its mark takes the link icon's place.
    let detected: ImportSource?
    let failed: Bool
    var enabled = true
    let onImport: () -> Void

    private let height: CGFloat = 44
    private let inner: CGFloat = 6

    var body: some View {
        let outer = height / 2
        let usable = detected != nil && enabled
        let wrong = failed || (!link.trimmingCharacters(in: .whitespaces).isEmpty && detected == nil)
        let fieldShape = UnevenRoundedRectangle(topLeadingRadius: outer, bottomLeadingRadius: outer,
                                                bottomTrailingRadius: inner, topTrailingRadius: inner,
                                                style: .continuous)
        let buttonShape = UnevenRoundedRectangle(topLeadingRadius: inner, bottomLeadingRadius: inner,
                                                 bottomTrailingRadius: outer, topTrailingRadius: outer,
                                                 style: .continuous)
        HStack(spacing: 3) {
            HStack(spacing: 8) {
                // The link icon turns into the app's own mark the moment its link is recognised.
                ZStack {
                    if let app = detected {
                        Image(bundleImage: app.logo)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 24, height: 24)
                            .clipShape(Circle())
                            .accessibilityLabel(Text(verbatim: app.label))
                            .transition(.scale(scale: 0.3).combined(with: .opacity))
                            .id(app)
                    } else {
                        Image(systemName: "link")
                            .font(.system(size: 14))
                            .foregroundStyle(palette.onSurfaceVariant)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .frame(width: 24, height: 24)
                .animation(.spring(response: 0.35, dampingFraction: 0.5), value: detected)
                TextField("Paste the link", text: $link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit { if usable { onImport() } }
                    .font(.blaze(14))
                    .foregroundStyle(palette.onSurface)
                    .tint(palette.accent)
                if link.isEmpty {
                    // The clipboard is read on the tap, never while drawing: a body that
                    // reads it puts the system's paste notice on screen at every refresh.
                    Button {
                        if let pasted = UIPasteboard.general.string {
                            link = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    } label: {
                        Text("Paste")
                            .font(.blaze(13, .semibold))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.onSurface.opacity(0.10), in: fieldShape)
            .overlay(fieldShape.stroke(Color.red.opacity(wrong ? 0.8 : 0), lineWidth: 1))

            Button(action: onImport) {
                Text("Import")
                    .font(.blaze(14, .semibold))
                    .foregroundStyle(usable ? palette.onAccent : palette.onSurfaceVariant.opacity(0.6))
                    .padding(.horizontal, 16)
                    .frame(maxHeight: .infinity)
                    .background(usable ? palette.accent : palette.onSurface.opacity(0.10), in: buttonShape)
            }
            .buttonStyle(.plain)
            .disabled(!usable)
        }
        .frame(height: height)
    }
}

/// Blazify's flame in a round window that fills with a moving amber wave as the songs come in.
///
/// The app the list comes from sits on the rim and drips notes into it. Where the wave covers
/// the flame the flame turns white, so it still reads when the window is full; at the end the
/// wave calms and a tick pops onto the edge.
private struct ImportFillingFlame: View {
    @Environment(\.palette) private var palette
    let source: ImportSource
    let reading: Bool
    let finished: Bool
    let fraction: Double

    private let circle: CGFloat = 104
    private let badge: CGFloat = 32

    var body: some View {
        let level: CGFloat = finished ? 1 : (reading ? 0.05 : 0.08 + 0.92 * CGFloat(fraction))
        // The wave's height as a share of the window's radius: it calms once all are in.
        let amplitude: CGFloat = 0.09 * (finished ? 0.35 : 1)
        let flame = circle * 0.715

        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let phase = CGFloat((time / 2.4).truncatingRemainder(dividingBy: 1)) * 2 * .pi
            let drip = (time / 1.4).truncatingRemainder(dividingBy: 1)

            ZStack {
                Circle().fill(palette.onSurface.opacity(0.06))
                ImportWave(level: level, amplitude: amplitude, phase: phase * 0.75 + 2)
                    .fill(LinearGradient(colors: [source.colour.opacity(0.55), source.colour.opacity(0.3)],
                                         startPoint: .top, endPoint: .bottom))
                ImportWave(level: level, amplitude: amplitude, phase: phase)
                    .fill(LinearGradient(colors: [Blaze.amber.opacity(0.92), Blaze.orange.opacity(0.95)],
                                         startPoint: .top, endPoint: .bottom))
                // The flame sits inside its own margin in the image, so it is drawn larger
                // than the window's half-width to fill it the way the logo does elsewhere.
                Image(bundleImage: "blaze_logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: flame, height: flame)
                Image(bundleImage: "blaze_logo_white")
                    .resizable()
                    .scaledToFit()
                    .frame(width: flame, height: flame)
                    .mask(ImportWave(level: level, amplitude: amplitude, phase: phase)
                        .frame(width: circle, height: circle))
            }
            .frame(width: circle, height: circle)
            .clipShape(Circle())
            .overlay(Circle().stroke(palette.onSurface.opacity(0.12), lineWidth: 1.5))
            .overlay(alignment: .topLeading) {
                if !finished { notes(drip: drip) }
            }
            .animation(.spring(response: 1.4, dampingFraction: 1), value: level)
            .animation(.easeInOut(duration: 0.6), value: amplitude)
        }
        .frame(width: circle, height: circle)
        // The app's mark on the rim, the notes leaving it.
        .overlay(alignment: .topLeading) {
            Image(bundleImage: source.logo)
                .resizable()
                .scaledToFill()
                .frame(width: badge, height: badge)
                .clipShape(Circle())
                .overlay(Circle().stroke(palette.surfaceHigh, lineWidth: 2))
                .offset(x: -badge * 0.3, y: -badge * 0.3)
        }
        // At the end a tick pops onto the edge.
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                Circle().fill(palette.surfaceHigh)
                Circle().fill(Blaze.amber).padding(2.5)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Color(hex: 0x2A1700))
            }
            .frame(width: 28, height: 28)
            .scaleEffect(finished ? 1 : 0.001)
            .animation(.spring(response: 0.45, dampingFraction: 0.5), value: finished)
        }
        .padding(.top, badge * 0.3)
        .padding(.leading, badge * 0.3)
    }

    /// Notes dripping from the app's mark on the rim into the window.
    private func notes(drip: Double) -> some View {
        Canvas { context, size in
            // The middle of the app's mark, which sits a little outside the window's corner.
            let from = CGPoint(x: badge * 0.2, y: badge * 0.2)
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            for index in 0..<3 {
                let u = (drip + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                // Quick to leave, slow to land.
                let eased = 1 - pow(1 - u, 3)
                let point = CGPoint(x: from.x + (centre.x - from.x) * eased * 0.75,
                                    y: from.y + (centre.y - from.y) * eased * 0.9)
                let fade = sin(Double.pi * u)
                let side = 15 * (0.7 + 0.3 * fade)
                // From the app's colour to Blazify's amber on the way in.
                for (colour, weight) in [(source.colour, 1 - u), (Blaze.amber, u)] {
                    var layer = context
                    layer.opacity = fade * weight
                    layer.draw(Text(Image(systemName: "music.note"))
                        .font(.system(size: side, weight: .bold))
                        .foregroundColor(colour), at: point)
                }
            }
        }
        .frame(width: circle, height: circle)
        .allowsHitTesting(false)
    }
}

/// The surface of the wave in the import window: flat at `level` (0 empty, 1 full), rippled by
/// `amplitude` (a share of the radius) and moved along by `phase`.
private struct ImportWave: Shape {
    var level: CGFloat
    var amplitude: CGFloat
    var phase: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(level, amplitude) }
        set {
            level = newValue.first
            amplitude = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let surface = c.y + r - level * 2 * r
        let amp = r * amplitude
        var path = Path()
        path.move(to: CGPoint(x: c.x - r, y: c.y + r))
        var x = -r
        while x <= r {
            path.addLine(to: CGPoint(x: c.x + x, y: surface + sin(x / r * 3 + phase) * amp))
            x += r / 24
        }
        path.addLine(to: CGPoint(x: c.x + r, y: c.y + r))
        path.closeSubpath()
        return path
    }
}

/// The songs as they are looked for: a spinner while each is searched, then its cover with an
/// amber tick when it is found here, or a grey cross when it is not. The newest stay in view
/// and the older ones slide up and fade out at the top.
private struct ImportSongList: View {
    let finished: [SpotifyImport.Song]
    let searching: SpotifyImport.Song?
    let source: ImportSource
    let rows: Int

    private let rowHeight: CGFloat = 52

    var body: some View {
        let shown: [SpotifyImport.Song] = finished + (searching.map { [$0] } ?? [])
        // Once the list runs past the window, the oldest fade out at the top.
        let stops: [Gradient.Stop] = shown.count > rows
            ? [Gradient.Stop(color: .clear, location: 0), Gradient.Stop(color: .black, location: 0.35)]
            : [Gradient.Stop(color: .black, location: 0), Gradient.Stop(color: .black, location: 1)]
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { song in
                        ImportSongRow(song: song, source: source, height: rowHeight)
                            .id(song.index)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .scrollDisabled(true)
            .frame(height: rowHeight * CGFloat(rows))
            .mask(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
            .onChange(of: shown.count) {
                guard let last = shown.last else { return }
                withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(last.index, anchor: .bottom) }
            }
        }
    }
}

private struct ImportSongRow: View {
    @Environment(\.palette) private var palette
    let song: SpotifyImport.Song
    let source: ImportSource
    let height: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(source.colour.opacity(0.16))
                Image(systemName: "music.note")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(song.state == .missing ? palette.onSurfaceVariant : source.colour)
                if let thumbnail = song.thumbnail {
                    RemoteImage(url: thumbnail, size: 40, logo: false) { Color.clear }
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: song.title)
                    .font(.blaze(14))
                    .foregroundStyle(palette.onSurface)
                Text(verbatim: song.artists)
                    .font(.blaze(12))
                    .foregroundStyle(palette.onSurfaceVariant)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            ZStack {
                switch song.state {
                case .searching:
                    ProgressView()
                        .controlSize(.small)
                        .tint(Blaze.amber)
                case .found:
                    ZStack {
                        Circle().fill(Blaze.amber)
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(Color(hex: 0x2A1700))
                    }
                    .frame(width: 22, height: 22)
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
                case .missing:
                    ZStack {
                        Circle().fill(palette.onSurface.opacity(0.12))
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    .frame(width: 22, height: 22)
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
            .frame(width: 24, height: 24)
        }
        .frame(height: height)
    }
}

/// The height of the import card's contents, read where they are drawn.
private struct ImportContentHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
