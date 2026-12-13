import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The opening page: the flame, BLAZIFY, the year in fire and WRAPPED.
struct WrappedIntroPage: View {
    let onNext: () -> Void
    @State private var visible = false

    var body: some View {
        let year = String(WrappedYear.year())
        WrappedPage(glow: WrappedGlow(x: 0.5, y: 0.42), embers: 34) {
            VStack(spacing: 0) {
                WrappedFloatingLogo(size: 96).wrappedReveal(visible, 0)
                Text(verbatim: "BLAZIFY")
                    .font(.system(size: 18, weight: .bold))
                    .tracking(9)
                    .foregroundStyle(WrappedColors.text)
                    .wrappedReveal(visible, 250)
                FireNumber(shown: year, finalText: year, maxSize: 132).wrappedReveal(visible, 450)
                Text(verbatim: String(localized: "Wrapped").uppercased())
                    .font(.system(size: 26, weight: .black))
                    .tracking(12)
                    .foregroundStyle(WrappedColors.text)
                    .wrappedReveal(visible, 650)
                Spacer().frame(height: 18)
                WrappedSubline(text: String(localized: "it's time to see what you've been listening to all this year…"))
                    .wrappedReveal(visible, 850)
            }
            .padding(.bottom, 96)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                WrappedFirePill(action: onNext) { WrappedPillText(text: String(localized: "let's go!")) }
                    .wrappedReveal(visible, 1100)
                    .padding(.bottom, 64)
            }
        }
        .task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            visible = true
        }
    }
}

/// The line before the minutes are counted.
struct WrappedMinutesTeasePage: View {
    let message: WrappedMessage?
    let isDataReady: Bool
    let onNavigateForward: () -> Void
    @State private var shown = false

    var body: some View {
        WrappedPage(glow: WrappedGlow(x: 0.5, y: 0.85), embers: 30) {
            Text(message?.tease ?? "")
                .font(.system(size: 32, weight: .black))
                .foregroundStyle(WrappedColors.text)
                .multilineTextAlignment(.center)
                .lineSpacing(6)
                .padding(.horizontal, 32)
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown ? 1 : 0.9)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { reveal() }
        .onChange(of: isDataReady) { _, _ in reveal() }
        .task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            onNavigateForward()
        }
    }

    private func reveal() {
        guard message != nil, isDataReady, !shown else { return }
        withAnimation(.easeOut(duration: 1)) { shown = true }
    }
}

/// The minutes, counted up between the two lines.
struct WrappedMinutesPage: View {
    let message: WrappedMessage?
    let totalMinutes: Int
    let isVisible: Bool

    var body: some View {
        WrappedCountPage(title: "", count: totalMinutes, subtitle: "", isVisible: isVisible,
                         glow: WrappedGlow(x: 0.5, y: 0.55)) {
            WrappedFormattedText(text: message?.tease ?? "", size: 22, color: WrappedColors.text, weight: .semibold)
        } below: {
            WrappedFormattedText(text: message?.reveal ?? "", size: 17, color: WrappedColors.soft, weight: .regular)
        }
    }
}

/// Text with **bold** parts, the bold ones in Blaze amber.
struct WrappedFormattedText: View {
    let text: String
    let size: CGFloat
    let color: Color
    let weight: Font.Weight

    var body: some View {
        Text(Self.styled(text, size: size))
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .lineSpacing(5)
            .padding(.horizontal, 28)
    }

    static func styled(_ text: String, size: CGFloat) -> AttributedString {
        var out = AttributedString()
        for (i, part) in text.components(separatedBy: "**").enumerated() where !part.isEmpty {
            var piece = AttributedString(part)
            if i % 2 == 1 {
                piece.font = .system(size: size, weight: .black)
                piece.foregroundColor = WrappedColors.amber
            }
            out += piece
        }
        return out
    }
}

/// "You've listened to / 1,234 / unique songs!": a count rising in the Blaze gradient.
struct WrappedCountPage<Above: View, Below: View>: View {
    let title: String
    let count: Int
    let subtitle: String
    let isVisible: Bool
    let glow: WrappedGlow
    @ViewBuilder var above: () -> Above
    @ViewBuilder var below: () -> Below
    @State private var counted: Double = 0

    var body: some View {
        WrappedColumn(glow: glow) {
            above().wrappedReveal(isVisible, 100)
            Spacer().frame(height: 20)
            WrappedCountUp(value: counted, finalValue: count).wrappedReveal(isVisible, 250)
            Spacer().frame(height: 12)
            below().wrappedReveal(isVisible, 600)
        }
        .onAppear { startCounting(isVisible) }
        .onChange(of: isVisible) { _, now in startCounting(now) }
        .onChange(of: count) { _, _ in startCounting(isVisible) }
    }

    private func startCounting(_ visible: Bool) {
        guard visible, count > 0, counted != Double(count) else { return }
        withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 1.6)) { counted = Double(count) }
    }
}

extension WrappedCountPage where Above == WrappedHeadline, Below == WrappedSubline {
    init(title: String, count: Int, subtitle: String, isVisible: Bool, glow: WrappedGlow) {
        self.title = title
        self.count = count
        self.subtitle = subtitle
        self.isVisible = isVisible
        self.glow = glow
        self.above = { WrappedHeadline(text: title) }
        self.below = { WrappedSubline(text: subtitle) }
    }
}

