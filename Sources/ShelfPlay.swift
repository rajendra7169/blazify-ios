import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// What a tap on one song from a Home shelf or a mood page plays.
///
/// With Start a radio on (the default), it is that song's own radio, the same
/// queue a tap in Search gives, so what follows matches its language and mood.
/// A shelf is a personal mix of everything the listener plays (a Hindi song
/// followed by English ones), and queueing the shelf carried that mix on
/// behind the song; a shelf of one song came back with nothing after it.
///
/// With the radio off, the shelf itself still plays from the song tapped, so
/// there is something to move on to.
extension Player {
    func playFromShelf(_ item: HomeItem, within row: [HomeItem]) {
        guard let vid = item.videoId, !vid.isEmpty else { return }
        let prefs = PlaybackPrefs.shared
        if prefs.autoplay, prefs.autoRadioQueue, !LocalMusic.isLocal(vid) {
            playWithRadio(item.asTrack)
            return
        }
        let songs = row.filter { $0.browseId == nil && !($0.videoId ?? "").isEmpty }
        guard let start = songs.firstIndex(where: { $0.videoId == vid }) else {
            playWithRadio(item.asTrack)
            return
        }
        play(songs.map(\.asTrack), startAt: start)
    }

    /// What a tap on one song plays in a list of the listener's own mixed
    /// taste — History, Speed dial, Stats, the rails of Yours.
    ///
    /// Those lists hold everything somebody plays, so playing on through them
    /// put a Nepali sad song, a bhajan and an instrumental behind a Hindi film
    /// song. Like a Home shelf, the song plays with its own radio behind it;
    /// with Start a radio off, the list still plays on from the song.
    ///
    /// Lists somebody put in order — their own playlists, Liked, Downloads, an
    /// album, a playlist from YouTube — keep playing as the list.
    func playFromList(_ track: Track, within list: [Track]) {
        let prefs = PlaybackPrefs.shared
        let id = track.videoId
        if prefs.autoplay, prefs.autoRadioQueue, !id.isEmpty, !LocalMusic.isLocal(id) {
            playWithRadio(track)
            return
        }
        guard let start = list.firstIndex(where: { $0.videoId == id }) else {
            play([track], startAt: 0)
            return
        }
        play(list, startAt: start)
    }
}
