import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// One song the listener left before half a minute was up.
struct SkipEntry: Codable, Equatable {
    let songId: String
    var artistIds: [String] = []
    /// When, in milliseconds since 1970.
    let at: Int64
    /// How far into the song the listener was, in milliseconds.
    let playedMs: Int64
    /// Where the song sat in the queue.
    let queueIndex: Int
    /// The song the queue's radio started from, when known.
    var seedId: String?
}

/// The last 500 skips, kept in a small file of their own so a later version can
/// steer the queue away from what the listener keeps skipping. Nothing reads it
/// yet. The same log, in the same shape, as the Android app's.
final class SkipLog {
    static let shared = SkipLog()

    /// Played less than this before moving on to another song, a song counts as skipped.
    static let skipBefore: Double = 30
    static let cap = 500

    private let queue = DispatchQueue(label: "blazify.skiplog", qos: .utility)
    private let file: URL? = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent("queue_skips.json")

    func read() -> [SkipEntry] {
        queue.sync { load() }
    }

    func record(_ entry: SkipEntry) {
        queue.async { [self] in
            guard let file else { return }
            let all = Self.appendCapped(load(), entry, cap: Self.cap)
            guard let data = try? JSONEncoder().encode(all) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            // Written whole and swapped in, so a kill mid-write can't leave half a list.
            try? data.write(to: file, options: .atomic)
        }
    }

    private func load() -> [SkipEntry] {
        guard let file, let data = try? Data(contentsOf: file),
              let list = try? JSONDecoder().decode([SkipEntry].self, from: data) else { return [] }
        return list
    }

    static func appendCapped(_ list: [SkipEntry], _ entry: SkipEntry, cap: Int) -> [SkipEntry] {
        Array((list + [entry]).suffix(max(cap, 1)))
    }
}
