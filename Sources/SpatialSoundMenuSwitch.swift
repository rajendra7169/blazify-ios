import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// 3D sound in the player's menu: its three modes side by side, each with its own picture —
/// a speaker either side of the head (off), speakers all round it (Surround), the song
/// travelling round it (8D) — switched with one tap, no list to open. The line below says
/// what the chosen one does. The same switch as the Android player menu.
struct SpatialSoundMenuSwitch: View {
    @ObservedObject private var prefs = PlaybackPrefs.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text("3D sound")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Image(systemName: "headphones")
                    .font(.system(size: 11))
                Text("Best with headphones")
                    .font(.system(size: 12))
                    .lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.6))
            .padding(.horizontal, 6)

            Spacer().frame(height: 12)

            // The highlight slides to the chosen mode, and that mode's picture moves once:
            // 8D turns a full circle round the head, the others give a small spring.
            HStack(spacing: gap) {
                ForEach(SpatialSound.allCases) { sound in
                    SpatialSoundChoice(sound: sound, selected: sound == prefs.spatialSound) {
                        prefs.spatialSound = sound
                    }
                }
            }
            .background(alignment: .leading) { highlight }
            .padding(5)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            Spacer().frame(height: 10)

            Text(hint(prefs.spatialSound))
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6)
        }
        .padding(14)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private let gap: CGFloat = 6

    private var chosenIndex: Int {
        SpatialSound.allCases.firstIndex(of: prefs.spatialSound) ?? 0
    }

    /// One amber block behind the three, sliding under whichever is chosen.
    private var highlight: some View {
        GeometryReader { g in
            let count = CGFloat(SpatialSound.allCases.count)
            let segment = (g.size.width - gap * (count - 1)) / count
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Blaze.amber)
                .frame(width: segment, height: g.size.height)
                .offset(x: (segment + gap) * CGFloat(chosenIndex))
                .animation(.spring(response: 0.31, dampingFraction: 0.78), value: chosenIndex)
        }
    }

    private func hint(_ sound: SpatialSound) -> String {
        switch sound {
        case .off: String(localized: "Normal stereo, as the song was made")
        case .surround: String(localized: "Speakers all round you, with the song's room behind you")
        case .orbit: String(localized: "The song slowly circles your head")
        }
    }
}

/// One mode in the 3D sound switch; its picture moves once when it becomes the chosen one.
/// Only a change moves it: opening the menu shows the chosen mode standing still.
private struct SpatialSoundChoice: View {
    let sound: SpatialSound
    let selected: Bool
    let onTap: () -> Void

    /// Counts the times this mode has been chosen; each one plays the picture's move.
    @State private var plays = 0

    private struct Motion {
        var turn: Double = 0
        var scale: Double = 1
    }

    var body: some View {
        let ink: Color = selected ? .black : .white.opacity(0.7)
        let turnTo: Double = sound == .orbit ? 360 : 0
        let springFrom: Double = sound == .off ? 0.85 : 0.7
        Button(action: onTap) {
            VStack(spacing: 4) {
                SpatialSoundIcon(sound: sound, tint: ink)
                    .frame(width: 26, height: 26)
                    .keyframeAnimator(initialValue: Motion(), trigger: plays) { icon, motion in
                        icon
                            .rotationEffect(.degrees(motion.turn))
                            .scaleEffect(CGFloat(motion.scale))
                    } keyframes: { _ in
                        KeyframeTrack(\.turn) {
                            MoveKeyframe(0)
                            CubicKeyframe(turnTo, duration: 0.9)
                        }
                        KeyframeTrack(\.scale) {
                            MoveKeyframe(springFrom)
                            SpringKeyframe(1, duration: 0.6, spring: Spring(response: 0.16, dampingRatio: 0.42))
                        }
                    }
                Text(sound.title)
                    .font(.system(size: 14, weight: selected ? .bold : .medium))
                    .foregroundStyle(ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .contentShape(Rectangle())
            .animation(.easeInOut(duration: 0.22), value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onChange(of: selected) { was, now in
            if now && !was { plays += 1 }
        }
    }
}

/// The picture for each 3D sound mode, drawn from the same 32-unit outlines as Android's.
struct SpatialSoundIcon: View {
    let sound: SpatialSound
    let tint: Color

    var body: some View {
        Canvas { ctx, size in
            let k = min(size.width, size.height) / 32
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: (x - r) * k, y: (y - r) * k, width: r * 2 * k, height: r * 2 * k))
            }
            let line = StrokeStyle(lineWidth: 2 * k, lineCap: .round, lineJoin: .round)
            let shade = GraphicsContext.Shading.color(tint)

            switch sound {
            case .off:
                // Plain stereo: a speaker either side of the head.
                ctx.stroke(dot(16, 15, 5.2), with: shade, style: line)
                var shoulders = Path()
                shoulders.move(to: p(10.5, 26))
                shoulders.addCurve(to: p(16, 21.6), control1: p(11.9, 23), control2: p(13.8, 21.6))
                shoulders.addCurve(to: p(21.5, 26), control1: p(18.2, 21.6), control2: p(20.1, 23))
                ctx.stroke(shoulders, with: shade, style: line)
                for x in [CGFloat(2), 26] {
                    ctx.fill(Path(roundedRect: CGRect(x: x * k, y: 12 * k, width: 4 * k, height: 6 * k),
                                  cornerRadius: 1.2 * k), with: shade)
                }
            case .surround:
                // The head with five speakers round it.
                ctx.stroke(dot(16, 16, 4.4), with: shade, style: line)
                for (x, y) in [(CGFloat(16), CGFloat(3.6)), (5, 9), (27, 9), (7, 25.5), (25, 25.5)] {
                    ctx.fill(dot(x, y, 2.1), with: shade)
                }
            case .orbit:
                // The head with the song travelling round it.
                ctx.stroke(dot(16, 16, 4.4), with: shade, style: line)
                var ring = Path()
                ring.addRelativeArc(center: p(16, 16), radius: 12 * k,
                                    startAngle: .degrees(-18.1), delta: .degrees(-341.9))
                ctx.stroke(ring, with: shade, style: line)
                var arrow = Path()
                arrow.move(to: p(24.6, 10.4))
                arrow.addLine(to: p(27.8, 12.3))
                arrow.addLine(to: p(29.1, 8.8))
                ctx.stroke(arrow, with: shade, style: line)
                ctx.fill(dot(28, 16, 2.3), with: shade)
            }
        }
        .accessibilityHidden(true)
    }
}
