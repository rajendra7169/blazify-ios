import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The popup Home shows once after an update: one card per change, swiped through, each with its
/// demo. Skip closes it; See more opens the full What's new page.
///
/// Behind the cards, soft colour fields drift and blend from one card's colours into the next as
/// the cards are swiped. With Reduce Motion on the popup holds still.
struct WhatsNewPopup: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let version: String
    let entries: [WhatsNewEntry]
    let onSkip: () -> Void
    let onSeeMore: () -> Void

    @State private var page: Int? = 0
    @State private var entered = false

    /// How long the background's colour fields take to drift once round, in seconds.
    private static let driftSeconds = 16.0

    /// One card's two colours, from the theme so album colours, light, dark and pure black all work.
    private var palettes: [(Color, Color)] {
        let a = palette.accent, b = palette.accent.demoHueShifted(40), c = palette.accent.demoHueShifted(-28)
        let pairs = [(a, b), (b, c), (c, a), (a, c), (b, a), (c, b)]
        return entries.indices.map { pairs[$0 % pairs.count] }
    }

    private var current: Int { min(max(page ?? 0, 0), max(entries.count - 1, 0)) }

    var body: some View {
        ZStack {
            Color.black.opacity(entered ? 0.45 : 0)
                .ignoresSafeArea()
                .onTapGesture(perform: onSkip)
            if !entries.isEmpty { card }
        }
        .onAppear {
            if reduceMotion { entered = true } else {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) { entered = true }
            }
        }
    }

    private var card: some View {
        let colours = palettes[current]
        return VStack(alignment: .leading, spacing: 0) {
            Text(String(format: NSLocalizedString("What's new in %@", comment: ""), version))
                .font(.blaze(22, .semibold))
                .foregroundStyle(palette.onSurface)
                .padding(.horizontal, 24)
                .accessibilityAddTraits(.isHeader)
            Spacer().frame(height: 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                        WhatsNewPopupCard(entry: entry, colours: palettes[index], playing: index == current)
                            .containerRelativeFrame(.horizontal)
                            .scrollTransition(axis: .horizontal) { content, phase in
                                // The cards beside the current one sit back a little and fade.
                                content
                                    .scaleEffect(phase.isIdentity ? 1 : 0.9)
                                    .opacity(phase.isIdentity ? 1 : 0.55)
                                    .offset(y: phase.isIdentity ? 0 : 10)
                            }
                            .accessibilityValue(Text(String(format: NSLocalizedString("%lld of %lld", comment: ""),
                                                            index + 1, entries.count)))
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)

            Spacer().frame(height: 18)
            HStack {
                Button(action: onSkip) {
                    Text("Skip")
                        .font(.blaze(15, .semibold))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 4)
                dots
                Spacer(minLength: 4)
                Button(action: onSeeMore) {
                    Text("See more")
                        .font(.blaze(15, .bold))
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 20).padding(.vertical, 11)
                        .background(LinearGradient(colors: [colours.0, colours.1], startPoint: .leading, endPoint: .trailing))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: 460)
        .background(aurora(colours))
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .padding(.horizontal, 18).padding(.vertical, 24)
        .scaleEffect(entered ? 1 : 0.92)
        .offset(y: entered ? 0 : 28)
        .opacity(entered ? 1 : 0)
        .animation(.easeInOut(duration: 0.35), value: current)
    }

    /// The page dots: the current one stretches and takes its card's colour.
    private var dots: some View {
        HStack(spacing: 6) {
            if entries.count > 1 {
                ForEach(entries.indices, id: \.self) { i in
                    Capsule()
                        .fill(i == current ? palettes[i].0 : palette.onSurfaceVariant.opacity(0.3))
                        .frame(width: i == current ? 20 : 6, height: 6)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// The popup's background: three soft colour fields over the surface, drifting slowly, their
    /// colours those of the card being looked at.
    private func aurora(_ colours: (Color, Color)) -> some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let turn = reduceMotion ? 0.95
                : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.driftSeconds)
                    / Self.driftSeconds * 2 * .pi
            Canvas { ctx, size in
                let w = size.width, h = size.height
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette.surface))
                func field(_ colour: Color, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ strength: Double) {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                             with: .radialGradient(Gradient(colors: [colour.opacity(strength), .clear]),
                                                   center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
                }
                let t = CGFloat(turn)
                field(colours.0, w * (0.18 + 0.08 * sin(t)), h * (0.10 + 0.05 * cos(t)), w * 0.95, 0.50)
                field(colours.1, w * (0.88 - 0.08 * cos(t)), h * (0.45 + 0.06 * sin(t * 2)), w * 0.85, 0.38)
                field(colours.0.mixed(with: colours.1, 0.5), w * (0.40 + 0.10 * sin(t + 1)), h * 1.02, w * 0.80, 0.34)
                // A faint sheen from the top, like light on glass.
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h * 0.35)),
                         with: .linearGradient(Gradient(colors: [.white.opacity(0.06), .clear]),
                                               startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.35)))
            }
        }
    }
}

