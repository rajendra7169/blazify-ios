import Combine
import SwiftUI

/// The InnerTube clients that can resolve an audio stream, ported from the
/// Stream sources screen. Only these answer for music with a direct,
/// un-ciphered URL — TVHTML5 errors, WEB_REMIX comes back unplayable, and both
/// creator clients demand a login, so they aren't offered.
///
/// ANDROID_VR was taken out on 2026-12-11, as on Android: tried alone on fresh
/// songs, every version of it was refused with "Sign in to confirm you're not
/// a bot", and a dead source costs a round trip on each song that reaches it.
/// A stored order that still names it simply drops it.
///
/// Backups added the same day, as on Android: a second visionOS version
/// (1.02) beside the first, so one being closed leaves the other; and, as the
/// very last resort, a 360p file (IOS_PRODUCER) when every other source has
/// failed. The last resort is not in the Settings order: it is always asked
/// last, never remembered as the source that worked, never looked up ahead,
/// never kept in the song cache in place of the full song and never
/// downloaded (LastResortStream.swift).
enum StreamClient: String, CaseIterable, Identifiable, Codable {
    case visionOS = "VISIONOS"
    case visionOS102 = "VISIONOS_1_02"
    case ios = "IOS"
    case iosProducer = "IOS_PRODUCER"

    var id: String { rawValue }

    /// What YouTube is told the client is called. Both visionOS versions are
    /// "VISIONOS"; the raw value only tells them apart here.
    var clientName: String {
        switch self {
        case .visionOS102: return "VISIONOS"
        default: return rawValue
        }
    }

    /// The 360p progressive file asked for only when everything else failed.
    var isLastResort: Bool { self == .iosProducer }

    /// The sources the listener can put in order in Settings.
    static var orderable: [StreamClient] { allCases.filter { !$0.isLastResort } }

    var title: String {
        switch self {
        case .visionOS: return String(localized: "visionOS")
        case .visionOS102: return String(localized: "visionOS 1.02")
        case .ios: return String(localized: "iOS")
        case .iosProducer: return String(localized: "iOS Producer")
        }
    }

    var blurb: String {
        switch self {
        case .visionOS: return String(localized: "Uncapped streams, no loudness data")
        case .visionOS102: return String(localized: "A second visionOS version, in case the first is closed")
        case .ios: return String(localized: "Fallback when visionOS is refused")
        case .iosProducer: return String(localized: "Last resort: a 360p file with lower-quality sound")
        }
    }

    /// `X-Youtube-Client-Name`.
    var number: String {
        switch self {
        case .visionOS, .visionOS102: return "101"
        case .ios: return "5"
        case .iosProducer: return "92"
        }
    }

    var version: String {
        switch self {
        case .visionOS: return "0.1"
        case .visionOS102: return "1.02"
        case .ios: return "20.10.4"
        case .iosProducer: return "0.10"
        }
    }

    var userAgent: String {
        switch self {
        case .visionOS, .ios: return YouTube.visionUA
        case .visionOS102:
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
        case .iosProducer:
            return "com.google.ios.youtubeproducer/0.10 (iPhone16,2; U; CPU iOS 18_6_2 like Mac OS X;)"
        }
    }

    /// The `context.client` block this client expects.
    var context: [String: Any] {
        switch self {
        case .visionOS:
            return ["clientName": clientName, "clientVersion": version,
                    "deviceMake": "Apple", "deviceModel": "RealityDevice14,1",
                    "osName": "visionOS", "osVersion": "1.3.21O771",
                    "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        case .visionOS102:
            return ["clientName": clientName, "clientVersion": version,
                    "deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
                    "osName": "visionOS", "osVersion": "26.5.23O471",
                    "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        case .iosProducer:
            return ["clientName": clientName, "clientVersion": version,
                    "deviceMake": "Apple", "deviceModel": "iPhone16,2",
                    "osName": "iPhone", "osVersion": "18.6.2.22G100",
                    "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        case .ios:
            return ["clientName": clientName, "clientVersion": version,
                    "deviceMake": "Apple", "deviceModel": "iPhone16,2",
                    "osName": "iOS", "osVersion": "18.3.2.22D82",
                    "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        }
    }
}

/// The order stream clients are tried in. VISIONOS leads: its address has no
/// throttle gate, so it streams whole songs with no token or cipher; the others
/// are the fallback chain if YouTube ever refuses it.
final class StreamPrefs: ObservableObject {
    static let shared = StreamPrefs()

    @Published var order: [StreamClient] {
        didSet {
            UserDefaults.standard.set(order.map(\.rawValue), forKey: "streamSourceOrder")
        }
    }

    private init() {
        let stored = UserDefaults.standard.stringArray(forKey: "streamSourceOrder") ?? []
        let known = StreamClient.orderable
        var restored = stored.compactMap(StreamClient.init(rawValue:)).filter { !$0.isLastResort }
        // The second visionOS version goes beside the first, where the
        // listener's own order keeps it.
        if !restored.isEmpty, !restored.contains(.visionOS102) {
            let at = restored.firstIndex(of: .visionOS).map { $0 + 1 } ?? restored.count
            restored.insert(.visionOS102, at: at)
        }
        // Append anything the stored order predates, so a new client is used
        // rather than silently dropped.
        order = restored + known.filter { !restored.contains($0) }
    }
}
