import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The soundtrack's two small sums, kept apart from AVFoundation so they can be run and tested
/// on a machine with no Xcode (scripts/yearvideo-audio-test).
enum YVMix {
    static let rate = 48_000

    /// Writes `frames` stereo frames at 48 kHz into `out`, reading `src` (stereo, `count` frames at
    /// `rate`) from source frame `from` on. Same rate: a straight copy from the nearest frame.
    /// Other rates: Catmull-Rom interpolation, smooth enough not to add the grit that repeating
    /// samples does.
    static func place(_ src: [Float], count: Int, rate: Int, from: Double, into out: inout [Float], frames: Int) {
        func at(_ i: Int, _ c: Int) -> Float { i >= 0 && i < count ? src[i * 2 + c] : 0 }
        if rate == Self.rate {
            let o = Int(from.rounded())
            for q in 0..<frames {
                out[q * 2] = at(o + q, 0)
                out[q * 2 + 1] = at(o + q, 1)
            }
            return
        }
        let step = Double(rate) / Double(Self.rate)
        for q in 0..<frames {
            let p = from + Double(q) * step
            let i = Int(p.rounded(.down))
            let t = Float(p - Double(i))
            for c in 0...1 {
                let p0 = at(i - 1, c)
                let p1 = at(i, c)
                let p2 = at(i + 1, c)
                let p3 = at(i + 2, c)
                let a = 2 * p1 + (p2 - p0) * t
                let b = (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                let d = (3 * p1 - p0 - 3 * p2 + p3) * t * t * t
                out[q * 2 + c] = 0.5 * (a + b + d)
            }
        }
    }

    /// Leaves everything below 0.8 untouched and rounds off only the peaks above it.
    static func limit(_ x: Float) -> Float {
        let a = abs(x)
        if a <= 0.8 { return x }
        return (x < 0 ? -1 : 1) * (0.8 + 0.2 * tanh((a - 0.8) / 0.2))
    }
}
