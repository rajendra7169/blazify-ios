import Foundation

// The year video's soundtrack must carry each song's samples through unchanged: no dropped or
// doubled samples. Run on Linux as Android's YearVideoAudioTest runs it.

var failed = false
func check(_ ok: Bool, _ what: String) {
    print(ok ? "  ok   \(what)" : "  FAIL \(what)")
    if !ok { failed = true }
}

func tone(_ rate: Int, _ seconds: Double, _ hz: Double = 1000) -> [Float] {
    let n = Int(Double(rate) * seconds)
    return (0..<(n * 2)).map { i in Float(0.5 * sin(2 * Double.pi * hz * Double(i / 2) / Double(rate))) }
}

do {
    let src = tone(48_000, 2)
    var out = [Float](repeating: 0, count: 48_000 * 2)
    YVMix.place(src, count: src.count / 2, rate: 48_000, from: 12_345.4, into: &out, frames: 48_000)
    check((0..<48_000).allSatisfy { out[$0 * 2] == src[(12_345 + $0) * 2] }, "the same rate is an exact copy")
}

do {
    let src = tone(44_100, 2)
    var out = [Float](repeating: 0, count: 48_000 * 2)
    YVMix.place(src, count: src.count / 2, rate: 44_100, from: 1_000, into: &out, frames: 48_000)
    var worst = 0.0
    for q in 0..<48_000 {
        let expected = 0.5 * sin(2 * Double.pi * 1000 * (1_000 + Double(q) * 44_100 / 48_000) / 44_100)
        worst = max(worst, abs(expected - Double(out[q * 2])))
    }
    // Under -60 dB of error against a full-scale tone.
    check(worst < 1e-3, "other rates come out as the same clean tone (worst error \(worst))")
}

check([-0.8, -0.3, 0, 0.5, 0.8].allSatisfy { YVMix.limit(Float($0)) == Float($0) }, "the limiter leaves normal levels alone")
check(YVMix.limit(3) <= 1 && YVMix.limit(-3) >= -1, "the limiter keeps peaks inside full scale")

print(failed ? "\nFailed." : "\nAll good.")
exit(failed ? 1 : 0)
