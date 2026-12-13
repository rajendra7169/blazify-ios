import AVFoundation
import Combine
import Network
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Writes into `ProblemLog` what the phone and the player did: plays and pauses, songs opening
/// and failing, headphones and speakers coming and going, a call or another app taking the
/// sound, the network changing, Low Power Mode, the app going to the background and back.
/// These are the facts a "no sound" or "it stopped" report needs and cannot give itself.
@MainActor
final class ProblemWatch {
    static let shared = ProblemWatch()

    private var bag: Set<AnyCancellable> = []
    private var observers: [NSObjectProtocol] = []
    private let monitor = NWPathMonitor()
    private var lastNetwork: String?
    private var watchingPlayer = false

    private init() {}

    /// Starts every watch once; later calls only add the player if it was not there yet.
    func start(player: Player) {
        if observers.isEmpty { startSystem() }
        guard !watchingPlayer else { return }
        watchingPlayer = true

        player.$isPlaying.removeDuplicates().dropFirst()
            .sink { [weak player] playing in
                let id = player?.current?.videoId ?? "-"
                ProblemLog.note("Player", (playing ? "play" : "pause") + " (\(id))")
            }
            .store(in: &bag)
        player.$isLoading.removeDuplicates().dropFirst()
            .sink { [weak player] loading in
                let id = player?.current?.videoId ?? "-"
                ProblemLog.note("Player", "state " + (loading ? "loading" : "ready") + " (\(id))")
            }
            .store(in: &bag)
        player.$lastError.compactMap { $0 }
            .sink { message in ProblemLog.note("Player", "error: \(message)", error: true) }
            .store(in: &bag)
        player.$index.removeDuplicates().dropFirst()
            .sink { [weak player] _ in
                guard let player, let track = player.current else { return }
                ProblemLog.note("Player", "song \(track.videoId), \(player.index + 1) of \(player.queue.count)")
            }
            .store(in: &bag)
    }

    private func startSystem() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt ?? 0
            let reason = AVAudioSession.RouteChangeReason(rawValue: raw) ?? .unknown
            let previous = note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
            switch reason {
            case .newDeviceAvailable:
                ProblemLog.note("Sound", "output connected, music goes to " + BugReport.outputs())
            case .oldDeviceUnavailable:
                let gone = previous.map { BugReport.describe($0.outputs) } ?? "unknown"
                ProblemLog.note("Sound", "output gone: \(gone) (headphones unplugged or disconnected), now " + BugReport.outputs())
            case .categoryChange:
                ProblemLog.note("Sound", "sound category changed, music goes to " + BugReport.outputs())
            case .override:
                ProblemLog.note("Sound", "output overridden, music goes to " + BugReport.outputs())
            case .routeConfigurationChange:
                ProblemLog.note("Sound", "output setup changed, music goes to " + BugReport.outputs())
            default:
                ProblemLog.note("Sound", "route changed (reason \(raw)), music goes to " + BugReport.outputs())
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ?? 0
            if AVAudioSession.InterruptionType(rawValue: raw) == .began {
                ProblemLog.note("Sound", "a call, alarm or another app took the sound")
            } else {
                let opts = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                let resume = AVAudioSession.InterruptionOptions(rawValue: opts).contains(.shouldResume)
                ProblemLog.note("Sound", "sound given back, should resume \(resume)")
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { _ in
            ProblemLog.note("Sound", "the phone's sound system restarted", error: true)
        })
        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            ProblemLog.note("App", "went to the background")
        })
        observers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in
            ProblemLog.note("App", "came back to the front")
        })
        observers.append(center.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            ProblemLog.note("App", "the phone is short of memory")
        })
        observers.append(center.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { _ in
            ProblemLog.note("App", "Low Power Mode \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "on" : "off")")
        })

        // Connection lost, back, or changed between Wi-Fi and mobile data: the cause of many
        // "stopped" reports.
        monitor.pathUpdateHandler = { path in
            let now = BugReport.networkName(path)
            Task { @MainActor in
                let watch = ProblemWatch.shared
                guard now != watch.lastNetwork else { return }
                let first = watch.lastNetwork == nil
                watch.lastNetwork = now
                if first && now == "none" { return }
                ProblemLog.note("Network", now == "none" ? "connection lost" : "on \(now)")
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.blazify.problemwatch"))
    }
}
