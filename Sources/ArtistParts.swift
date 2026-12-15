import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

// The pieces of the artist page, each the same as on Android (ArtistPageParts.kt):
// sizes in points where Android has dp, Material's type scale where it names one
// (title large 22, title medium 16, body medium 14, body small 12, label large 14,
// label medium 12, label small 11), and the playing song's colours throughout.

/// The bar over the photo and the chip row, in points.
enum ArtistMetrics {
    /// The bar under the status bar: round buttons over the photo, the name once pinned.
    static let bar: CGFloat = 56
    /// The chips that jump to each part, in the page and in the pinned bar.
    static let chipRow: CGFloat = 52
    /// The widest the page's column grows on tablets and in landscape; beyond it, it is centred.
    static let maxWidth: CGFloat = 720
}

/// One of the chips that jump to a part of the page.
struct ArtistChip: Identifiable, Equatable {
    let id: String
    let label: String
}

/// A round button on the photo, with its own dark scrim so it shows on a pale
/// picture as well as on a dark one.
struct ArtistOverlayButton: View {
    let icon: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.black.opacity(0.38)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

/// Follow / Following beside the name.
struct ArtistFollowPill: View {
    @Environment(\.palette) private var palette
    let following: Bool
    let action: () -> Void

    /// How wide the pill is drawn, worked out before it is, for the name beside it.
    static func width(following: Bool) -> CGFloat {
        let label = following ? String(localized: "Following") : String(localized: "Follow")
        let font = UIFont.systemFont(ofSize: UIFontMetrics(forTextStyle: .body).scaledValue(for: 14), weight: .semibold)
        let text = ceil((label as NSString).size(withAttributes: [.font: font]).width)
        return min(160, text + 13 + 4 + 28 + 2)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: following ? "checkmark" : "plus")
                    .font(.system(size: 13, weight: .bold))
                (following ? Text("Following") : Text("Follow"))
                    .font(.blaze(14, .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(following ? palette.accent : palette.onAccent)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .background(Capsule().fill(following ? palette.accent.opacity(0.16) : palette.accent))
            .overlay(Capsule().strokeBorder(palette.accent, lineWidth: following ? 1.5 : 0))
        }
        .buttonStyle(.plain)
    }
}

/// YouTube's counts come as one phrase ("1.34M subscribers", "595K monthly
/// audience", the number last in some languages): the number, and the words
/// around it. Without a digit, the whole phrase is the number.
func artistSplitCount(_ text: String) -> (number: String, words: String) {
    let words = text.trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init)
    guard let at = words.firstIndex(where: { $0.contains(where: \.isNumber) }) else {
        return (text.trimmingCharacters(in: .whitespaces), "")
    }
    let rest = words.enumerated().filter { $0.offset != at }.map(\.element)
    return (words[at], rest.joined(separator: " "))
}

/// "1.34M subscribers · 595K monthly audience", the numbers in bold. Missing parts are left out.
struct ArtistStatsLine: View {
    @Environment(\.palette) private var palette
    let subscribers: String?
    let monthly: String?

    var body: some View {
        let parts = [subscribers, monthly].compactMap { $0 }.filter { !$0.isEmpty }
        if !parts.isEmpty {
            parts.enumerated().reduce(Text(verbatim: "")) { line, pair in
                line + (pair.offset > 0 ? Text(verbatim: " · ") : Text(verbatim: "")) + styled(pair.element)
            }
            .font(.blaze(14))
            .foregroundStyle(palette.onSurfaceVariant)
            .lineLimit(2)
        }
    }

    private func styled(_ part: String) -> Text {
        let phrase = part.trimmingCharacters(in: .whitespaces)
        let number = artistSplitCount(phrase).number
        guard let range = phrase.range(of: number) else { return Text(verbatim: phrase) }
        return Text(verbatim: String(phrase[..<range.lowerBound]))
            + Text(verbatim: number).fontWeight(.semibold).foregroundColor(palette.onSurface)
            + Text(verbatim: String(phrase[range.upperBound...]))
    }
}

/// The Play pill's colours: the accent, sliding a little towards a deeper tone of it.
func artistPlayGradient(_ palette: Palette) -> LinearGradient {
    LinearGradient(colors: [palette.accent, palette.accent.tone(palette.dark ? 62 : 44, chroma: 0.95)],
                   startPoint: .leading, endPoint: .trailing)
}

/// The wide Play pill, then round Shuffle and Radio. Any of them may be missing.
struct ArtistActionRow: View {
    @Environment(\.palette) private var palette
    let onPlay: (() -> Void)?
    let onShuffle: (() -> Void)?
    let onRadio: (() -> Void)?