/// "Your top X is …": one picture, a name and the time spent on it.
struct WrappedHeroPage: View {
    let title: String
    let image: URL?
    let circle: Bool
    let name: String
    let detail: String?
    let minutesLine: String
    let isVisible: Bool
    let glow: WrappedGlow

    var body: some View {
        WrappedColumn(glow: glow) {
            WrappedHeadline(text: title).wrappedReveal(isVisible, 100)
            Spacer().frame(height: 4)
            GlowingArt(url: image, size: 200, circle: circle).wrappedReveal(isVisible, 300)
            Spacer().frame(height: 8)
            VStack(spacing: 4) {
                Text(name)
                    .font(.system(size: 28, weight: .black))
                    .foregroundStyle(WrappedColors.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 16))
                        .foregroundStyle(WrappedColors.soft)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 28)
            .wrappedReveal(isVisible, 550)
            Spacer().frame(height: 18)
            Text(minutesLine)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WrappedColors.amber)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(WrappedColors.amber.opacity(0.16))
                .clipShape(Capsule())
                .wrappedReveal(isVisible, 850)
        }
    }
}

/// One row of a top-five page.
struct WrappedRankItem: Identifiable {
    let id: String
    let image: URL?
    let title: String
    let subtitle: String
}

/// A top-five list, each row arriving a beat after the last.
struct WrappedTopFivePage: View {
    let title: String
    let items: [WrappedRankItem]
    let isVisible: Bool
    let glow: WrappedGlow
    let circle: Bool

    var body: some View {
        WrappedColumn(glow: glow) {
            Text(title)
                .font(.system(size: 26, weight: .black))
                .foregroundStyle(WrappedColors.text)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 28)
                .wrappedReveal(isVisible, 100)
            Spacer().frame(height: 18)
            if items.isEmpty {
                WrappedSubline(text: String(localized: "No data available"))
            }
            VStack(spacing: 6) {
                ForEach(Array(items.prefix(5).enumerated()), id: \.element.id) { index, item in
                    WrappedRankRow(rank: index + 1, image: item.image, title: item.title,
                                   subtitle: item.subtitle, circle: circle)
                        .wrappedReveal(isVisible, 350 + index * 170)
                }
            }
            .padding(.horizontal, 20)
        }
    }
}

/// The year's songs as a playlist, under a cover drawn for it.
struct WrappedPlaylistPage: View {
    @ObservedObject var store: WrappedStore
    let isVisible: Bool
    @State private var cover: UIImage?

    var body: some View {
        let year = WrappedYear.year()
        WrappedColumn(glow: WrappedGlow(x: 0.5, y: 0.45)) {
            WrappedHeadline(text: String(localized: "Your personal playlist is ready!")).wrappedReveal(isVisible, 100)
            Spacer().frame(height: 20)
            ZStack {
                RadialGradient(colors: [WrappedColors.ember.opacity(0.5), .clear], center: .center,
                               startRadius: 0, endRadius: 160)
                if let cover {
                    Image(uiImage: cover)
                        .resizable()
                        .frame(width: 248, height: 248)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .accessibilityLabel(Text("Album art"))
                }
            }
            .frame(width: 320, height: 320)
            .wrappedReveal(isVisible, 300)
            Text(String(format: String(localized: "Your %@ Wrapped"), String(year)))
                .font(.system(size: 24, weight: .black))
                .foregroundStyle(WrappedColors.text)
                .wrappedReveal(isVisible, 550)
            Spacer().frame(height: 32)
            WrappedFirePill(action: { store.createPlaylist() }) {
                switch store.playlistState {
                case .creating:
                    ProgressView().tint(WrappedColors.onFire)
                case .success:
                    WrappedPillText(text: String(localized: "Playlist saved"))
                case .idle, .signInNeeded:
                    WrappedPillText(text: String(localized: "Create playlist"))
                }
            }
            .wrappedReveal(isVisible, 800)
            if store.playlistState == .signInNeeded {
                WrappedSubline(text: String(localized: "Sign in to use playlists"))
                    .padding(.top, 12)
            }
        }
        .task {
            if cover == nil { cover = WrappedCover.render(year: year, size: 720) }
        }
    }
}

/// The last page: thanks, and the way out.
struct WrappedConclusionPage: View {
    let onClose: () -> Void

    var body: some View {
        WrappedColumn(glow: WrappedGlow(x: 0.5, y: 0.4)) {
            WrappedFloatingLogo(size: 88).wrappedReveal(true, 0)
            Text("Thank you for listening!")
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(WrappedColors.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
                .wrappedReveal(true, 250)
            Spacer().frame(height: 8)
            WrappedSubline(text: String(localized: "Made with ❤️ for music lovers")).wrappedReveal(true, 450)
            Spacer().frame(height: 6)
            Text(verbatim: "BLAZIFY · " + String(localized: "Wrapped").uppercased() + " \(WrappedYear.year())")
                .font(.system(size: 13, weight: .bold))
                .tracking(3)
                .foregroundStyle(WrappedColors.amber)
                .wrappedReveal(true, 600)
            Spacer().frame(height: 40)
            Button(action: onClose) {
                Text("Close Wrapped")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(WrappedColors.text)
                    .padding(.horizontal, 32)
                    .frame(height: 52)
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(WrappedColors.amber, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .wrappedReveal(true, 800)
        }
    }
}
