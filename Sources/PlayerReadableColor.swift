import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Everything drawn over the player's gradient is white: titles, buttons, lyrics. A pale
/// cover (white, yellow, sky blue) gave a top so light that white lyrics on it could not be
/// read, worst in light mode. Such a colour is darkened, keeping its hue, until white stands
/// out on it. The same rule as the Android player.
extension Color {
    /// The brightest a gradient may start for white text on it to keep about 3:1 contrast.
    private static let maxGradientLuminance = 0.3

    /// This colour, deepened if need be until white text reads on it.
    var keepingWhiteReadable: Color {
        let ui = UIColor(self)
        guard Self.luminance(ui) > Self.maxGradientLuminance else { return self }
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        guard ui.getHue(&h, saturation: &s, brightness: &v, alpha: &a) else { return self }
        var result = ui
        while Self.luminance(result) > Self.maxGradientLuminance && v > 0.05 {
            v *= 0.9
            result = UIColor(hue: h, saturation: s, brightness: v, alpha: a)
        }
        return Color(result)
    }

    /// Relative luminance, as Compose's `luminance()` measures it.
    private static func luminance(_ ui: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        func linear(_ c: CGFloat) -> Double {
            let x = min(max(Double(c), 0), 1)
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
}