    var body: some View {
        if onPlay != nil || onShuffle != nil || onRadio != nil {
            HStack(spacing: 10) {
                if let onPlay {
                    Button(action: onPlay) {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 18, weight: .bold))
                            Text("Play")
                                .font(.blaze(16, .bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(palette.onAccent)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(artistPlayGradient(palette)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Spacer(minLength: 0)
                }
                if let onShuffle { ArtistRoundButton(icon: "shuffle", label: "Shuffle", action: onShuffle) }
                if let onRadio { ArtistRoundButton(icon: "dot.radiowaves.left.and.right", label: "Radio", action: onRadio) }
            }
        }
    }
}

struct ArtistRoundButton: View {
    @Environment(\.palette) private var palette
    let icon: String
    let label: LocalizedStringKey
    var size: CGFloat = 52
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(palette.onSurface)
                .frame(width: size, height: size)
                .background(Circle().fill(palette.surfaceHigh))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

/// The "You and <artist>" card: plays, time listened, place this year, and the song played most.
struct YouAndArtistCard: View {
    @Environment(\.palette) private var palette
    let artistName: String
    let you: YouAndArtist
    let onPlayFavourites: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "You and \(artistName)").uppercased())
                .font(.blaze(11, .bold))
                .tracking(1.2)
                .foregroundStyle(palette.accent)
                .lineLimit(1)
            HStack(alignment: .top, spacing: 20) {
                stat(you.plays.formatted(), you.plays == 1 ? Text("play") : Text("plays"))
                stat(ArtistListening.listened(you.seconds), Text("listened"))
                if let rank = you.yearRank {
                    stat("#" + rank.formatted(), Text("in your year"))
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 10)
            if let top = you.topSong {
                Rectangle().fill(palette.onSurface.opacity(0.12)).frame(height: 1)
                favouriteRow(top)
                    .padding(.top, 10)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(colors: [palette.surface.mixed(with: palette.accent, 0.20), palette.surface],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.onSurface.opacity(0.12), lineWidth: 1)
        )
    }

    /// The favourites button sits beside the song, or under it when the screen
    /// (or the text size) leaves no room for both on one line.
    @ViewBuilder private func favouriteRow(_ top: Track) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                song(top).frame(minWidth: 180)
                favouritesButton.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                song(top)
                favouritesButton
            }
        }
    }

    private func song(_ top: Track) -> some View {
        HStack(spacing: 10) {
            RemoteImage(url: top.thumbnailURL, size: 40) { palette.onSurface.opacity(0.08) }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text("Your most played")
                    .font(.blaze(12))
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineLimit(1)
                Text(verbatim: top.title)
                    .font(.blaze(14, .bold))
                    .foregroundStyle(palette.onSurface)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var favouritesButton: some View {
        if let onPlayFavourites {
            Button(action: onPlayFavourites) {
                Text("Play your favourites")
                    .font(.blaze(12, .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(palette.accent))
            }
            .buttonStyle(.plain)
        }
    }

    private func stat(_ value: String, _ label: Text) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: value)
                .font(.blaze(22, .bold))
                .foregroundStyle(palette.onSurface)
                .lineLimit(1)
            label
                .font(.blaze(11))
                .foregroundStyle(palette.onSurfaceVariant)
                .lineLimit(1)
        }
    }
}

/// The newest single or album: a bigger cover, its year, and a round play button.
struct LatestReleaseCard: View {
    @Environment(\.palette) private var palette
    let release: HomeItem
    let year: Int
    let onOpen: () -> Void
    let onPlay: (() -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    RemoteImage(url: release.thumbnailURL, size: 72) { palette.onSurface.opacity(0.08) }
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(String(localized: "Latest release").uppercased())
                            .font(.blaze(11, .bold))
                            .tracking(1)
                            .foregroundStyle(palette.accent)
                            .lineLimit(1)
                        Text(verbatim: release.title)
                            .font(.blaze(16, .bold))
                            .foregroundStyle(palette.onSurface)
                            .lineLimit(2)
                        Text(verbatim: String(year))
                            .font(.blaze(12))
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let onPlay {
                Button(action: onPlay) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(palette.surface)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(palette.onSurface))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Play"))
                .padding(.leading, 8)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(palette.surface))
    }
}

