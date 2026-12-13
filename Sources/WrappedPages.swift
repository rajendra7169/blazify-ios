import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The opening page: the flame, BLAZIFY, the year rolling in and WRAPPED.
struct WrappedIntroPage: View {
    let onNext: () -> Void
    @Environment(\.wrappedPalette) private var palette
    @State private var visible = false

    var body: some View {
        let year = String(WrappedYear.year())
        WrappedPage(particles: 18) {
            VStack(spacing: 0) {
                WrappedPulseLogo(size: 96).wrappedReveal(visible, 0)
                Text(verbatim: "BLAZIFY")
                    .font(.system(size: 18, weight: .bold))
                    .tracking(9)
                    .foregroundStyle(palette.text)
                    .wrappedReveal(visible, 250)
                WrappedScoreNumber(text: year, play: visible, maxSize: 132, color: palette.accent,
                                   stripe: false, duration: 1.8)
                    .wrappedReveal(visible, 450)
                Text(verbatim: String(localized: "Wrapped").uppercased())
                    .font(.system(size: 26, weight: .black))
                    .tracking(12)
                    .foregroundStyle(palette.text)
                    .wrappedReveal(visible, 650)
                Spacer().frame(height: 18)
                WrappedSubline(text: String(localized: "it's time to see what you've been listening to all this year…"))
                    .wrappedReveal(visible, 850)
            }
            .padding(.bottom, 96)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                WrappedAccentPill(action: onNext) { WrappedPillText(text: String(localized: "let's go!")) }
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
    let isVisible: Bool
    let onNavigateForward: () -> Void
    @Environment(\.wrappedPalette) private var palette
    @State private var shown = false

    var body: some View {
        WrappedPage {
            Text(message?.tease ?? "")
                .font(.system(size: 32, weight: .black))
                .foregroundStyle(palette.text)
                .multilineTextAlignment(.center)
                .lineSpacing(6)
                .padding(.horizontal, 32)
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown ? 1 : 0.9)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { reveal() }
        .onChange(of: isDataReady) { _, _ in reveal() }
        .onChange(of: isVisible) { _, _ in reveal() }
        // The next page is built ahead of time, so the countdown waits until this one is on screen.
        .task(id: isVisible) {
            guard isVisible else { return }
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled { onNavigateForward() }
        }
    }

    private func reveal() {
        guard message != nil, isDataReady, isVisible, !shown else { return }
        withAnimation(.easeOut(duration: 1)) { shown = true }
    }
}

/// The minutes, rolled in between the two lines.
struct WrappedMinutesPage: View {
    let message: WrappedMessage?
    let totalMinutes: Int
    let isVisible: Bool
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        WrappedCountPage(title: "", count: totalMinutes, subtitle: "", isVisible: isVisible) {
            WrappedFormattedText(text: message?.tease ?? "", size: 22, color: palette.text,
                                 accent: palette.accent, weight: .semibold)
        } below: {
            WrappedFormattedText(text: message?.reveal(minutes: totalMinutes) ?? "", size: 17, color: palette.soft,
                                 accent: palette.accent, weight: .regular)
        }
    }
}

/// Text with **bold** parts, the bold ones in the accent.
struct WrappedFormattedText: View {
    let text: String
    let size: CGFloat
    let color: Color
    let accent: Color
    let weight: Font.Weight

    var body: some View {
        Text(Self.styled(text, size: size, accent: accent))
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color)
            .multilineTextAlignment(.center)
            .lineSpacing(5)
            .padding(.horizontal, 28)
    }

    static func styled(_ text: String, size: CGFloat, accent: Color) -> AttributedString {
        var out = AttributedString()
        for (i, part) in text.components(separatedBy: "**").enumerated() where !part.isEmpty {
            var piece = AttributedString(part)
            if i % 2 == 1 {
                piece.font = Font.system(size: size, weight: .black)
                piece.foregroundColor = accent
            }
            out += piece
        }
        return out
    }
}

/// "You've listened to / 1,234 / unique songs!": the count rolls in on a scoreboard.
struct WrappedCountPage<Above: View, Below: View>: View {
    let title: String
    let count: Int
    let subtitle: String
    let isVisible: Bool
    @ViewBuilder var above: () -> Above
    @ViewBuilder var below: () -> Below

    var body: some View {
        WrappedColumn {
            above().wrappedReveal(isVisible, 100)
            Spacer().frame(height: 18)
            WrappedScoreNumber(text: count.formatted(), play: isVisible && count > 0)
                .wrappedReveal(isVisible, 250)
            Spacer().frame(height: 14)
            below().wrappedReveal(isVisible, 700)
        }
    }
}

