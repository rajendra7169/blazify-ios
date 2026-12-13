import Combine
import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// One year video being made: how far it is, and the latest frame for the screen.
@MainActor
final class YVRender: ObservableObject {
    let theme: YearVideoTheme
    /// True while nobody is waiting on it; such work is stopped when another look is asked for.
    var background: Bool
    @Published var progress: CGFloat = 0
    @Published var phase: YearVideoMaker.Phase = .fetching
    /// A small copy of the latest frame drawn, for the screen to show the video taking shape.
    @Published var frame: UIImage?
    fileprivate(set) var finished = false
    var task: Task<(URL, Int), Error>!

    init(_ theme: YearVideoTheme, background: Bool) {
        self.theme = theme
        self.background = background
    }
}

/// What the picker shows of the work behind it: the renders under way, by look, for a bar under
/// each card, and each look as it finishes, to mark it Ready.
@MainActor
final class YVRendersState: ObservableObject {
    static let shared = YVRendersState()
    @Published fileprivate(set) var active: [YearVideoTheme: YVRender] = [:]
    let finished = PassthroughSubject<YearVideoTheme, Never>()
}

/// The year videos being made, so nobody waits twice.
///
/// The look picked is started while the picker is still open; once a video is done the other
/// looks are made one by one behind it; and asking for one that is already under way joins it
/// instead of starting again. Work nobody asked for gives way the moment a look is asked for.
/// Only one video is ever drawn at a time (`YearVideoMaker.make` holds the encoder), so making
/// ahead never slows the one being waited for by more than the moment it takes to stop.
@MainActor
enum YVRenders {
    private static var running: [YearVideoTheme: YVRender] = [:]
    private static var others: Task<Void, Never>?

    /// The render of `theme`: finished at once when that video is already made, the one already
    /// under way, or a new one. A request someone waits on (`background` false) stops background
    /// work on other looks first.
    static func request(_ maker: YearVideoMaker, _ data: YearVideoData, _ theme: YearVideoTheme,
                        background: Bool = false) -> YVRender {
        if let done = maker.ready(data, theme) {
            let r = YVRender(theme, background: background)
            r.progress = 1
            r.phase = .drawing
            r.finished = true
            r.task = Task { done }
            return r
        }
        if let r = running[theme], !r.finished {
            if !background {
                r.background = false
                stopBackground(except: theme)
            }
            return r
        }
        if !background { stopBackground(except: theme) }
        let r = YVRender(theme, background: background)
        r.task = Task { [weak r] in
            try await maker.make(data, theme, progress: { phase, p in
                Task { @MainActor in
                    guard let r else { return }
                    // Fetching the songs is the first 35 %, drawing the rest.
                    r.phase = phase
                    r.progress = phase == .fetching ? p * 0.35 : 0.35 + p * 0.65
                }
            }, preview: { image in
                Task { @MainActor in
                    guard let r, !r.background else { return }
                    r.frame = image
                }
            })
        }
        running[theme] = r
        publish()
        Task {
            let result = await r.task.result
            r.finished = true
            if running[theme] === r { running[theme] = nil }
            publish()
            if case .success = result { YVRendersState.shared.finished.send(theme) }
        }
        return r
    }

    /// Makes the looks other than `done` one after another, quietly. Stops at the first that
    /// fails or gives way; it is started again after the next video is made.
    static func makeOthers(_ maker: YearVideoMaker, _ data: YearVideoData, done: YearVideoTheme) {
        others?.cancel()
        others = Task {
            for theme in YearVideoTheme.allCases {
                if Task.isCancelled { return }
                if theme == done || maker.ready(data, theme) != nil { continue }
                let r = request(maker, data, theme, background: true)
                if case .failure = await r.task.result { return }
            }
        }
    }

    private static func publish() {
        YVRendersState.shared.active = running.filter { !$0.value.finished }
    }

    /// Stops what nobody is waiting on, keeping `except` and any look already well past halfway:
    /// it is done in seconds, and stopping it would throw that work away.
    static func stopBackground(except: YearVideoTheme? = nil) {
        others?.cancel()
        for r in Array(running.values) where r.background && r.theme != except && r.progress < 0.6 {
            r.task.cancel()
            running[r.theme] = nil
        }
        publish()
    }

    /// Stops everything, waited on or not; videos already finished stay.
    static func stopAll() {
        others?.cancel()
        for r in running.values { r.task.cancel() }
        running.removeAll()
        publish()
    }
}
