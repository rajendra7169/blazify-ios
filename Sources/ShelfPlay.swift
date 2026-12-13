import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// What a tap on one song from a Home shelf plays.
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
}