extension WrappedCountPage where Above == WrappedHeadline, Below == WrappedSubline {
    init(title: String, count: Int, subtitle: String, isVisible: Bool) {
        self.title = title
        self.count = count
        self.subtitle = subtitle
        self.isVisible = isVisible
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
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        WrappedColumn {
            WrappedHeadline(text: title).wrappedReveal(isVisible, 100)
            Spacer().frame(height: circle ? 6 : 22)
            WrappedHeroArt(url: image, size: circle ? 196 : 210, circle: circle, play: isVisible)
                .wrappedReveal(isVisible, 300)
            Spacer().frame(height: circle ? 6 : 22)
            VStack(spacing: 4) {
                Text(name)
                    .font(.system(size: 28, weight: .black))
                    .foregroundStyle(palette.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 16))
                        .foregroundStyle(palette.soft)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 28)
            .wrappedReveal(isVisible, 550)
            Spacer().frame(height: 18)
            // Plain text, no capsule: only the number stands out, in bold amber.
            Text(Self.numbersBold(minutesLine, accent: palette.accent))
                .font(.system(size: 17))
                .foregroundStyle(palette.soft)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 28)
                .wrappedReveal(isVisible, 850)
        }
    }

    /// Every number in the line in the accent and black weight; the words left as they are.
    static func numbersBold(_ line: String, accent: Color) -> AttributedString {
        var out = AttributedString()
        guard let regex = try? NSRegularExpression(pattern: "[\\d.,]*\\d") else { return AttributedString(line) }
        let ns = line as NSString
        var last = 0
        for match in regex.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            out += AttributedString(ns.substring(with: NSRange(location: last, length: match.range.location - last)))
            var number = AttributedString(ns.substring(with: match.range))
            number.font = Font.system(size: 17, weight: .black)
            number.foregroundColor = accent
            out += number
            last = match.range.location + match.range.length
        }
        out += AttributedString(ns.substring(from: last))
        return out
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
    let circle: Bool
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        WrappedColumn {
            Text(title)
                .font(.system(size: 26, weight: .black))
                .foregroundStyle(palette.text)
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
                        .wrappedReveal(isVisible, 350 + index * 140)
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
    @Environment(\.wrappedPalette) private var palette
    @State private var cover: UIImage?

    var body: some View {
        let year = WrappedYear.year()
        WrappedColumn {
            WrappedHeadline(text: String(localized: "Your personal playlist is ready!")).wrappedReveal(isVisible, 100)
            Spacer().frame(height: 20)
            ZStack {
                if let cover {
                    Image(uiImage: cover)
                        .resizable()
                        .frame(width: 248, height: 248)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(palette.faint, lineWidth: 1))
                        .shadow(color: .black.opacity(palette.dark ? 0 : 0.25), radius: palette.dark ? 0 : 14, y: 6)
                        .accessibilityLabel(Text("Album art"))
                }
            }
            .frame(width: 292, height: 292)
            .wrappedReveal(isVisible, 300)
            Text(String(format: String(localized: "Your %@ Wrapped"), String(year)))
                .font(.system(size: 24, weight: .black))
                .foregroundStyle(palette.text)
                .wrappedReveal(isVisible, 550)
            Spacer().frame(height: 32)
            WrappedAccentPill(action: { store.createPlaylist() }) {
                switch store.playlistState {
                case .creating:
                    ProgressView().tint(palette.onAccent)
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
    let isVisible: Bool
    let onMakeVideo: () -> Void
    let onClose: () -> Void
    @Environment(\.wrappedPalette) private var palette

    var body: some View {
        WrappedColumn {
            WrappedPulseLogo(size: 88).wrappedReveal(isVisible, 0)
            Text("Thank you for listening!")
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(palette.text)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
                .wrappedReveal(isVisible, 250)
            Spacer().frame(height: 8)
            WrappedSubline(text: String(localized: "Made with ❤️ for music lovers")).wrappedReveal(isVisible, 450)
            Spacer().frame(height: 6)
            Text(verbatim: "BLAZIFY · " + String(localized: "Wrapped").uppercased() + " \(WrappedYear.year())")
                .font(.system(size: 13, weight: .bold))
                .tracking(3)
                .foregroundStyle(palette.accent)
                .wrappedReveal(isVisible, 600)
            Spacer().frame(height: 36)
            // The year as a 30-second video with the real songs, ready for Stories.
            Button(action: onMakeVideo) {
                Text("Make my year video")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 34)
                    .frame(height: 54)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            .buttonStyle(.plain)
            .wrappedReveal(isVisible, 750)
            Spacer().frame(height: 12)
            Button(action: onClose) {
                Text("Close Wrapped")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.text)
                    .padding(.horizontal, 32)
                    .frame(height: 52)
                    .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(palette.accent, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .wrappedReveal(isVisible, 850)
        }
    }
}
