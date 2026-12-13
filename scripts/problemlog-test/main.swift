import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The log that goes out with a problem report must never carry links, tokens or addresses.

var failed = 0
func check(_ ok: Bool, _ name: String, _ detail: String = "") {
    if ok { print("ok   \(name)") } else { failed += 1; print("FAIL \(name) \(detail)") }
}

let stream = ProblemLog.scrub("Opening https://rr3---sn-abc.googlevideo.com/videoplayback?ip=27.34.1.2&sig=XYZ for song abc")
check(stream == "Opening <link> for song abc", "stream links are cut out", stream)

let mixed = ProblemLog.scrub("visitor CgtBQkNERUZHSElKSyiA0YGqBjIKCgJOUBIEGgAgYw%3D%3D user someone@example.com")
check(!mixed.contains("example.com"), "emails are cut out", mixed)
check(!mixed.contains("CgtBQkNERUZHSElKSyiA0YGqBjIKCgJOUBIEGgAgYw"), "tokens are cut out", mixed)
check(mixed.contains("<email>") && mixed.contains("<token>"), "cuts are marked", mixed)

let plain = "Player error occurred for dQw4w9WgXcQ: errorCode=2004, message=Source error"
check(ProblemLog.scrub(plain) == plain, "ordinary lines stay readable")
check(ProblemLog.scrub("a\nb") == "a b", "one line per entry")

print(failed == 0 ? "all passed" : "\(failed) failed")
exit(failed == 0 ? 0 : 1)
