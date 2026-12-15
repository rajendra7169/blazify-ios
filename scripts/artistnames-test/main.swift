import Foundation

// ArtistNames against the cases the Android app's tests hold.
var failed = 0
func check(_ ok: Bool, _ what: String) {
    if !ok { failed += 1; print("FAIL: \(what)") }
}

for label in ["4 min 53 sec", "1 hr 2 min", "53 sec", "Played", "1.2B views", "12M plays", "played"] {
    check(ArtistNames.isRowLabel(label), "\(label) is a row label")
}
for name in ["5 Seconds of Summer", "50 Cent", "2 Chainz", "Arijit Singh", "10 Years", "Suzi Q"] {
    check(!ArtistNames.isRowLabel(name), "\(name) is an artist")
}

print(failed == 0 ? "artist names: all passed" : "artist names: \(failed) failed")
exit(failed == 0 ? 0 : 1)
