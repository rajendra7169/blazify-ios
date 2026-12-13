import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// A song whose saved copy is damaged.
///
/// A copy kept in the song cache can be cut short or damaged. The phone's
/// player then cannot read it as audio, and every later play read the same
/// broken copy and failed the same way, though the song itself was fine. The
/// copy is thrown away and the song fetched fresh once; a song that fails
/// again goes the usual way. The same rule as the Android app.
enum DamagedCopy {
    /// Songs given a fresh fetch after a damaged copy, so a song that is
    /// truly broken is tried once only.
    static var retried = Set<String>()
}

extension Player {
    /// Called when the audio at `url` failed: if it was the song cache's copy
    /// of the song playing, and this song has not had its fresh fetch yet, the
    /// copy goes. The caller then fetches the song afresh (`reopen`).
    /// `error` is what the phone's player said, so the log says what the fresh
    /// fetch was after.
    func dropDamagedCopy(at url: URL, error: NSError? = nil) {
        guard url.isFileURL, let id = current?.videoId, !id.isEmpty,
              let kept = AudioCache.shared.cachedURL(for: id),
              kept.standardizedFileURL.path == url.standardizedFileURL.path,
              DamagedCopy.retried.insert(id).inserted else { return }
        let why = error.map { "\($0.domain) \($0.code)" } ?? "unreadable audio"
        VideoArtLog.note("damaged copy of \(id) (\(why)): thrown away, fetching it fresh after a damaged copy")
        AudioCache.shared.remove(id)
    }
}
