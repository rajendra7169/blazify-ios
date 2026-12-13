import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The wait, kept lively and honest: the video's latest frame as it is drawn, a glyph that never
/// stops turning, a word that changes every moment, and underneath, what is really happening —
/// which song is being fetched, which part of the video is being drawn — with the time left.
struct YVMakingView: View {
    @ObservedObject var render: YVRender
    let data: YearVideoData?
    let still: UIImage?

    @State private var tick = 0
    /// When drawing started, and how far along it was then: the time left comes from the pace since.
    @State private var drawStart: Date?
    @State private var drawFrom: CGFloat = 0

    /// Turns like a spark: out, then back in.
    private static let glyphs = ["·", "✢", "✳", "✶", "✻", "✽", "✻", "✶", "✳", "✢"]

    private static var verbs: [String] {
        [String(localized: "Spinning"), String(localized: "Mixing"), String(localized: "Grooving"),
         String(localized: "Tuning"), String(localized: "Layering"), String(localized: "Beat-matching"),
         String(localized: "Polishing"), String(localized: "Remixing"), String(localized: "Humming along"),
         String(localized: "Pressing the record"), String(localized: "Turning it up"),
         String(localized: "Adding sparkle")]
    }

    var body: some View {
        let progress = render.progress
        let verbs = Self.verbs
        VStack(spacing: 0) {
            ZStack {
                Color.white.opacity(0.06)
                if let shown = render.frame ?? still {
                    Image(uiImage: shown).resizable().scaledToFill()
                }
            }
            .frame(width: 300 * 9 / 16, height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            HStack(spacing: 0) {
                Text(Self.glyphs[tick % Self.glyphs.count])
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(YearVideoView.amber)
                    .frame(width: 28)
                Text(verbs[(tick / 12) % verbs.count] + "…")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                Text(verbatim: "\(Int(progress * 100))%")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(YearVideoView.amber)
                    .padding(.leading, 10)
            }
            .padding(.top, 26)

            Text(step(progress))
                .font(.system(size: 14))
                .foregroundStyle(YearVideoView.soft)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 24)
                .padding(.top, 8)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule().fill(YearVideoView.amber).frame(width: geo.size.width * min(max(progress, 0), 1))
                }
            }
            .frame(width: 240, height: 6)
            .padding(.top, 14)

            Group {
                if let left = timeLeft(progress) {
                    Text("About \(left) s left")
                } else {
                    Text("Keep Blazify open until it's done.")
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(YearVideoView.soft)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 130_000_000)
                tick += 1
            }
        }
        .onAppear { noteDrawing(render.phase) }
        .onChange(of: render.phase) { _, phase in noteDrawing(phase) }
    }

    private func noteDrawing(_ phase: YearVideoMaker.Phase) {
        if phase == .drawing && render.progress < 0.999 {
            drawStart = Date()
            drawFrom = render.progress
        }
    }

    /// Seconds left, from how fast the drawing has gone so far; nil until that is known.
    private func timeLeft(_ progress: CGFloat) -> Int? {
        guard let drawStart else { return nil }
        let secs = CGFloat(Date().timeIntervalSince(drawStart))
        let rate = (progress - drawFrom) / max(secs, 0.001)
        if secs < 2 || rate <= 0 { return nil }
        return max(Int((1 - progress) / rate), 1)
    }

    private func step(_ progress: CGFloat) -> String {
        let drawn = min(max((progress - 0.35) / 0.65, 0), 1)
        if render.phase == .fetching && progress < 0.35 {
            let song = min(max(Int(progress / 0.35 * 5), 0), 4) + 1
            return String(localized: "Getting song \(song) of \(5)")
        }
        if drawn <= 0 { return String(localized: "Mixing the soundtrack") }
        if drawn >= 0.985 { return String(localized: "Finishing the video") }
        let t = drawn * YVTimeline.total
        let k = (0...4).reversed().first { t >= YVTimeline.moveStart($0) } ?? -1
        if t >= YVTimeline.end { return String(localized: "Signing off your year") }
        if t >= YVTimeline.collect { return String(localized: "Lining up your top five") }
        if k >= 0, let songs = data?.songs, k < songs.count {
            return String(localized: "Drawing #\(5 - k) · \(songs[k].title)")
        }
        return String(localized: "Counting your minutes")
    }
}
