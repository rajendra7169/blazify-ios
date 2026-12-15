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

    /// A length spelled out, "Played", or a count of plays or views: never an
    /// artist. "50 Cent" and "5 Seconds of Summer" are.
    static func isRowLabel(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.caseInsensitiveCompare("Played") == .orderedSame
            || matches(spelledLength, trimmed)
            || matches(playOrViewCount, trimmed)
    }
}
