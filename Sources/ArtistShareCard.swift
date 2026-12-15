import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The picture Share makes for an artist, as on Android (ArtistShareCard.kt):
/// their photo square across the top fading into near-black, their name as
/// large as fits on two lines, and with history your plays, time listened and
/// their place in your year under "You and <artist>", with the Blazify mark at
/// the foot. A fixed 1080 × 1350, the shape the Wrapped cards use, drawn off
/// the main thread.
enum ArtistShareCard {
    private static let width: CGFloat = 1080
    private static let height: CGFloat = 1350
    private static let background = UIColor(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0B / 255, alpha: 1)
    private static let blaze = UIColor(red: 1, green: 0xA7 / 255, blue: 0x26 / 255, alpha: 1)

    static func render(name: String, photo: URL?, you: YouAndArtist?) async -> UIImage? {
        var picture: UIImage?
        if let url = ThumbSize.url(photo, points: 1080 / UIScreen.main.scale),
           let data = await ArtFetch.data(from: url) {
            picture = UIImage(data: data)
        }
        let logo = UIImage(named: "blaze_logo")
        let stats: [(String, String)] = you.map { you in
            var list = [(you.plays.formatted(), you.plays == 1 ? String(localized: "play") : String(localized: "plays")),
                        (ArtistListening.listened(you.seconds), String(localized: "listened"))]
            if let rank = you.yearRank { list.append(("#" + rank.formatted(), String(localized: "in your year"))) }
            return list
        } ?? []
        let heading = String(localized: "You and \(name)").uppercased()
        let photoImage = picture
        return await Task.detached(priority: .userInitiated) {
            draw(name: name, photo: photoImage, logo: logo, stats: stats, heading: heading)
        }.value
    }

    /// A light, lively colour from the photo, as the app takes its colours from
    /// the artwork; Blaze amber when the photo gives none.
    private static func accent(of photo: UIImage?) -> UIColor {
        guard let average = photo?.averageColor else { return blaze }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        average.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        guard s > 0.08 else { return blaze }
        return UIColor(hue: h, saturation: min(max(s * 1.4, 0.45), 0.85), brightness: 0.92, alpha: 1)
    }

    private static func draw(name: String, photo: UIImage?, logo: UIImage?,
                             stats: [(String, String)], heading: String) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let accent = accent(of: photo)
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            let cg = context.cgContext
            background.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: width, height: height))

            // The photo, square across the top.
            if let photo, photo.size.width > 0, photo.size.height > 0 {
                let side = min(photo.size.width, photo.size.height)
                let scale = width / side
                let drawn = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
                cg.saveGState()
                cg.clip(to: CGRect(x: 0, y: 0, width: width, height: width))
                photo.draw(in: CGRect(x: (width - drawn.width) / 2, y: (width - drawn.height) / 2,
                                      width: drawn.width, height: drawn.height))
                cg.restoreGState()
            } else {
                accent.withAlphaComponent(0.35).setFill()
                cg.fill(CGRect(x: 0, y: 0, width: width, height: width))
            }
            // Fading into the dark below it.
            let colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.8).cgColor, background.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.6, 1]) {
                cg.saveGState()
                cg.clip(to: CGRect(x: 0, y: width * 0.45, width: width, height: height - width * 0.45))
                cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: width * 0.45),
                                      end: CGPoint(x: 0, y: width + 10), options: [.drawsAfterEndLocation])
                cg.restoreGState()
            }

            let margin: CGFloat = 72
            let column = width - margin * 2
            var bottom = height - 72

            // The Blazify mark at the foot.
            let logoSize: CGFloat = 72
            logo?.draw(in: CGRect(x: margin, y: bottom - logoSize, width: logoSize, height: logoSize))
            let brand: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 44, weight: .bold),
                                                         .foregroundColor: UIColor.white]
            let brandSize = ("Blazify" as NSString).size(withAttributes: brand)
            ("Blazify" as NSString).draw(at: CGPoint(x: margin + logoSize + 20, y: bottom - logoSize / 2 - brandSize.height / 2),
                                         withAttributes: brand)
            bottom -= logoSize + 56

            if !stats.isEmpty {
                // Your numbers, in columns.
                let value: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 76, weight: .bold),
                                                             .foregroundColor: UIColor.white]
                let label: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 32),
                                                             .foregroundColor: UIColor.white.withAlphaComponent(0.75)]
                let each = column / CGFloat(stats.count)
                for (index, stat) in stats.enumerated() {
                    let x = margin + each * CGFloat(index)
                    let labelBox = CGRect(x: x, y: bottom - 40, width: each - 24, height: 44)
                    let valueBox = CGRect(x: x, y: bottom - 40 - 92, width: each - 24, height: 92)
                    draw(stat.1, in: labelBox, attributes: label)
                    draw(stat.0, in: valueBox, attributes: value)
                }
                bottom -= 40 + 92 + 28
                var headingStyle: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 34, weight: .bold),
                                                                    .foregroundColor: accent]
                headingStyle[.kern] = 34 * 0.12
                draw(heading, in: CGRect(x: margin, y: bottom - 42, width: column, height: 46), attributes: headingStyle)
                bottom -= 56
            } else {
                // A thin accent line above the name instead.
                accent.setFill()
                UIBezierPath(roundedRect: CGRect(x: margin, y: bottom - 10, width: 120, height: 10), cornerRadius: 5).fill()
                bottom -= 40
            }

            // The name, as large as fits on two lines.
            var size: CGFloat = 120
            var nameRect = CGRect.zero
            var attributes: [NSAttributedString.Key: Any] = [:]
            while true {
                let font = UIFont.systemFont(ofSize: size, weight: .bold)
                attributes = [.font: font, .foregroundColor: UIColor.white]
                let needed = (name as NSString).boundingRect(with: CGSize(width: column, height: .greatestFiniteMagnitude),
                                                             options: [.usesLineFragmentOrigin],
                                                             attributes: attributes, context: nil)
                let fits = needed.height <= font.lineHeight * 2 + 1
                if fits || size <= 56 {
                    let shown = min(ceil(needed.height), ceil(font.lineHeight * 2))
                    nameRect = CGRect(x: margin, y: bottom - shown, width: column, height: shown)
                    break
                }
                size -= 8
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            attributes[.paragraphStyle] = paragraph
            (name as NSString).draw(with: nameRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                    attributes: attributes, context: nil)
        }
    }

    /// One line, cut with "…" when it does not fit.
    private static func draw(_ text: String, in rect: CGRect, attributes: [NSAttributedString.Key: Any]) {
        var style = attributes
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        style[.paragraphStyle] = paragraph
        (text as NSString).draw(with: rect, options: [.truncatesLastVisibleLine, .usesLineFragmentOrigin],
                                attributes: style, context: nil)
    }
}
