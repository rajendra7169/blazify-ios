import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The Blaze colours Wrapped is drawn in: the brand amber running into ember orange.
enum WrappedColors {
    static let amber = Color(hex: 0xFFA726)
    static let ember = Color(hex: 0xFF7043)
    static let deep = Color(hex: 0xE64A19)
    static let text = Color.white
    static let soft = Color.white.opacity(0.72)
    static let faint = Color.white.opacity(0.10)
    static let fire = LinearGradient(colors: [amber, ember], startPoint: .topLeading, endPoint: .bottomTrailing)
    /// The dark brown the Blaze gradient's own type is printed in.
    static let onFire = Color(hex: 0x2A0E00)
}

/// Where a page's glow sits, as a fraction of its width and height.
struct WrappedGlow: Equatable {
    let x: CGFloat
    let y: CGFloat
}

/// Every Wrapped page stands on this: black, one slow amber glow and embers drifting up. One
/// clock drives the glow's breathing and every ember, drawn in a single canvas.
struct WrappedPage<Content: View>: View {
    var glow = WrappedGlow(x: 0.5, y: 0.35)
    var embers = 22
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            Color.black
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    WrappedPaint.glow(ctx, size: size, glow: glow, t: t)
                    WrappedPaint.embers(ctx, size: size, count: embers, t: t)
                }
            }
            .allowsHitTesting(false)
            content()
        }
    }
}

/// The drawing behind every page, kept out of the views so it costs no layout.
enum WrappedPaint {
    static func glow(_ ctx: GraphicsContext, size: CGSize, glow: WrappedGlow, t: Double) {
        // Breathes between 75 % and 100 % over 6.4 s.
        let breathe = 0.875 + 0.125 * sin(t * 2 * .pi / 6.4)
        let center = CGPoint(x: size.width * glow.x, y: size.height * glow.y)
        let radius = max(size.width, size.height) * 0.62
        let gradient = Gradient(colors: [
            WrappedColors.amber.opacity(0.34 * breathe),
            WrappedColors.ember.opacity(0.14 * breathe),
            .clear,
        ])
        ctx.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                 with: .radialGradient(gradient, center: center, startRadius: 0, endRadius: radius))
    }

    private struct Ember {
        let x, y, radius, speed, sway, warmth, alpha: Double
    }

    private static var cache: [Int: [Ember]] = [:]

    private static func embers(_ count: Int) -> [Ember] {
        if let hit = cache[count] { return hit }
        var random = SeededRandom(seed: UInt64(count * 31 + 7))
        let made = (0..<count).map { _ in
            Ember(x: random.next(), y: random.next(), radius: 1.2 + random.next() * 2.8,
                  speed: 0.025 + random.next() * 0.06, sway: random.next() * 6.28,
                  warmth: random.next(), alpha: 0.35 + random.next() * 0.5)
        }
        cache[count] = made
        return made
    }

    /// Small sparks rising and swaying, like embers off a fire.
    static func embers(_ ctx: GraphicsContext, size: CGSize, count: Int, t: Double) {
        let seconds = t.truncatingRemainder(dividingBy: 600)
        for e in embers(count) {
            let y = ((e.y - seconds * e.speed).truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
            let x = e.x + sin(seconds * 0.7 + e.sway) * 0.018
            // Brightest low down, fading out as they rise.
            let fade = min(max(y * 1.3, 0), 1)
            let color = e.warmth < 0.5 ? WrappedColors.amber : WrappedColors.deep
            let c = CGPoint(x: x * size.width, y: y * size.height)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - e.radius, y: c.y - e.radius, width: e.radius * 2, height: e.radius * 2)),
                     with: .color(color.opacity(e.alpha * fade)))
        }
    }
}

/// The same sparks on every visit, so a page never reshuffles its embers.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double((state >> 11) & ((1 << 53) - 1)) / Double(1 << 53)
    }
}

/// Fades and lifts a piece in after a delay, once its page is shown, and keeps it there.
private struct WrappedReveal: ViewModifier {
    let visible: Bool
    let delay: Double
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on ? 0 : 28)
            .onAppear { if visible { show() } }
            .onChange(of: visible) { _, now in if now { show() } }
    }

    private func show() {
        guard !on else { return }
        withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.7).delay(delay)) { on = true }
    }
}

extension View {
    /// Fades and lifts this in `ms` milliseconds after `visible` first turns true.
    func wrappedReveal(_ visible: Bool, _ ms: Int) -> some View {
        modifier(WrappedReveal(visible: visible, delay: Double(ms) / 1000))
    }
}

/// The line above a number or a reveal.
struct WrappedHeadline: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(WrappedColors.text)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .padding(.horizontal, 28)
    }
}

struct WrappedSubline: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 17))
            .foregroundStyle(WrappedColors.soft)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .padding(.horizontal, 28)
    }
}

/// A big count in the Blaze gradient. It is sized once for its final value, so the counting
/// up never makes it jump in size.
struct FireNumber: View {
    let shown: String
    let finalText: String
    var maxSize: CGFloat = 120

