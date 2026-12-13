import AVFoundation
import MessageUI
import Network
import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The whole problem report: the person's one-tap answer, the phone, how the sound is set up
/// right now, the player, the settings that change what reaches the ear, and the app's recent
/// log (`ProblemLog`). A report sent with nothing written in it still says what happened.
///
/// All of it can be read on the report sheet first, and nothing leaves the phone unless the
/// person sends it.
extension BugReport {
    /// The one-tap answers to "what's wrong?", so nobody has to find words for it.
    enum Kind: String, CaseIterable, Identifiable {
        case noSound = "No sound"
        case wontPlay = "Songs won't play"
        case stops = "Stops or skips by itself"
        case crash = "App closes or freezes"
        case other = "Something else"

        var id: String { rawValue }
        /// The English line in the report; the label on the sheet is translated.
        var english: String { rawValue }
        var label: LocalizedStringKey { LocalizedStringKey(rawValue) }
    }

    /// The longest report: fits a WhatsApp message (65,536) and any clipboard with room to spare.
    private static let longestReport = 30_000
    private static let reportOwner = "rajendra7169"
    private static let reportRepo = "blazify-ios"
    private static let reportEmail = "rajendrapandey199971@gmail.com"

    @MainActor
    static func report(player: Player, kind: Kind?) -> String {
        var head = ""
        if let kind { head += "Problem: \(kind.english)\n" }
        head += details() + "\n\n"
        head += "== Sound now ==\n" + sound() + "\n\n"
        head += "== Player ==\n" + playerState(player) + "\n\n"
        head += "== Settings ==\n" + settings() + "\n\n"
        let art = VideoArtLog.text
        if art != "Nothing recorded yet." {
            let recent = art.split(separator: "\n").suffix(25).joined(separator: "\n")
            head += "== Video Art ==\n" + ProblemLog.scrub(recent) + "\n\n"
        }
        head += "== Recent log ==\n"
        return head + ProblemLog.text(maxChars: max(2_000, longestReport - head.count))
    }

    /// Where the sound is going, how loud the phone has it, and anything that could keep it
    /// from the ear.
    @MainActor
    static func sound() -> String {
        let session = AVAudioSession.sharedInstance()
        var lines: [String] = []
        lines.append("Music goes to: " + outputs())
        lines.append("Phone volume: \(Int((session.outputVolume * 100).rounded()))%")
        lines.append("Sound category: \(session.category.rawValue), mode \(session.mode.rawValue)")
        lines.append("Other app playing: \(session.isOtherAudioPlaying), others asked to be quiet: \(session.secondaryAudioShouldBeSilencedHint)")
        switch CastSession.shared.status {
        case .idle: lines.append("Casting: no")
        case .connecting(let device): lines.append("Casting: connecting to '\(device.name)'")
        case .connected(let device): lines.append("Casting: to '\(device.name)'")
        }
        return lines.joined(separator: "\n")
    }

    /// "Bluetooth media 'Liberty 4 NC'": the kind of output and the name it gives itself.
    static func outputs() -> String {
        let route = AVAudioSession.sharedInstance().currentRoute
        let text = describe(route.outputs)
        return text.isEmpty ? "nothing" : text
    }

    static func describe(_ ports: [AVAudioSessionPortDescription]) -> String {
        ports.map { port in
            let kind = portName(port.portType)
            let name = port.portName.trimmingCharacters(in: .whitespaces)
            let generic = name.isEmpty || name == "Speaker" || name == "Receiver" || name == UIDevice.current.model
            return generic ? kind : "\(kind) '\(name)'"
        }.joined(separator: ", ")
    }

    private static func portName(_ type: AVAudioSession.Port) -> String {
        switch type {
        case .builtInSpeaker: return "phone speaker"
        case .builtInReceiver: return "earpiece"
        case .headphones: return "wired headphones"
        case .bluetoothA2DP: return "Bluetooth media"
        case .bluetoothHFP: return "Bluetooth call audio"
        case .bluetoothLE: return "Bluetooth LE"
        case .airPlay: return "AirPlay"
        case .carAudio: return "CarPlay"
        case .HDMI: return "HDMI"
        case .usbAudio: return "USB audio"
        case .lineOut: return "line out"
        default: return type.rawValue
        }
    }

    /// The player as it is right now.
    @MainActor
    private static func playerState(_ player: Player) -> String {
        var lines: [String] = []
        let state = player.isLoading ? "loading" : (player.current == nil ? "idle" : "ready")
        lines.append("Player: \(state), playing \(player.isPlaying)")
        if let track = player.current {
            lines.append("Song: \(track.videoId) at \(Int(player.currentTime))s of \(Int(player.duration))s, \(player.index + 1) of \(player.queue.count) in the queue")
        } else {
            lines.append("Song: none")
        }
        if let error = player.lastError { lines.append("Player error: " + ProblemLog.scrub(error)) }
        return lines.joined(separator: "\n")
    }

