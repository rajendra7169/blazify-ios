import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Hide video songs, applied to a mix.
///
/// A music video's mix is all music videos (Bohemian Rhapsody's has not one
/// song in it), so hiding videos left nothing after the song that was tapped:
/// Next did nothing and the music stopped at its end. When hiding them would
/// empty the mix, the videos play as songs instead. Hide explicit still
/// applies either way. The same rule as the Android app.
extension ContentPrefs {
    /// `allows`, leaving out the Hide-video-songs check, which a mix applies
    /// to the whole list at once (`withoutVideosUnlessOnly`).
    static func allowsExceptVideo(_ track: Track) -> Bool {
        let d = UserDefaults.standard
        if d.bool(forKey: "hideExplicit"), track.isExplicit { return false }
        return true
    }

    /// Hide video songs on a whole mix: off, or the mix would be empty, and it
    /// is left as it is.
    static func withoutVideosUnlessOnly(_ tracks: [Track]) -> [Track] {
        guard UserDefaults.standard.bool(forKey: "hideVideoSongs") else { return tracks }
        let songs = tracks.filter { !$0.isVideo }
        if songs.isEmpty, !tracks.isEmpty {
            VideoArtLog.note("mix: all \(tracks.count) are videos, playing them as songs")
            return tracks
        }
        return songs
    }
}
