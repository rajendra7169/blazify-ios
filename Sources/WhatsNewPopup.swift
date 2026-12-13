import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The popup Home shows once after an update: one card per change, swiped through, each with its
/// demo. Skip closes it; See more opens the full What's new page.
///
/// Behind the cards, soft colour fields drift and blend from one card's colours into the next as
/// the cards are swiped. With Reduce Motion on the popup holds still.
///
/// It fits any window: the title and the buttons always show, and a card too tall for the space
/// left (a small phone, large text) scrolls on its own. On a phone held sideways each card puts
/// its demo beside its words instead of above them.
struct WhatsNewPopup: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let version: String
    let entries: [WhatsNewEntry]
    let onSkip: () -> Void
    let onSeeMore: () -> Void

    @State private var page: Int? = 0
    @State private var entered = false
    /// The slow clock for the drifting colours, in turns. Each time a card settles it glides on by
    /// one turn and slows to a stop, so a popup left open draws no frames at all.
    @State private var drift: Double = 0.15

    /// How long the background's colour fields take to drift once round, in seconds.
    private static let driftSeconds = 16.0

    /// One card's two colours, from the theme so album colours, light, dark and pure black all work.
    private var palettes: [(Color, Color)] {
        let a = palette.accent, b = palette.accent.demoHueShifted(40), c = palette.accent.demoHueShifted(-28)
        let pairs = [(a, b), (b, c), (c, a), (a, c), (b, a), (c, b)]
        return entries.indices.map { pairs[$0 % pairs.count] }
    }

    /// How strong the colour fields are: softer on a light theme, so the words keep their contrast.
    private var tint: Double { palette.dark ? 0.7 : 0.5 }

    private var current: Int { min(max(page ?? 0, 0), max(entries.count - 1, 0)) }

    var body: some View {
        GeometryReader { geo in
            // Sideways: wider than tall, and too short to stack the demo over the words.
            let sideways = geo.size.width > geo.size.height && geo.size.height < 600
            let outerV: CGFloat = sideways ? 12 : 24
            let innerV: CGFloat = sideways ? 14 : 20
            // What the title row, the buttons and the paddings take; the demo gets the rest, within
            // limits: full size on most phones, smaller on short ones so the words still show.
            let sideRoom: CGFloat = geo.size.height - outerV * 2 - innerV * 2 - 120
            let tallRoom: CGFloat = geo.size.height - 390
            let demoHeight: CGFloat = sideways ? min(286, max(150, sideRoom)) : min(286, max(170, tallRoom))
            let maxWidth: CGFloat = sideways ? 760 : 460
            let width = min(maxWidth, geo.size.width - 36)
            ZStack {
                Color.black.opacity(entered ? 0.45 : 0)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onSkip)
                if !entries.isEmpty {
                    card(sideways: sideways, demoHeight: demoHeight, innerV: innerV, width: width,
                         maxHeight: geo.size.height - outerV * 2)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onAppear {
            if reduceMotion { entered = true } else {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) { entered = true }
                glide()
            }
        }
        .onChange(of: current) { glide() }
    }

    private func glide() {
        guard !reduceMotion else { return }
        withAnimation(.timingCurve(0, 0, 0.2, 1, duration: Self.driftSeconds)) { drift += 1 }
    }

    private func card(sideways: Bool, demoHeight: CGFloat, innerV: CGFloat, width: CGFloat, maxHeight: CGFloat) -> some View {
        let colours = palettes[current]
        // The cards' room: what the title and the buttons leave, and no more than a card needs.
        let pageHeight = min(max(120, maxHeight - innerV * 2 - 130), sideways ? demoHeight : demoHeight + 200)
        let pageWidth = width - 40
        return VStack(alignment: .leading, spacing: 0) {
            Text(String(format: NSLocalizedString("What's new in %@", comment: ""), version))
                .font(.blaze(22, .semibold))
                .foregroundStyle(palette.onSurface)
                // Two lines at most, so large text wraps rather than cutting off the version.
                .lineLimit(2)
                .padding(.horizontal, 24)
                .accessibilityAddTraits(.isHeader)
            Spacer().frame(height: sideways ? 10 : 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                        ScrollView(.vertical, showsIndicators: false) {
                            WhatsNewPopupCard(entry: entry, colours: palettes[index], playing: index == current,
                                              tint: tint, sideways: sideways, demoHeight: demoHeight,
                                              pageWidth: pageWidth)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(width: pageWidth, height: pageHeight)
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
            .frame(height: pageHeight)
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)

            Spacer().frame(height: sideways ? 10 : 18)
            HStack {
                Button(action: onSkip) {
                    Text("Skip")
                        .font(.blaze(15, .semibold))
                        .foregroundStyle(palette.onSurface.opacity(0.85))
                        .lineLimit(1)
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
                        .lineLimit(1)
                        .padding(.horizontal, 20).padding(.vertical, 11)
                        .background(LinearGradient(colors: [colours.0, colours.1], startPoint: .leading, endPoint: .trailing))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, innerV)
        .frame(width: width)
        .background(WhatsNewAurora(first: colours.0, second: colours.1, base: palette.surface,
                                   tint: tint, drift: drift))
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .scaleEffect(entered ? 1 : 0.92)
        .offset(y: entered ? 0 : 28)
        .opacity(entered ? 1 : 0)
        .animation(.easeInOut(duration: 0.35), value: current)
    }

    /// The page dots: the current one stretches and takes its card's colour. They shrink to fit
    /// when there are many cards.
    private var dots: some View {
        let dot: CGFloat = entries.count > 7 ? 5 : 6
        return HStack(spacing: entries.count > 7 ? 4 : 6) {
            if entries.count > 1 {
                ForEach(entries.indices, id: \.self) { i in
                    Capsule()
                        .fill(i == current ? palettes[i].0 : palette.onSurfaceVariant.opacity(0.3))
                        .frame(width: i == current ? dot + 14 : dot, height: dot)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The popup's background: three soft colour fields over the surface, drifting with `drift` (in
/// turns), their colours those of the card being looked at. Animatable, so SwiftUI draws it only
/// while the drift is gliding.
struct WhatsNewAurora: View, Animatable {
    let first: Color
    let second: Color
    let base: Color
    let tint: Double
    var drift: Double

    var animatableData: Double {
        get { drift }
        set { drift = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            let turn = CGFloat(drift * 2 * .pi)
            // Sized by the shorter side: a wide popup on a phone held sideways would otherwise be
            // flooded with colour and its words lose their contrast.
            let s = min(w, h)
            func field(_ colour: Color, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ strength: Double) {
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [colour.opacity(strength * tint), .clear]),
                                               center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
            }
            field(first, w * (0.18 + 0.08 * sin(turn)), h * (0.10 + 0.05 * cos(turn)), s * 0.95, 0.50)
            field(second, w * (0.88 - 0.08 * cos(turn)), h * (0.45 + 0.06 * sin(turn * 2)), s * 0.85, 0.38)
            field(first.mixed(with: second, 0.5), w * (0.40 + 0.10 * sin(turn + 1)), h * 1.02, s * 0.80, 0.34)
            // A faint sheen from the top, like light on glass.
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h * 0.35)),
                     with: .linearGradient(Gradient(colors: [.white.opacity(0.06), .clear]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.35)))
        }
    }
}

/// One change, with no box round it: the phone (or the demo) floating on a glow of the card's
/// colours, and under it the badge, heading and words on a soft wash of the same colours. When
/// the card comes into view its words rise in one after another. Sideways, the demo sits beside
/// the words.
struct WhatsNewPopupCard: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: WhatsNewEntry
    let colours: (Color, Color)
    let playing: Bool
    var tint: Double = 0.7
    var sideways = false
    var demoHeight: CGFloat = 286
    var pageWidth: CGFloat = 320

    @State private var revealed = true

    var body: some View {
        Group {
            if sideways {
                HStack(alignment: .center, spacing: 12) {
                    demo.frame(width: pageWidth * 0.42 - 6)
                    words.frame(width: pageWidth * 0.58 - 6)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    demo
                    words
                }
            }
        }
        .onChange(of: playing) {
            guard playing, !reduceMotion else { revealed = true; return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { revealed = false }
            DispatchQueue.main.async { revealed = true }
        }
    }

    @ViewBuilder private var demo: some View {
        if PhoneDemoView.hasJourney(entry.demo) {
            // The real app on a phone, walking from Home to the feature, on a glow of the card's colours.
            PhoneDemoView(demo: entry.demo, playing: playing)
                .frame(maxWidth: .infinity)
                .frame(height: demoHeight)
                .background(glow)
        } else {
            FeatureDemoView(demo: entry.demo, icon: entry.icon, playing: playing)
                .frame(maxWidth: .infinity)
                .frame(height: min(150, demoHeight))
                .background(palette.surfaceHigh)
                .background(LinearGradient(colors: [colours.0.opacity(0.26 * tint), colours.1.opacity(0.10 * tint)],
                                           startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    /// The words, on a wash of the card's colours that fades out at its edges, no border.
    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            WhatsNewKindBadge(kind: entry.kind, colours: colours)
                .modifier(Rise(shown: revealed, delay: 0))
            Spacer().frame(height: 10)
            WhatsNewText.accented(entry.heading, accent: colours.0)
                .font(.blaze(17, .semibold))
                .foregroundStyle(palette.onSurface)
                .lineLimit(sideways ? 6 : 2, reservesSpace: !sideways)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .modifier(Rise(shown: revealed, delay: 0.12))
            Spacer().frame(height: 6)
            Text(LocalizedStringKey(entry.description))
                .font(.blaze(14))
                // The main text colour, so the words keep their contrast over the colours.
                .foregroundStyle(palette.onSurface.opacity(0.85))
                .lineLimit(sideways ? 8 : 3, reservesSpace: !sideways)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(Rise(shown: revealed, delay: 0.24))
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [colours.0.opacity(0.20 * tint), colours.1.opacity(0.12 * tint), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        )
    }

    private var glow: some View {
        GeometryReader { geo in
            let size = geo.size
            let glow = min(size.width, size.height) * 0.66
            ZStack {
                RadialGradient(colors: [colours.0.opacity(0.38 * tint), .clear], center: .center, startRadius: 0, endRadius: glow)
                    .frame(width: glow * 2, height: glow * 2)
                    .position(x: size.width * 0.38, y: size.height * 0.42)
                RadialGradient(colors: [colours.1.opacity(0.26 * tint), .clear], center: .center, startRadius: 0, endRadius: glow * 0.8)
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
