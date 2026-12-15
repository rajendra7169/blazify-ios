import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// What stands where a row's artist usually is, and is not an artist.
///
/// Signed in, YouTube can start a music video's line with its length spelled
/// out ("4 min 53 sec") or with "Played", where the artists usually are. Read
/// as the artist, that showed under the video and was saved with it, so the
/// song's history, Stats and lyrics search all had "Played" as its singer. The
/// same rules as the Android app.
enum ArtistNames {
    private static let spelledLength = try! NSRegularExpression(
        pattern: #"^(\d+\s*(hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s)\.?[\s,]*)+$"#,
        options: [.caseInsensitive])
    private static let playOrViewCount = try! NSRegularExpression(
        pattern: #"^[\d.,]+\s*[KMB]?\s+(views?|plays?)$"#,
        options: [.caseInsensitive])

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// One piece of a card's second line, and whether it links to a channel.
    struct Run {
        let text: String
        let isChannel: Bool
    }

    /// The seconds in a length spelled out ("4 min 53 sec", "1 hr 2 min"), or
    /// nil for anything else.
    static func spelledLengthSeconds(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard matches(spelledLength, trimmed) else { return nil }
        let part = try! NSRegularExpression(pattern: #"(\d+)\s*([a-z]+)"#, options: [.caseInsensitive])
        var total = 0
        for match in part.matches(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) {
            guard let number = Range(match.range(at: 1), in: trimmed).flatMap({ Int(trimmed[$0]) }),
                  let unit = Range(match.range(at: 2), in: trimmed).map({ trimmed[$0].lowercased() }),
                  let first = unit.first else { continue }
            total += number * (first == "h" ? 3600 : first == "m" ? 60 : 1)
        }
        return total
    }

    /// Who a card's second line names, signed in, where YouTube can put
    /// "Played" or the length first ("Played • Arijit Singh", "4 min 53 sec •
    /// Ankit Tiwari"): the first name linking to a channel, else the first piece
    /// that is neither a separator nor one of those words.
    static func cardMaker(_ runs: [Run]) -> String? {
        if let linked = runs.first(where: \.isChannel) {
            let name = linked.text.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { return name }
        }
        return runs.lazy
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && $0 != "•" && !isRowLabel($0) }
    }

    /// A length spelled out, "Played", or a count of plays or views: never an
    /// artist. "50 Cent" and "5 Seconds of Summer" are.
    static func isRowLabel(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.caseInsensitiveCompare("Played") == .orderedSame
            || matches(spelledLength, trimmed)
            || matches(playOrViewCount, trimmed)
    }
}