/// The chips that jump to each part of the page; they scroll sideways when they do not fit.
struct ArtistSectionChips: View {
    @Environment(\.palette) private var palette
    let chips: [ArtistChip]
    let selected: String?
    let onTap: (ArtistChip) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(chips) { chip in
                        let on = chip.id == selected
                        Button { onTap(chip) } label: {
                            Text(verbatim: chip.label)
                                .font(.blaze(14, on ? .semibold : .regular))
                                .foregroundStyle(on ? palette.scaffold : palette.onSurface)
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .frame(minHeight: 34)
                                .background(Capsule().fill(on ? palette.onSurface : palette.surfaceHigh))
                        }
                        .buttonStyle(.plain)
                        .id(chip.id)
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: ArtistMetrics.chipRow)
            // Keeps the highlighted chip in view as the page scrolls past each part.
            .onChange(of: selected) { _, now in
                guard let now else { return }
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(now, anchor: .center) }
            }
        }
    }
}

/// The two-way switch between Albums and Singles & EPs, each with its count.
struct DiscographySwitch: View {
    @Environment(\.palette) private var palette
    let labels: [String]
    let selected: Int
    let onSelect: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                    let on = index == selected
                    Button { onSelect(index) } label: {
                        Text(verbatim: label)
                            .font(.blaze(14, on ? .semibold : .regular))
                            .foregroundStyle(on ? palette.scaffold : palette.onSurfaceVariant)
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .frame(minHeight: 32)
                            .background(Capsule().fill(on ? palette.onSurface : Color.clear))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule().fill(palette.surfaceHigh))
            .padding(.horizontal, 16)
        }
    }
}

/// A section's heading: the title in the accent, Play all, and the arrow into all of it.
struct ArtistSectionTitle: View {
    @Environment(\.palette) private var palette
    let title: String
    var onPlayAll: (() -> Void)?
    var onSeeAll: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: title)
                .font(.blaze(22, .bold))
                .foregroundStyle(palette.accent)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onPlayAll {
                Button(action: onPlayAll) {
                    Text("Play all")
                        .font(.blaze(11, .medium))
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(palette.accent.opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            if onSeeAll != nil {
                Image(systemName: "arrow.right")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .accessibilityLabel(Text("See all"))
            }
        }
        .padding(12)
        .contentShape(Rectangle())
        .onTapGesture { onSeeAll?() }
    }
}

