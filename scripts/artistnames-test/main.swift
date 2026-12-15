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

// Signed in, an artist's Videos cards read "Played • Arijit Singh" or "4 min 53 sec • Ankit Tiwari".
let played = [ArtistNames.Run(text: "Played", isChannel: false), ArtistNames.Run(text: " • ", isChannel: false),
              ArtistNames.Run(text: "Arijit Singh", isChannel: true)]
check(ArtistNames.cardMaker(played) == "Arijit Singh", "Played • Arijit Singh names Arijit Singh")
let length = [ArtistNames.Run(text: "4 min 53 sec", isChannel: false), ArtistNames.Run(text: " • ", isChannel: false),
              ArtistNames.Run(text: "Ankit Tiwari", isChannel: false)]
check(ArtistNames.cardMaker(length) == "Ankit Tiwari", "an unlinked name after the length still counts")
check(ArtistNames.cardMaker([ArtistNames.Run(text: "Played", isChannel: false)]) == nil, "Played alone names nobody")
check(ArtistNames.spelledLengthSeconds("4 min 53 sec") == 293, "4 min 53 sec is 293 s")
check(ArtistNames.spelledLengthSeconds("1 hr 2 min") == 3720, "1 hr 2 min is 3720 s")
check(ArtistNames.spelledLengthSeconds("Ankit Tiwari") == nil, "a name is no length")

print(failed == 0 ? "artist names: all passed" : "artist names: \(failed) failed")
exit(failed == 0 ? 0 : 1)
