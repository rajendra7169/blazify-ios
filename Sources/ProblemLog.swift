import Foundation

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// What the app has been doing lately, kept on the phone so a problem report can carry it.
///
/// Most people who report a problem cannot say more than "no sound", and they should not have
/// to. This keeps the recent part of what the app did (plays and pauses, headphones and
/// speakers coming and going, calls taking the sound, network changes, errors) so a report sent
/// with an empty message still says what happened.
///
/// The lines survive a restart (a crash, iOS closing the app in the background) in a small file,
/// and they stay on the phone: nothing is sent unless the person sends a report. Links, long
/// tokens and email addresses are cut out of every line before it is kept.
enum ProblemLog {
    private static let keep = 400
    private static let longest = 400
    private static let fileName = "problem-log.txt"

    private static var lines: [String] = []
    private static var saveQueued = false
    private static var installed = false
    private static let lock = NSLock()
    private static let writer = DispatchQueue(label: "com.blazify.problemlog", qos: .utility)
    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// Loads what was kept before this start and begins keeping lines. Call once, early.
    static func install() {
        lock.lock()
        if installed { lock.unlock(); return }
        installed = true
        if let url = fileURL(),
           let saved = try? String(contentsOf: url, encoding: .utf8) {
            let old = saved.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            lines = Array(old.suffix(keep)) + lines
            if lines.count > keep { lines.removeFirst(lines.count - keep) }
        }
        lock.unlock()
        note("App", "started")
    }

    /// Something worth knowing when a problem comes in: what the player did, and why.
    static func note(_ area: String, _ message: String, error: Bool = false) {
        let stamp: String
        lock.lock()
        stamp = clock.string(from: Date())
        lock.unlock()
        let level = error ? "E" : "I"
        let line = String("\(stamp) \(level) \(area): \(scrub(message))".prefix(longest))
        lock.lock()
        lines.append(line)
        if lines.count > keep { lines.removeFirst(lines.count - keep) }
        lock.unlock()
        save(after: error ? 0 : 5)
        #if DEBUG
        print("[Problem] \(area): \(message)")
        #endif
    }

    private static func save(after seconds: Double) {
        lock.lock()
        if saveQueued { lock.unlock(); return }
        saveQueued = true
        lock.unlock()
        writer.asyncAfter(deadline: .now() + seconds) {
            lock.lock()
            saveQueued = false
            let text = lines.joined(separator: "\n")
            lock.unlock()
            guard let url = fileURL() else { return }
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// The kept lines as one text, oldest first; the newest are kept when it has to be cut.
    static func text(maxChars: Int) -> String {
        lock.lock()
        let all = lines
        lock.unlock()
        var out: [String] = []
        var size = 0
        for line in all.reversed() {
            if size + line.count + 1 > maxChars { break }
            out.append(line)
            size += line.count + 1
        }
        return out.isEmpty ? "Nothing recorded yet." : out.reversed().joined(separator: "\n")
    }

    /// No links (stream links carry the person's address), no tokens, no email addresses.
    static func scrub(_ s: String) -> String {
        var out = s
        out = replace(link, in: out, with: "<link>")
        out = replace(email, in: out, with: "<email>")
        out = replace(token, in: out, with: "<token>")
        return out.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
    }

    private static let link = try? NSRegularExpression(pattern: #"\b(?:https?|file|content)://\S+"#, options: [.caseInsensitive])
    private static let email = try? NSRegularExpression(pattern: #"[\w.+-]+@[\w-]+\.[\w.]+"#)
    private static let token = try? NSRegularExpression(pattern: #"[A-Za-z0-9_\-+/=]{40,}"#)

    private static func replace(_ regex: NSRegularExpression?, in s: String, with template: String) -> String {
        guard let regex else { return s }
        let range = NSRange(s.startIndex..<s.endIndex, in: s)
        return regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: template)
    }

    private static func fileURL() -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(fileName)
    }
}
