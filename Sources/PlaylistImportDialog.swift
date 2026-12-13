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
                ImportTravellingSongs(
                    source: from,
                    running: running,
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
        VStack(spacing: 12) {
            Text(total == 0 ? "Reading the playlist…" : "Looking for song \(done) of \(total)…")
                .font(.blaze(14))
                .foregroundStyle(palette.onSurface)
            if total == 0 {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(palette.accent)
            } else {
                ProgressView(value: Double(done), total: Double(total))
                    .tint(palette.accent)
            }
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
        // On the main actor throughout: the progress counters and the outcome are
        // view state, and the searches are network calls that suspend anyway.
        Task { @MainActor in
            do {
                let result = try await SpotifyImport.run(source: from, link: pasted) { soFar, all in
                    done = soFar
                    total = all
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

/// The app's mark on one side, Blazify's on the other, and the songs crossing between them.
///
/// They start level. As songs arrive the weight shifts: Blazify grows, the app settles back,
/// and both glow while the work is going on. When it finishes the glow stops, which is how
/// the picture says "done" without a word.
private struct ImportTravellingSongs: View {
    @Environment(\.palette) private var palette
    let source: ImportSource
    let running: Bool
    let finished: Bool
    let fraction: Double

    private let base: CGFloat = 56

    var body: some View {
        let shift: Double = finished ? 1 : fraction
        let appSize = base * CGFloat(1 - 0.18 * shift)
        let blazifySize = base * CGFloat(1 + 0.20 * shift)

        TimelineView(.animation(minimumInterval: 1 / 30, paused: !running)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            // One slow breath for the glow, one lap of the gap for the notes.
            let pulse = 0.5 + 0.5 * sin(time * 2 * .pi / 1.4)
            let lap = (time / 2.2).truncatingRemainder(dividingBy: 1)

            HStack(spacing: 0) {
                badge(size: appSize, glow: running ? 0.45 + 0.55 * pulse : 0, colour: source.colour) {
                    Image(bundleImage: source.logo)
                        .resizable()
                        .scaledToFill()
                        .frame(width: appSize, height: appSize)
                        .clipShape(Circle())
                }

                notes(lap: lap)
                    .frame(height: base)
                    .padding(.horizontal, 6)

                badge(size: blazifySize, glow: running ? 0.45 + 0.55 * (1 - pulse) : 0,
                      colour: palette.accent) {
                    // The flame sits inside its own margin, so it is drawn a little larger
                    // to stand level with the other mark.
                    Image(bundleImage: "blaze_logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: blazifySize * 1.22, height: blazifySize * 1.22)
                }
            }
        }
        .frame(height: base * 1.6)
        .animation(.easeInOut(duration: 0.6), value: shift)
    }

    /// Nothing is drawn between the two marks but the songs on their way across.
    private func notes(lap: Double) -> some View {
        Canvas { context, canvas in
            guard running else { return }
            let count = 5
            for index in 0..<count {
                // Each note starts a fifth of a lap after the one before it, so they
                // arrive one at a time rather than in a clump.
                let position = CGFloat((lap + Double(index) / Double(count))
                    .truncatingRemainder(dividingBy: 1))
                let lift = sin(position * .pi)
                let radius = 2.5 + 2 * lift
                let fade = max(0, min(1, 1 - abs(position - 0.5) * 1.6))
                // A fixed wobble per note, so they do not all fly the same arc.
                let wobble = 0.6 + 0.4 * CGFloat(index * 7 % 5) / 4
                let centre = CGPoint(
                    x: position * canvas.width,
                    y: canvas.height / 2 - lift * canvas.height * 0.22 * wobble)
                let dot = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius,
                                                 width: radius * 2, height: radius * 2))
                context.fill(dot, with: .color((index % 2 == 0 ? palette.accent : source.colour)
                    .opacity(Double(fade))))
            }
        }
    }

    private func badge<Content: View>(size: CGFloat, glow: Double, colour: Color,
                                      @ViewBuilder content: () -> Content) -> some View {
        ZStack {
            if glow > 0.01 {
                Circle()
                    .fill(RadialGradient(colors: [colour.opacity(0.38 * glow), .clear],
                                         center: .center, startRadius: 0, endRadius: size * 0.78))
                    .frame(width: size * 1.55, height: size * 1.55)
            }
            content()
        }
        .frame(width: size, height: size)
    }
}

/// The height of the import card's contents, read where they are drawn.
private struct ImportContentHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
