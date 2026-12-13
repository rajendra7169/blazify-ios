import AVFoundation
import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// "1:32"
func lyricClock(_ seconds: Double) -> String {
    let s = max(Int(seconds), 0)
    return String(format: "%d:%02d", s / 60, s % 60)
}

/// Choosing the part of the song: a bar over the whole song with a tick where each line starts.
/// Drag either end, or the middle to slide the whole part; tap to bring the nearer end there.
/// The ends stick to where lines begin when they come close, and ±1 s nudges them exactly.
struct LyricRangePanel: View {
    @Environment(\.palette) private var palette
    @ObservedObject var session: LyricVideoSession
    let data: LyricVideoData
    @StateObject private var listener = LyricListener()
    // The part being moved; it becomes the video's when the finger lifts.
    @State private var from: Double = 0
    @State private var to: Double = 0

    private var lines: [LyricLine] { session.request.lines }

    private var songLength: Double {
        let lastLine = lines.filter { LyricClip.usable($0) }.map(\.time).max() ?? 0
        return max(session.request.duration, lastLine + 5, ClipEdits.rangeMin)
    }

    private var ticks: [Double] {
        let song = songLength
        return lines.filter { LyricClip.usable($0) && $0.time < song }.map(\.time)
    }

    private var kept: (from: Double, to: Double) {
        session.edits.range ?? (data.songStart, data.songEnd)
    }