/// One change, with no box round it: the phone (or the demo) floating on a glow of the card's
/// colours, and under it the badge, heading and words on a soft wash of the same colours. When
/// the card comes into view its words rise in one after another.
struct WhatsNewPopupCard: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: WhatsNewEntry
    let colours: (Color, Color)
    let playing: Bool

    @State private var revealed = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if PhoneDemoView.hasJourney(entry.demo) {
                // The real app on a phone, walking from Home to the feature, on a glow of the card's colours.
                PhoneDemoView(demo: entry.demo, playing: playing)
                    .frame(maxWidth: .infinity)
                    .frame(height: 286)
                    .background(glow)
            } else {
                FeatureDemoView(demo: entry.demo, icon: entry.icon, playing: playing)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .background(palette.surfaceHigh)
                    .background(LinearGradient(colors: [colours.0.opacity(0.26), colours.1.opacity(0.10)],
                                               startPoint: .top, endPoint: .bottom))
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            Spacer().frame(height: 10)

            // The words, on a wash of the card's colours that fades out at its edges, no border.
            VStack(alignment: .leading, spacing: 0) {
                WhatsNewKindBadge(kind: entry.kind, colours: colours)
                    .modifier(Rise(shown: revealed, delay: 0))
                Spacer().frame(height: 10)
                WhatsNewText.accented(entry.heading, accent: colours.0)
                    .font(.blaze(17, .semibold))
                    .foregroundStyle(palette.onSurface)
                    .lineLimit(2, reservesSpace: true)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .modifier(Rise(shown: revealed, delay: 0.12))
                Spacer().frame(height: 6)
                Text(LocalizedStringKey(entry.description))
                    .font(.blaze(14))
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineLimit(3, reservesSpace: true)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(Rise(shown: revealed, delay: 0.24))
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [colours.0.opacity(0.20), colours.1.opacity(0.12), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            )
        }
        .onChange(of: playing) {
            guard playing, !reduceMotion else { revealed = true; return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { revealed = false }
            DispatchQueue.main.async { revealed = true }
        }
    }

    private var glow: some View {
        GeometryReader { geo in
            let size = geo.size
            let glow = min(size.width, size.height) * 0.66
            ZStack {
                RadialGradient(colors: [colours.0.opacity(0.38), .clear], center: .center, startRadius: 0, endRadius: glow)
                    .frame(width: glow * 2, height: glow * 2)
                    .position(x: size.width * 0.38, y: size.height * 0.42)
                RadialGradient(colors: [colours.1.opacity(0.26), .clear], center: .center, startRadius: 0, endRadius: glow * 0.8)
                    .frame(width: glow * 1.6, height: glow * 1.6)
                    .position(x: size.width * 0.66, y: size.height * 0.7)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Fades and lifts the words in one after another as a card comes into view.
private struct Rise: ViewModifier {
    let shown: Bool
    let delay: Double

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            .animation(.easeOut(duration: 0.35).delay(delay), value: shown)
    }
}

/// New, Improved or Fixed, on a pill shaded with the card's colours.
struct WhatsNewKindBadge: View {
    @Environment(\.palette) private var palette
    let kind: WhatsNewKind
    let colours: (Color, Color)

    var body: some View {
        let (label, icon): (String, String) = switch kind {
        case .new: ("New", "party.popper")
        case .improved: ("Improved", "chart.line.uptrend.xyaxis")
        case .fixed: ("Fixed", "checkmark")
        }
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold))
            Text(LocalizedStringKey(label)).font(.blaze(12, .bold))
        }
        .foregroundStyle(palette.onAccent)
        .padding(.leading, 8).padding(.trailing, 10).padding(.vertical, 4)
        .background(LinearGradient(colors: [colours.0, colours.1], startPoint: .leading, endPoint: .trailing))
        .clipShape(Capsule())
    }
}