/// An album, single or playlist on the page: square cover, title and its line,
/// and for an album a play button on the cover that plays it at once.
struct ArtistGridCard: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var look = LookFeel.shared
    let item: HomeItem
    let onOpen: () -> Void
    var onPlay: (() -> Void)?

    var body: some View {
        let width = look.gridItemSize.cardWidth
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 2) {
                RemoteImage(url: item.thumbnailURL, size: width) { palette.onSurface.opacity(0.06) }
                    .frame(width: width, height: width)
                    .clipShape(RoundedRectangle(cornerRadius: item.isCircular ? width / 2 : 12, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        if let onPlay {
                            Button(action: onPlay) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(Color.black.opacity(0.5)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Play"))
                            .padding(8)
                        }
                    }
                    .padding(.bottom, 6)
                Text(verbatim: item.title)
                    .font(.blaze(14, .semibold))
                    .foregroundStyle(palette.onSurface)
                    .lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(verbatim: item.subtitle)
                        .font(.blaze(12))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .lineLimit(1)
                }
            }
            .frame(width: width, alignment: .leading)
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A music video as a wide 16:9 card: the picture with its length, the title, and who it is by.
struct ArtistVideoCard: View {
    @Environment(\.palette) private var palette
    let video: HomeItem
    let isActive: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomTrailing) {
                    RemoteImage(url: video.thumbnailURL, size: 220) { palette.surfaceHigh }
                        .frame(width: 220, height: 220 * 9 / 16)
                        .clipped()
                    if isActive {
                        Color.black.opacity(0.45)
                        Image(systemName: "play.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if video.duration > 0 {
                        Text(verbatim: artistTime(video.duration))
                            .font(.blaze(11))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.75)))
                            .padding(8)
                    }
                }
                .frame(width: 220, height: 220 * 9 / 16)
                .background(palette.surfaceHigh)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(verbatim: video.title)
                    .font(.blaze(14, .semibold))
                    .foregroundStyle(palette.onSurface)
                    .lineLimit(1)
                    .padding(.top, 6)
                    .padding(.horizontal, 2)
                Text(verbatim: video.subtitle)
                    .font(.blaze(12))
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineLimit(1)
                    .padding(.horizontal, 2)
            }
            .frame(width: 220, alignment: .leading)
            .padding(.bottom, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// "4:53", "1:02:10".
func artistTime(_ seconds: Double) -> String {
    let total = Int(seconds.rounded())
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// A similar artist: round picture, name, and a small Follow button under it.
struct SimilarArtistTile: View {
    @Environment(\.palette) private var palette
    let artist: HomeItem
    let following: Bool
    let onTap: () -> Void
    /// Nil when following needs an account and none is signed in.
    let onFollow: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onTap) {
                VStack(spacing: 0) {
                    RemoteImage(url: artist.thumbnailURL, size: 96, logo: false) { palette.surfaceHigh }
                        .frame(width: 96, height: 96)
                        .clipShape(Circle())
                    Text(verbatim: artist.title)
                        .font(.blaze(14, .semibold))
                        .foregroundStyle(palette.onSurface)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let onFollow {
                Button(action: onFollow) {
                    HStack(spacing: 3) {
                        Image(systemName: following ? "checkmark" : "plus")
                            .font(.system(size: 11, weight: .bold))
                        (following ? Text("Following") : Text("Follow"))
                            .font(.blaze(12))
                            .lineLimit(1)
                    }
                    .foregroundStyle(following ? palette.accent : palette.onSurfaceVariant)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .frame(minHeight: 28)
                    .background(Capsule().fill(following ? palette.accent.opacity(0.16) : Color.clear))
                    .overlay(Capsule().strokeBorder(following ? palette.accent : palette.onSurface.opacity(0.25),
                                                    lineWidth: 1))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .frame(width: 112)
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }
}

/// A number and what it counts, as a tile in the About card.
struct AboutStatTile: View {
    @Environment(\.palette) private var palette
    let text: String

    var body: some View {
        let split = artistSplitCount(text)
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: split.number)
                .font(.blaze(16, .bold))
                .foregroundStyle(palette.onSurface)
                .lineLimit(1)
            if !split.words.isEmpty {
                Text(verbatim: split.words)
                    .font(.blaze(11))
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.surfaceHigh))
    }
}

/// An artist's description, split from the "From Wikipedia …" credit YouTube adds at its end.
func artistSplitAttribution(_ text: String) -> (body: String, credit: String?) {
    guard let at = text.range(of: "From Wikipedia", options: .backwards) else { return (text, nil) }
    let body = text[..<at.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    return (body, String(text[at.lowerBound...]))
}

/// About, at the end of the page: the two counts as tiles, three lines of the text, and Show more.
struct ArtistAboutCard: View {
    @Environment(\.palette) private var palette
    let subscribers: String?
    let monthly: String?
    let text: String?
    let hasWikipediaCredit: Bool
    let onShowMore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("About")
                .font(.blaze(22, .bold))
                .foregroundStyle(palette.onSurface)
                .padding(.bottom, 8)
            if subscribers != nil || monthly != nil {
                HStack(spacing: 10) {
                    if let subscribers { AboutStatTile(text: subscribers) }
                    if let monthly { AboutStatTile(text: monthly) }
                }
                .padding(.bottom, 12)
            }
            if let text {
                Text(verbatim: text)
                    .font(.blaze(14))
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onShowMore) {
                    Text("Show more")
                        .font(.blaze(14, .semibold))
                        .foregroundStyle(palette.accent)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                if hasWikipediaCredit {
                    Text("From Wikipedia · CC BY-SA")
                        .font(.blaze(11))
                        .foregroundStyle(palette.onSurfaceVariant)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(palette.surface))
    }
}

/// Show more: the picture, the counts, the whole text, and where it comes from.
struct ArtistAboutSheet: View {
    @Environment(\.palette) private var palette
    let name: String
    let thumbnail: URL?
    let subscribers: String?
    let monthly: String?
    let text: String?
    let credit: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    if thumbnail != nil {
                        RemoteImage(url: thumbnail, size: 52, logo: false) { palette.surfaceHigh }
                            .frame(width: 52, height: 52)
                            .clipShape(Circle())
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("About \(name)")
                            .font(.blaze(22, .bold))
                            .foregroundStyle(palette.onSurface)
                            .lineLimit(2)
                        ArtistStatsLine(subscribers: subscribers, monthly: monthly)
                    }
                }
                if let text {
                    Text(verbatim: text)
                        .font(.blaze(14))
                        .lineSpacing(4)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .textSelection(.enabled)
                        .padding(.top, 14)
                }
                if let credit {
                    Text(verbatim: credit)
                        .font(.blaze(11))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .padding(.top, 12)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .background(palette.surface.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

/// A small rounded link under the About card: YouTube channel, Copy link, Share artist.
struct ArtistLinkChip: View {
    @Environment(\.palette) private var palette
    let icon: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(label)
                    .font(.blaze(14, .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.onSurface)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 36)
            .background(Capsule().fill(palette.surfaceHigh))
        }
        .buttonStyle(.plain)
    }
}