    var body: some View {
        let count = LyricClip.range(lines, from: from, to: to, duration: session.request.duration)?.lines.count ?? 0
        VStack(alignment: .leading, spacing: 8) {
            // First, where it can't be missed: plain lyrics only follow the song roughly.
            if session.request.estimated {
                Text("These lyrics have no timing, so the lines are spread over the song. Move the part until the words match the singing.")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.onSurface)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lyricClock(from) + " – " + lyricClock(to))
                        .font(.system(size: 20, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(palette.onSurface)
                    Text(count == 0
                         ? String(localized: "No words in this part. Move it over the lyrics.")
                         : String(format: String(localized: "%@ · %lld s"), linesText(count), Int((to - from).rounded())))
                        .font(.system(size: 13))
                        .foregroundStyle(count == 0 ? Color.red : palette.onSurfaceVariant)
                }
                Spacer(minLength: 0)
                Button {
                    if listener.playing { listener.stop() } else { listener.start(data, pause: session.request.pauseSong) }
                } label: {
                    HStack(spacing: 6) {
                        if listener.loading {
                            ProgressView().controlSize(.small).tint(palette.onSurface)
                        } else {
                            Image(systemName: listener.playing ? "stop.fill" : "play.fill")
                                .font(.system(size: 14))
                        }
                        Text(listener.playing ? String(localized: "Stop") : String(localized: "Listen"))
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(palette.onSurface)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(palette.surfaceHigh, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            LyricRangeBar(song: songLength, ticks: ticks, from: from, to: to, head: listener.head,
                          onStart: setStart, onEnd: setEnd, onSlide: slide, onJump: { s in slide(s - from) },
                          onDone: done)
            HStack(alignment: .top, spacing: 12) {
                nudge(String(localized: "Start")) { d in setStart(from + d); commit(from, to) }
                nudge(String(localized: "End")) { d in setEnd(to + d); commit(from, to) }
            }
            LyricHint(text: String(localized: "Drag an end to change it, or the middle to move it. Up to 60 s."))
        }
        .onAppear { from = kept.from; to = kept.to }
        .onChange(of: "\(kept.from)-\(kept.to)") { from = kept.from; to = kept.to }
        // A new part stops what is playing; Listen again plays the new one.
        .onChange(of: "\(data.songStart)-\(data.songEnd)") { listener.stop() }
        .onDisappear { listener.stop() }
    }

    private func linesText(_ n: Int) -> String {
        n == 1 ? String(localized: "1 line") : String(format: String(localized: "%lld lines"), n)
    }

    private func nudge(_ label: String, _ by: @escaping (Double) -> Void) -> some View {
        // The label on its own line above its two buttons: beside them it was squeezed until the
        // word broke on a phone with a larger text size.
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(palette.onSurfaceVariant)
                .lineLimit(1)
            HStack(spacing: 6) {
                LyricChoice(label: "−1 s", selected: false) { by(-1) }
                    .accessibilityLabel(Text(String(format: String(localized: "%@ 1 second earlier"), label)))
                LyricChoice(label: "+1 s", selected: false) { by(1) }
                    .accessibilityLabel(Text(String(format: String(localized: "%@ 1 second later"), label)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func commit(_ f: Double, _ t: Double) {
        from = f
        to = t
        guard LyricClip.range(lines, from: f, to: t, duration: session.request.duration) != nil else { return }
        var e = session.edits
        e.length = .custom
        e.from = f
        e.to = t
        session.change(edits: e)
    }

    // Keeps the part 5–60 s long and inside the song; moving one end past the limit pulls the other.
    private func setStart(_ v: Double) {
        let song = songLength
        let f = min(max(v, 0), song - ClipEdits.rangeMin)
        from = f
        to = min(max(to, f + ClipEdits.rangeMin), min(song, f + ClipEdits.rangeMax))
    }

    private func setEnd(_ v: Double) {
        let t = min(max(v, ClipEdits.rangeMin), songLength)
        to = t
        from = min(max(from, max(0, t - ClipEdits.rangeMax)), t - ClipEdits.rangeMin)
    }

    private func slide(_ by: Double) {
        let length = to - from
        // A kept part longer than the song as known here (its length unknown) must not push the
        // start below 0.
        let f = min(max(from + by, 0), max(songLength - length, 0))
        from = f
        to = f + length
    }

    // Line starts the ends stick to, when within 1.5 s: the start a moment before a line, the end
    // a moment after the next one begins.
    private func snapStart(_ v: Double) -> Double {
        let near = ticks.map { $0 - LyricClip.lead }.filter { $0 >= 0 }.min { abs($0 - v) < abs($1 - v) }
        if let near, abs(near - v) < 1.5 { return near }
        return v
    }

    private func snapEnd(_ v: Double) -> Double {
        let song = songLength
        let near = ticks.map { $0 + LyricClip.tail }.filter { $0 <= song }.min { abs($0 - v) < abs($1 - v) }
        if let near, abs(near - v) < 1.5 { return near }
        return v
    }

    private func done(_ grab: LyricRangeGrab) {
        switch grab {
        // Kept 5–60 s after sticking to a line.
        case .start: commit(min(max(snapStart(from), to - ClipEdits.rangeMax), to - ClipEdits.rangeMin), to)
        case .end:
            // Never a bound below the lowest, even for a start near the song's known end.
            let lo = from + ClipEdits.rangeMin
            commit(from, min(max(snapEnd(to), lo), max(lo, min(songLength, from + ClipEdits.rangeMax))))
        case .both: commit(from, to)
        }
    }
}

enum LyricRangeGrab { case start, end, both }

/// The bar: the whole song, the chosen part filled, line ticks above, a handle at each end.
struct LyricRangeBar: View {
    @Environment(\.palette) private var palette
    let song: Double
    let ticks: [Double]
    let from: Double
    let to: Double
    let head: Double
    let onStart: (Double) -> Void
    let onEnd: (Double) -> Void
    let onSlide: (Double) -> Void
    let onJump: (Double) -> Void
    let onDone: (LyricRangeGrab) -> Void

    @State private var grab: LyricRangeGrab?
    @State private var last: Double = 0

    private let inset: CGFloat = 16
    private let reach: CGFloat = 28

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            Canvas { ctx, size in
                let w = size.width - 2 * inset
                func x(_ s: Double) -> CGFloat { inset + w * CGFloat(s / song) }
                let trackY = size.height * 0.68
                let trackH: CGFloat = 8
                ctx.fill(Path(roundedRect: CGRect(x: inset, y: trackY - trackH / 2, width: w, height: trackH),
                              cornerRadius: trackH / 2), with: .color(palette.surfaceHigh))
                ctx.fill(Path(roundedRect: CGRect(x: x(from), y: trackY - trackH / 2, width: max(x(to) - x(from), 0),
                                                  height: trackH), cornerRadius: trackH / 2),
                         with: .color(palette.accent))
                // A tick where each line starts: the lines in the part stand out.
                let tickBottom = trackY - 18
                for t in ticks {
                    let on = t >= from && t < to
                    var p = Path()
                    p.move(to: CGPoint(x: x(t), y: on ? 6 : 12))
                    p.addLine(to: CGPoint(x: x(t), y: tickBottom))
                    ctx.stroke(p, with: .color(on ? palette.accent : palette.onSurfaceVariant.opacity(0.35)), lineWidth: 2)
                }
                if head >= from, head <= to {
                    var p = Path()
                    p.move(to: CGPoint(x: x(head), y: trackY - 12))
                    p.addLine(to: CGPoint(x: x(head), y: trackY + 12))
                    ctx.stroke(p, with: .color(palette.onSurface), lineWidth: 3)
                }
                // Slim upright handles, so the two ends of a short part never cover each other.
                let hw: CGFloat = 6, hh: CGFloat = 28
                for s in [from, to] {
                    ctx.fill(Path(roundedRect: CGRect(x: x(s) - hw / 2 - 2, y: trackY - hh / 2 - 2, width: hw + 4, height: hh + 4),
                                  cornerRadius: hw), with: .color(palette.onAccent))
                    ctx.fill(Path(roundedRect: CGRect(x: x(s) - hw / 2, y: trackY - hh / 2, width: hw, height: hh),
                                  cornerRadius: hw / 2), with: .color(palette.accent))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in changed(g, width: width) }
                .onEnded { g in ended(g, width: width) })
        }
        .frame(height: 56)
        .accessibilityElement()
        .accessibilityLabel(Text(String(localized: "Start") + " " + lyricClock(from) + ", "
                                 + String(localized: "End") + " " + lyricClock(to)))
    }

    private func at(_ x: CGFloat, _ width: CGFloat) -> Double {
        let s = Double((x - inset) / max(width - 2 * inset, 1)) * song
        return min(max(s, 0), song)
    }

    private func xAt(_ s: Double, _ width: CGFloat) -> CGFloat {
        inset + (width - 2 * inset) * CGFloat(s / song)
    }

    /// The nearer end when the finger lands on one; otherwise the whole part.
    private func grabAt(_ p: CGFloat, _ width: CGFloat) -> LyricRangeGrab {
        let df = abs(p - xAt(from, width))
        let dt = abs(p - xAt(to, width))
        if df <= reach, df < dt { return .start }
        if dt <= reach { return .end }
        if df <= reach { return .start }
        return .both
    }

    private func changed(_ g: DragGesture.Value, width: CGFloat) {
        // A tap waits for the finger to lift; only a real drag moves the part as it goes.
        guard abs(g.translation.width) > 4 || grab != nil else { return }
        if grab == nil {
            grab = grabAt(g.startLocation.x, width)
            last = at(g.startLocation.x, width)
        }
        let s = at(g.location.x, width)
        switch grab {
        case .start: onStart(s)
        case .end: onEnd(s)
        case .both: onSlide(s - last)
        case nil: break
        }
        last = s
    }

    private func ended(_ g: DragGesture.Value, width: CGFloat) {
        if let g0 = grab {
            grab = nil
            onDone(g0)
            return
        }
        // No drag: a tap moves the part to start there (an end tapped stays put).
        guard grabAt(g.startLocation.x, width) == .both else { return }
        onJump(at(g.startLocation.x, width))
        onDone(.both)
    }
}

/// Listen: the chosen part on its own, from the sound the video will use.
@MainActor
final class LyricListener: ObservableObject {
    @Published var playing = false
    /// While the sound is being fetched.
    @Published var loading = false
    @Published var head: Double = -1
    private var player: AVPlayer?
    private var task: Task<Void, Never>?

    func start(_ data: LyricVideoData, pause: (() -> Void)?) {
        stop()
        playing = true
        loading = true
        task = Task { [weak self] in
            let url = try? await LyricVideoMaker.listenFile(data)
            self?.loading = false
            guard let url, !Task.isCancelled, let self else {
                if !Task.isCancelled { self?.finish() }
                return
            }
            pause?()
            let p = AVPlayer(url: url)
            self.player = p
            _ = await p.seek(to: CMTime(seconds: data.songStart, preferredTimescale: 600),
                             toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled else { return }
            p.play()
            while !Task.isCancelled {
                let now = p.currentTime().seconds
                if now >= data.songEnd { break }
                self.head = now
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            if !Task.isCancelled { self.finish() }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        finish()
    }

    private func finish() {
        player?.pause()
        player = nil
        head = -1
        loading = false
        playing = false
    }
}

extension LyricVideoRequest {
    /// Make video on the lyrics screen: from the line being sung (or the first one) on, about
    /// 15 s of the song, opened straight on choosing the part.
    static func direct(track: Track, lines: [LyricLine], duration: Double, at position: Double,
                       estimated: Bool = false, pause: @escaping () -> Void) -> LyricVideoRequest? {
        let usable = lines.indices.filter { LyricClip.usable(lines[$0]) }
        let sung = usable.last { lines[$0].time <= position }
        guard let first = sung ?? usable.first else { return nil }
        let until = lines[first].time + 15
        let last = usable.last { $0 >= first && lines[$0].time < until } ?? first
        var request = LyricVideoRequest(videoId: track.videoId, title: track.title, artist: track.artist,
                                        artURL: track.artURL(size: 800), duration: duration,
                                        lines: lines, selected: first == last ? [first] : [first, last])
        request.direct = true
        request.estimated = estimated
        request.pauseSong = pause
        return request
    }
}

/// The lines a lyric video can use: synced ones as they are, plain ones spread over the song.
struct LyricVideoSource {
    let lines: [LyricLine]
    let estimated: Bool

    /// Whether the lines carry times a video can follow.
    var canVideo: Bool { LyricClip.synced(lines) }

    static func of(_ r: LyricsResult?, duration: Double) -> LyricVideoSource? {
        guard let r else { return nil }
        if r.synced, !r.lines.isEmpty { return LyricVideoSource(lines: r.lines, estimated: false) }
        var plain = r.lines
        if plain.isEmpty, let text = r.plain {
            plain = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .map { LyricLine(time: 0, text: $0) }
        }
        guard !plain.isEmpty else { return nil }
        if let spread = LyricClip.estimated(plain, duration: duration) {
            return LyricVideoSource(lines: spread, estimated: true)
        }
        return LyricVideoSource(lines: plain.map { LyricLine(time: 0, text: $0.text) }, estimated: false)
    }
}
