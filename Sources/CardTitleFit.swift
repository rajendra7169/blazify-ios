import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The size a playlist card's title is drawn at. The title keeps to the left two thirds of the
/// card so the artwork shows, and a single long word there would break in the middle; so the
/// size steps down from 14 until every word fits whole, and nil means not even 11 does, when
/// the title should take the card's full width at 11.
enum CardTitleFit {
    static let sizes: [CGFloat] = [14, 13, 12, 11]

    static func size(for title: String, room: CGFloat) -> CGFloat? {
        let words = title.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)
        return sizes.first { size in
            let font = UIFont.systemFont(ofSize: size, weight: .semibold)
            return words.allSatisfy { word in
                (word as NSString).size(withAttributes: [.font: font]).width <= room
            }
        }
    }
}
