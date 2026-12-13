import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Previous while offline. The song before may not be saved on the phone;
/// loading it fails, and a failed song skips forward, onto the song just
/// left, so Previous seemed to do nothing. With no connection, Previous goes
/// to the nearest saved song further back instead (downloaded, kept whole in
/// the song cache, or one of the listener's own files). If nothing further
/// back is saved, it goes back one as before.
extension Player {
    /// Where Previous should land, or nil to go back one as usual.
    func offlinePreviousIndex() -> Int? {
        guard !Reachability.shared.isOnline, index > 0 else { return nil }
        let onPhone = OfflineKinds()
        var at = index - 1
        while at >= 0 {
            let id = queue[at].videoId
            if !id.isEmpty, onPhone.allows(videoId: id) {
                if at != index - 1 {
                    VideoArtLog.note("no connection: going back to \(id), which is on the phone")
                }
                return at
            }
            at -= 1
        }
        return nil
    }
}
