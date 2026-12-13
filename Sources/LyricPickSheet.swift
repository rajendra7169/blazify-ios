import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Pick lines in the lyrics, then share them as words or as a video. The video needs
/// lyrics that came with times; without them only the words are offered.
struct LyricPickSheet: View {
    let track: Track
    let lines: [LyricLine]
    /// Whether the lyrics really came with times: plain ones carry stand-in times past the
    /// song's end, which made a short silent clip that kept looping.
    let synced: Bool
    /// The song's length in seconds; 0 when unknown.
    let duration: Double
    /// Where the song is, so the line being sung starts picked.
    let position: Double
    /// Plain lyrics with their lines spread over the song.
    var estimated = false
    let onVideo: (LyricVideoRequest) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<Int> = []

    private var canVideo: Bool { synced && LyricClip.synced(lines) }

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    if !line.text.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button { toggle(i) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: picked.contains(i) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(picked.contains(i) ? Blaze.amber : .white.opacity(0.4))
                                Text(line.text)
                                    .font(.system(size: 17, weight: picked.contains(i) ? .bold : .medium))
                                    .foregroundStyle(.white.opacity(picked.contains(i) ? 1 : 0.75))
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.white.opacity(picked.contains(i) ? 0.08 : 0.03))
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Blaze.scaffold.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) { actions }
            .navigationTitle("Pick lines")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.tint(.white)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if let now = lines.lastIndex(where: { $0.time <= position && LyricClip.usable($0) }) {
                picked = [now]
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            LyricVideoPill(title: String(localized: "Share"), primary: !canVideo) { shareText() }
            if canVideo {
                LyricVideoPill(title: String(localized: "Share as video"), primary: true) { shareVideo() }
            }
        }
        .disabled(picked.isEmpty)
        .opacity(picked.isEmpty ? 0.4 : 1)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Blaze.scaffold)
    }

    private func toggle(_ i: Int) {
        if picked.contains(i) { picked.remove(i) } else { picked.insert(i) }
    }

    private func shareText() {
        let text = picked.sorted().map { lines[$0].text }.joined(separator: "\n")
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let body = "\"\(text)\"\n\n\(track.title) — \(track.artist)\nhttps://music.youtube.com/watch?v=\(track.videoId)"
        LyricShare.present([body])
    }

    private func shareVideo() {
        let request = LyricVideoRequest(videoId: track.videoId, title: track.title, artist: track.artist,
                                        artURL: track.artURL(size: 800), duration: duration,
                                        lines: lines, selected: picked.sorted(), estimated: estimated)
        dismiss()
        onVideo(request)
    }
}