    /// The settings that change what reaches the ear or whether it plays. Nothing personal is read.
    @MainActor
    private static func settings() -> String {
        let p = PlaybackPrefs.shared
        var parts: [String] = []
        parts.append("quality \(p.quality.rawValue)")
        parts.append("loudness normalisation \(p.normalizeVolume)")
        parts.append("speed \(p.speed)")
        parts.append("gapless \(p.gapless)")
        parts.append("crossfade \(p.crossfade ? "\(Int(p.crossfadeDuration))s" : "off")")
        parts.append("3D sound \(p.spatialSound.rawValue)")
        parts.append("equalizer \(Equalizer.shared.enabled)")
        parts.append("pause on mute \(p.pauseOnMute)")
        parts.append("Low Power Mode \(ProcessInfo.processInfo.isLowPowerModeEnabled)")
        parts.append("network " + (Reachability.shared.isOnline ? (Reachability.shared.isUnmetered ? "Wi-Fi or wired" : "mobile data or hotspot") : "none"))
        return parts.joined(separator: ", ")
    }

    /// "Wi-Fi", "mobile data", "wired", "other", or "none"; "(Low Data Mode)" when it is on.
    static func networkName(_ path: NWPath) -> String {
        guard path.status == .satisfied else { return "none" }
        let kind: String
        if path.usesInterfaceType(.wifi) {
            kind = "Wi-Fi"
        } else if path.usesInterfaceType(.cellular) {
            kind = "mobile data"
        } else if path.usesInterfaceType(.wiredEthernet) {
            kind = "wired"
        } else {
            kind = "other"
        }
        return path.isConstrained ? kind + " (Low Data Mode)" : kind
    }

    /// The questions, then everything the app knows. Blank answers are fine: the rest still says a lot.
    private static func plainBody(_ report: String) -> String {
        "What happened (optional):\n\n\n---\n" + report
    }

    /// The whole report, log included, ready to paste into WhatsApp, Telegram or an issue.
    @MainActor
    static func copyReport(player: Player, kind: Kind?) {
        UIPasteboard.general.string = plainBody(report(player: player, kind: kind))
    }

    /// The issue form. It cannot take the whole log in its link, so the report is on the
    /// clipboard to paste.
    @MainActor
    static func openTrackerForReport(kind: Kind?) {
        let title = "Blazify \(reportVersion()): \(kind?.english ?? "problem report")"
        let body = "What happened (optional):\n\n\n---\nPaste the copied report here.\n\n" + details()
        openLink("https://github.com/\(reportOwner)/\(reportRepo)/issues/new?title=\(percent(title))&body=\(percent(body))")
    }

    /// Opens the mail app with the report written in and attached as a file, so a long log no
    /// longer arrives as an empty message. Without a mail account set up on the phone, the
    /// mail link carries the start of it instead.
    @MainActor
    static func emailReport(player: Player, kind: Kind?) {
        let full = report(player: player, kind: kind)
        let subject = "Blazify \(reportVersion()): \(kind?.english ?? "problem report")"
        let cut = 6_000
        let short = full.count > cut ? String(full.prefix(cut)) + "\n… (the rest is in the attached file)" : full
        if MFMailComposeViewController.canSendMail(), let top = topController() {
            let mail = MFMailComposeViewController()
            mail.mailComposeDelegate = ReportMailDelegate.shared
            mail.setToRecipients([reportEmail])
            mail.setSubject(subject)
            mail.setMessageBody(plainBody(short), isHTML: false)
            if let data = full.data(using: .utf8) {
                mail.addAttachmentData(data, mimeType: "text/plain", fileName: "blazify-report.txt")
            }
            top.present(mail, animated: true)
            return
        }
        // No Mail account: the old way, text only.
        openLink("mailto:\(reportEmail)?subject=\(percent(subject))&body=\(percent(plainBody(String(full.prefix(cut)))))")
    }

    private static func reportVersion() -> String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private static func openLink(_ string: String) {
        guard let url = URL(string: string) else { return }
        UIApplication.shared.open(url)
    }

    /// A literal plus is a space to a mail client, so encode it out.
    private static func percent(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    @MainActor
    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

/// Closes the mail sheet when it is sent or cancelled.
final class ReportMailDelegate: NSObject, MFMailComposeViewControllerDelegate {
    static let shared = ReportMailDelegate()

    func mailComposeController(_ controller: MFMailComposeViewController,
                               didFinishWith result: MFMailComposeResult, error: Error?) {
        ProblemLog.note("App", "report email " + (result == .sent ? "sent" : "not sent"))
        Task { @MainActor in controller.dismiss(animated: true) }
    }
}
