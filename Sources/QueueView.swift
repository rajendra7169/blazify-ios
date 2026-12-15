import SwiftUI

/// The play queue: every track with the now-playing row highlighted; tap to jump.
struct QueueView: View {
    @Environment(\.palette) private var palette
    @ObservedObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var auth = Auth.shared

    /// The song just swiped out, and where it was, while its Undo is offered.
    @State private var removed: (track: Track, position: Int)?
    @State private var undoTimer: Task<Void, Never>?

    @State private var showSave = false
    @State private var playlistName = ""
    @State private var saving = false
    @State private var notice: String?

    /// "50 songs · 2:46:33", as the Android queue heads itself.
    private var summary: String {
        let count = player.queue.count
        let songs = songCountText(count)
        // Songs queued from a grid or a shelf (Speed dial's among them) often come
        // without a length, and the total left them out, or showed nothing at all.
        // A song without one counts with the length kept for it on the phone.
        let unknown = player.queue.filter { $0.duration <= 0 }
        var kept: [String: Double] = [:]
        if !unknown.isEmpty {
            let wanted = Set(unknown.map(\.videoId))
            for track in PlayHistory.tracks + player.favoriteTracks
                where track.duration > 0 && wanted.contains(track.videoId) && kept[track.videoId] == nil {
                kept[track.videoId] = track.duration
            }
        }
        let total = player.queue.reduce(0.0) { sum, track in
            if track.duration > 0 { return sum + track.duration }
            return sum + (Downloads.shared.duration(for: track.videoId)
                ?? AudioCache.shared.duration(for: track.videoId)
                ?? kept[track.videoId] ?? 0)
        }
        guard total > 0 else { return songs }
        return songs + " · " + timeString(total)
    }

    /// "Artist • 3:21", the way the Android queue writes it.
    private func subtitle(for track: Track) -> String {
        let length = track.duration > 0 ? timeString(track.duration) : ""
        return [track.artist, length].filter { !$0.isEmpty }.joined(separator: " • ")
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { rows in
            List {
                Section {
                    EmptyView()
                } header: {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Playing next")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundStyle(palette.onSurface)
                            Text(summary)
                                .font(.blaze(13))
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        Spacer(minLength: 0)
                    }
                    .textCase(nil)
                    .padding(.bottom, 8)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 0, trailing: 16))
                }

