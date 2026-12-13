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
enum StreamClient: String, CaseIterable, Identifiable, Codable {
    case visionOS = "VISIONOS"
    case ios = "IOS"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .visionOS: return String(localized: "visionOS")
        case .ios: return String(localized: "iOS")
        }
    }

    var blurb: String {
        switch self {
        case .visionOS: return String(localized: "Uncapped streams, no loudness data")
        case .ios: return String(localized: "Fallback when visionOS is refused")
        }
    }

    /// `X-Youtube-Client-Name`.
    var number: String {
        switch self {
        case .visionOS: return "101"
        case .ios: return "5"
        }
    }

    var version: String {
        switch self {
        case .visionOS: return "0.1"
        case .ios: return "20.10.4"
        }
    }

    var userAgent: String {
        switch self {
        case .visionOS, .ios: return YouTube.visionUA
        }
    }

    /// The `context.client` block this client expects.
    var context: [String: Any] {
        switch self {
        case .visionOS:
            return ["clientName": rawValue, "clientVersion": version,
                    "deviceMake": "Apple", "deviceModel": "RealityDevice14,1",
                    "osName": "visionOS", "osVersion": "1.3.21O771",
                    "hl": ContentPrefs.locale.hl, "gl": ContentPrefs.locale.gl]
        case .ios:
            return ["clientName": rawValue, "clientVersion": version,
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
        let known = StreamClient.allCases
        let restored = stored.compactMap(StreamClient.init(rawValue:))
        // Append anything the stored order predates, so a new client is used
        // rather than silently dropped.
        order = restored + known.filter { !restored.contains($0) }
    }
}