    var body: some View {
        let size = Self.fit(finalText, maxSize: maxSize, width: UIScreen.main.bounds.width - 40)
        Text(shown)
            .font(.system(size: size, weight: .black))
            .tracking(-2)
            .foregroundStyle(WrappedColors.fire)
            .lineLimit(1)
            .fixedSize()
            .frame(maxWidth: .infinity)
            .frame(height: size * 1.12)
    }

    static func fit(_ text: String, maxSize: CGFloat, width: CGFloat) -> CGFloat {
        var size = maxSize
        while size > 24 {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: size, weight: .black), .kern: -2.0,
            ]
            if (text as NSString).size(withAttributes: attributes).width <= width { break }
            size *= 0.92
        }
        return size
    }
}

/// A number counting up: SwiftUI hands it every value between, so the digits roll.
struct WrappedCountUp: View, Animatable {
    var value: Double
    let finalValue: Int
    var maxSize: CGFloat = 120

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        FireNumber(shown: Int(value.rounded(.down)).formatted(), finalText: finalValue.formatted(), maxSize: maxSize)
    }
}

/// Artwork with a Blaze ring. Under the picture sits a gradient tile with an icon, so a missing
/// or failed picture still looks deliberate instead of empty.
struct WrappedArt: View {
    let url: URL?
    let size: CGFloat
    let circle: Bool
    var ring: CGFloat = 2

    var body: some View {
        let corner = size * 0.1
        let inset = ring + 3
        ZStack {
            LinearGradient(colors: [WrappedColors.amber.opacity(0.35), WrappedColors.deep.opacity(0.25)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: circle ? "person.fill" : "music.note")
                .font(.system(size: size * 0.3, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.55))
            if url != nil {
                RemoteImage(url: url, size: size, logo: false) { Color.clear }
            }
        }
        .frame(width: size - inset * 2, height: size - inset * 2)
        .clipShape(circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: max(corner - 3, 2), style: .continuous)))
        .frame(width: size, height: size)
        .overlay {
            if circle {
                Circle().strokeBorder(WrappedColors.fire, lineWidth: ring)
            } else {
                RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(WrappedColors.fire, lineWidth: ring)
            }
        }
    }
}

/// A hero picture with a warm glow behind it.
struct GlowingArt: View {
    let url: URL?
    let size: CGFloat
    let circle: Bool

    var body: some View {
        ZStack {
            RadialGradient(colors: [WrappedColors.ember.opacity(0.45), .clear], center: .center,
                           startRadius: 0, endRadius: (size + 40) / 2)
            WrappedArt(url: url, size: size, circle: circle, ring: 3)
        }
        .frame(width: size + 40, height: size + 40)
    }
}

/// One row of a top-five list; the first gets a warm card under it.
struct WrappedRankRow: View {
    let rank: Int
    let image: URL?
    let title: String
    let subtitle: String
    let circle: Bool

    var body: some View {
        let first = rank == 1
        HStack(spacing: 0) {
            Text("\(rank)")
                .font(.system(size: first ? 34 : 28, weight: .black))
                .foregroundStyle(WrappedColors.fire)
                .frame(width: 40)
            Spacer().frame(width: 12)
            WrappedArt(url: image, size: first ? 64 : 54, circle: circle, ring: 1.5)
            Spacer().frame(width: 14)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: first ? 18 : 16, weight: .bold))
                    .foregroundStyle(WrappedColors.text)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 14))
                    .foregroundStyle(WrappedColors.soft)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, first ? 12 : 8)
        .background(first ? WrappedColors.amber.opacity(0.14) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// A page laid out as a centred column over `WrappedPage`.
struct WrappedColumn<Content: View>: View {
    var glow = WrappedGlow(x: 0.5, y: 0.35)
    @ViewBuilder var content: () -> Content

    var body: some View {
        WrappedPage(glow: glow) {
            VStack(spacing: 0) { content() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 24)
        }
    }
}

/// A gently swaying logo, for the first and last pages.
struct WrappedFloatingLogo: View {
    let size: CGFloat
    @State private var lifted = false

    var body: some View {
        ZStack {
            RadialGradient(colors: [WrappedColors.amber.opacity(0.5), .clear], center: .center,
                           startRadius: 0, endRadius: size * 0.85)
            Image(bundleImage: "blaze_logo")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .offset(y: lifted ? 6 : -6)
        }
        .frame(width: size * 1.7, height: size * 1.7)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { lifted = true }
        }
    }
}

/// The bold call-to-action pill, in the Blaze gradient.
struct WrappedFirePill<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .padding(.horizontal, 36)
                .frame(height: 54)
                .background(WrappedColors.fire)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The words on a fire pill.
struct WrappedPillText: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 17, weight: .black)).foregroundStyle(WrappedColors.onFire)
    }
}