                ForEach(Array(player.queue.enumerated()), id: \.element.id) { pair in
                    let active = pair.offset == player.index
                    HStack(spacing: 0) {
                        Button {
                            player.jump(to: pair.offset)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                RemoteImage(url: pair.element.artURL(size: 160), size: 52) {
                                    palette.onSurface.opacity(0.10)
                                }
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay {
                                    if active {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(.black.opacity(0.45))
                                            .overlay {
                                                if player.isPlaying {
                                                    PlayingBars()
                                                } else {
                                                    Image(systemName: "play.fill")
                                                        .font(.system(size: 16, weight: .bold))
                                                        .foregroundStyle(.white)
                                                }
                                            }
                                    }
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pair.element.title)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(palette.onSurface)
                                        .lineLimit(1)
                                    Text(subtitle(for: pair.element))
                                        .font(.system(size: 13))
                                        .foregroundStyle(palette.onSurfaceVariant)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        QueueRowMenu(track: pair.element, player: player,
                                     position: pair.offset)
                    }
                    // Edge to edge. Inset by eight points it read as a card
                    // that had come loose from the list rather than as the row
                    // being played.
                    .listRowBackground(active ? palette.onSurface.opacity(0.10) : nil)
                    .listRowSeparator(.hidden)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            remove(pair.element, at: pair.offset)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                    // Swipe the other way and the song comes up next, instead of
                    // being dragged by hand past everything in between.
                    .swipeActions(edge: .leading) {
                        Button {
                            player.moveToPlayNext(from: pair.offset)
                        } label: {
                            Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                        }
                        .tint(Blaze.amber)
                    }
                }
                // No lock and no edit mode: hold a row and drag it anywhere, as on Android, while
                // both swipes keep working. iOS turns swipes off entirely in edit mode.
                .onMove { from, to in player.moveInQueue(from: from, to: to) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(palette.scaffold.ignoresSafeArea())
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Only offered when there's an account to save it to — a
                // playlist is created server-side, not on the phone.
                if auth.isLoggedIn, !player.queue.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { playlistName = ""; showSave = true } label: {
                            if saving {
                                BlazeLoader(size: 26)
                            } else {
                                Image(systemName: "text.badge.plus")
                            }
                        }
                        .tint(palette.accent)
                        .disabled(saving)
                        .accessibilityLabel("Save queue as a playlist")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.tint(palette.accent)
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomKeys
            }
            .overlay(alignment: .bottom) {
                if let removed {
                    undoBar(for: removed.track)
                } else if let notice {
                    Text(notice)
                        .font(.blaze(13, .semibold))
                        .foregroundStyle(palette.onSurface)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(palette.surfaceHigh)
                        .clipShape(Capsule())
                        .padding(.bottom, 28)
                        .transition(.opacity)
                }
            }
            .alert("Save queue as a playlist", isPresented: $showSave) {
                TextField("Name", text: $playlistName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { save() }
            } message: {
                Text("Creates a new playlist on your account with everything in the queue.")
            }
            // Opening the queue lands on the song being played rather than at
            // the top of a list it is forty rows down in — and if it changes
            // while the queue is open, the list follows it.
            .onAppear { jump(using: rows, animated: false) }
            .onChange(of: player.index) { jump(using: rows, animated: true) }
            }
        }
    }

    /// Put whatever is playing in the middle of the screen.
    private func jump(using rows: ScrollViewProxy, animated: Bool) {
        guard player.queue.indices.contains(player.index) else { return }
        let id = player.queue[player.index].id
        // A beat after appearing: scrolling a list that has not finished laying
        // itself out lands somewhere near, not on, the row asked for.
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0 : 0.05)) {
            if animated {
                withAnimation(.easeInOut(duration: 0.25)) { rows.scrollTo(id, anchor: .center) }
            } else {
                rows.scrollTo(id, anchor: .center)
            }
        }
    }

    /// Takes a song out of the queue and offers it back for ten seconds: long enough to notice
    /// the swipe went too far and reach for Undo.
    private func remove(_ track: Track, at position: Int) {
        player.removeFromQueue(at: position)
        withAnimation(.easeOut(duration: 0.2)) { removed = (track, position) }
        undoTimer?.cancel()
        undoTimer = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) { removed = nil }
        }
    }

    private func undoBar(for track: Track) -> some View {
        HStack(spacing: 12) {
            Text("Removed \(track.title) from the queue")
                .font(.blaze(13, .semibold))
                .foregroundStyle(palette.onSurface)
                .lineLimit(1)
            Button {
                undoTimer?.cancel()
                if let removed { player.restoreToQueue(removed.track, at: removed.position) }
                withAnimation(.easeIn(duration: 0.2)) { removed = nil }
            } label: {
                Text("Undo")
                    .font(.blaze(13, .bold))
                    .foregroundStyle(Blaze.amber)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(palette.surfaceHigh)
        .clipShape(Capsule())
        .padding(.horizontal, 16)
        .padding(.bottom, 28)
        .transition(.opacity)
    }

    /// Shuffle · Close · Repeat, over a fade into the page — the row the Android
    /// queue ends with.
    private var bottomKeys: some View {
        VStack(spacing: 0) {
            // The list disappears into this before it reaches the keys.
            LinearGradient(
                colors: [palette.scaffold.opacity(0), palette.scaffold],
                startPoint: .top, endPoint: .bottom,
            )
            .frame(height: 26)
            .allowsHitTesting(false)

            HStack(spacing: 0) {
                key(player.isShuffled ? "shuffle.circle.fill" : "shuffle", "Shuffle",
                    on: player.isShuffled) { player.toggleShuffle() }
                key("chevron.down", "Close", on: false) { dismiss() }
                key(player.repeatMode == .one ? "repeat.1" : "repeat", "Repeat",
                    on: player.repeatMode != .off) { player.cycleRepeat() }
            }
            .padding(.top, 6)
            .padding(.bottom, 8)
            // Solid, and nothing clever about it. The gradient that used to run
            // the whole height of this bar was told to ignore the safe area,
            // which stretches its frame below the home indicator and rescales
            // every stop with it — so the part that was meant to be solid ended
            // up off the bottom of the screen, and the keys sat in what was
            // still the fade. The page behind already paints to both edges, so
            // reaching past the safe area was never this view's job.
            .background(palette.scaffold)
        }
    }

    private func key(_ icon: String, _ title: String, on: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 19))
                Text(title).font(.system(size: 11)).lineLimit(1)
            }
            .foregroundStyle(on ? palette.accent : palette.onSurface.opacity(0.85))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    /// Songs on this phone have no video id on YouTube, so they can't go into a
    /// playlist that lives on the account — everything else does.
    private func save() {
        let name = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let ids = player.queue.map(\.videoId).filter { !LocalMusic.isLocal($0) }
        guard !name.isEmpty, !ids.isEmpty else { return }
        saving = true
        Task {
            guard let playlistId = await YouTube.createPlaylist(title: name) else {
                await MainActor.run {
                    saving = false
                    show(String(localized: "Couldn't create the playlist"))
                }
                return
            }
            let done = await YouTube.addToPlaylist(playlistId: playlistId, videoIds: ids)
            await MainActor.run {
                saving = false
                // The playlist exists either way — say so rather than implying
                // nothing happened.
                show(done == 0
                     ? String(localized: "Created \(name), but no songs could be added")
                     : String(localized: "Saved \(done) songs to \(name)"))
            }
        }
    }

    private func show(_ text: String) {
        withAnimation { notice = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            withAnimation { notice = nil }
        }
    }
}


/// The queue row's ⋮: the shared song actions plus the two that only make sense
/// here — play it next, or take it out.
private struct QueueRowMenu: View {
    @Environment(\.palette) private var palette
    let track: Track
    @ObservedObject var player: Player
    let position: Int

    @State private var playlistTrack: Track?

    var body: some View {
        Menu {
            Button {
                player.removeFromQueue(at: position)
                player.playNext(track)
            } label: {
                Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Button {
                player.setFavorite(track, liked: !player.favorites.contains(track.videoId))
            } label: {
                Label(player.favorites.contains(track.videoId)
                      ? "Remove from favourites" : "Add to favourites",
                      systemImage: player.favorites.contains(track.videoId) ? "heart.slash" : "heart")
            }
            Button { playlistTrack = track } label: {
                Label("Add to playlist", systemImage: "plus.circle")
            }
            if Downloads.shared.state(track.videoId) == .downloading {
                // Stops it where it is; a half-arrived song is not kept.
                Button { Downloads.shared.cancel(track.videoId) } label: {
                    Label("Stop downloading", systemImage: "xmark.circle")
                }
            } else {
                Button { Downloads.shared.download(track) } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                }
            }
            Divider()
            Button(role: .destructive) {
                player.removeFromQueue(at: position)
            } label: {
                Label("Remove from queue", systemImage: "minus.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.blaze(15))
                .foregroundStyle(palette.onSurfaceVariant)
                .frame(width: 34, height: 44)
                .contentShape(Rectangle())
        }
        .sheet(item: $playlistTrack) { AddToPlaylistSheet(track: $0) }
    }
}