/// The cover of the year's playlist, drawn here rather than shipped as a picture: the Blaze
/// gradient, rings like the Together orbit, the glyph, BLAZIFY / WRAPPED and the year.
enum WrappedCover {
    static func render(year: Int, size: CGFloat = 1024) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            let cg = context.cgContext
            let s = size
            let colors = [UIColor(red: 1, green: 0xB7 / 255, blue: 0x4D / 255, alpha: 1).cgColor,
                          UIColor(red: 1, green: 0x70 / 255, blue: 0x43 / 255, alpha: 1).cgColor,
                          UIColor(red: 0xD8 / 255, green: 0x43 / 255, blue: 0x15 / 255, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: s, y: s), options: [])
            }

            let cx = s * 0.78
            let cy = s * 0.26
            cg.setLineWidth(s * 0.006)
            for (r, a) in [(0.16, 0.55), (0.27, 0.35), (0.40, 0.22), (0.55, 0.12)] as [(CGFloat, CGFloat)] {
                cg.setStrokeColor(UIColor.white.withAlphaComponent(a).cgColor)
                cg.strokeEllipse(in: CGRect(x: cx - s * r, y: cy - s * r, width: s * r * 2, height: s * r * 2))
            }
            cg.setFillColor(UIColor.white.cgColor)
            let d1 = CGPoint(x: cx - s * 0.27 * 0.71, y: cy + s * 0.27 * 0.71)
            cg.fillEllipse(in: CGRect(x: d1.x - s * 0.022, y: d1.y - s * 0.022, width: s * 0.044, height: s * 0.044))
            cg.setFillColor(UIColor.white.withAlphaComponent(0.67).cgColor)
            let d2 = CGPoint(x: cx + s * 0.40, y: cy + s * 0.04)
            cg.fillEllipse(in: CGRect(x: d2.x - s * 0.016, y: d2.y - s * 0.016, width: s * 0.032, height: s * 0.032))

            if let glyph = UIImage(named: "blaze_logo_white") {
                glyph.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(x: s * 0.07, y: s * 0.07, width: s * 0.11, height: s * 0.11))
            }

            func draw(_ text: String, size: CGFloat, weight: UIFont.Weight, kern: CGFloat, color: UIColor, x: CGFloat, baseline: CGFloat) {
                let font = UIFont.systemFont(ofSize: size, weight: weight)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .kern: kern, .foregroundColor: color]
                (text as NSString).draw(at: CGPoint(x: x, y: baseline - font.ascender), withAttributes: attributes)
            }
            draw("BLAZIFY", size: s * 0.05, weight: .bold, kern: s * 0.05 * 0.32, color: .white,
                 x: s * 0.07 + s * 0.135, baseline: s * 0.07 + s * 0.075)
            draw("WRAPPED", size: s * 0.15, weight: .black, kern: -s * 0.0015, color: .white,
                 x: s * 0.065, baseline: s * 0.70)
            draw(String(year), size: s * 0.27, weight: .black, kern: -s * 0.008,
                 color: UIColor(red: 0x2A / 255, green: 0x0E / 255, blue: 0, alpha: 1),
                 x: s * 0.055, baseline: s * 0.93)
        }
    }
}

/// The Home card that offers Wrapped: the Blaze gradient, rings, the year and an Open pill.
struct WrappedHomeCard: View {
    let ready: Bool
    let onOpen: () -> Void

    var body: some View {
        let year = WrappedYear.year()
        ZStack(alignment: .bottomTrailing) {
            LinearGradient(colors: [Color(hex: 0xFFA726), Color(hex: 0xFF7043), Color(hex: 0xD84315)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            GeometryReader { geo in
                let h = geo.size.height
                let c = CGPoint(x: geo.size.width * 0.86, y: h * 0.22)
                let radii: [CGFloat] = [0.30, 0.52, 0.76]
                let alphas: [Double] = [0.35, 0.22, 0.12]
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .stroke(Color.white.opacity(alphas[i]), lineWidth: 1.5)
                        .frame(width: h * radii[i] * 2, height: h * radii[i] * 2)
                        .position(c)
                }
            }
            Text(verbatim: String(year))
                .font(.system(size: 84, weight: .black))
                .tracking(-3)
                .foregroundStyle(WrappedColors.onFire.opacity(0.22))
                .padding(.trailing, 12)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(bundleImage: "blaze_logo_white")
                        .renderingMode(.template)
                        .resizable().scaledToFit()
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                    Text(verbatim: "BLAZIFY · " + String(localized: "Wrapped").uppercased() + " \(year)")
                        .font(.system(size: 12, weight: .bold))
                        .tracking(2)
                        .foregroundStyle(.white)
                }
                Spacer().frame(height: 12)
                Text("YOUR WRAPPED IS READY!")
                    .font(.system(size: 24, weight: .black))
                    .foregroundStyle(.white)
                Spacer().frame(height: 4)
                Text("Time to see what you loved all this year…")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.white.opacity(0.85))
                Spacer().frame(height: 16)
                Button(action: onOpen) {
                    Group {
                        if ready {
                            Text("Open").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                        } else {
                            BlazeLoader(size: 18, tint: .white)
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 11)
                    .background(Color(hex: 0x1A0A00).opacity(ready ? 1 : 0.5))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!ready)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(16)
    }
}
