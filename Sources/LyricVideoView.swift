import AVKit
import Photos
import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// One video being made: its progress, the latest frame, and the file when it is done.
@MainActor
final class LyricRender: ObservableObject {
    let spec: LyricSpec
    @Published var progress: Double = 0
    @Published var phase: LyricVideoMaker.Phase = .song
    @Published var frame: UIImage?
    var task: Task<URL, Error>?
    var file: URL?
    var failed = false

    init(spec: LyricSpec) { self.spec = spec }

    var isActive: Bool { task != nil && file == nil && !failed }
}

/// The lyric video screen's state: the step it is on, the looks' stills and the renders.
@MainActor
final class LyricVideoSession: ObservableObject {
    enum Step: Equatable {
        case loading, noTiming, pick, making(String), done(URL), failed
    }

    let request: LyricVideoRequest
    @Published var step: Step = .loading
    @Published var data: LyricVideoData?
    @Published var look: LyricVideoLook = .cover { didSet { scheduleAhead() } }
    @Published var style: LyricTextStyle = .karaoke { didSet { customChanged() } }
    @Published var photos: PhotoSet = .none { didSet { customChanged() } }
    @Published var place = TextPlace() { didSet { customChanged() } }
    /// True once the song's sound is in and its beats found: previews then change on the beat.
    @Published var beatsReady = false
    @Published var addingPhotos = false
    @Published var withSound = true
    // Keyed by the video's id, so each style and set of photos has its own still and file.
    @Published var previews: [String: UIImage] = [:]
    @Published var made: Set<String> = []
    @Published private(set) var renders: [String: LyricRender] = [:]
    private var ahead: Task<Void, Never>?

    init(request: LyricVideoRequest) { self.request = request }

    func specOf(_ l: LyricVideoLook) -> LyricSpec {
        l == .custom ? LyricSpec(look: l, style: style, photos: photos, place: place) : LyricSpec(look: l)
    }

    var spec: LyricSpec { specOf(look) }

    func start() async {
        guard data == nil else { return }
        guard let d = await LyricVideoMaker.load(request) else {
            step = LyricClip.synced(request.lines) ? .failed : .noTiming
            return
        }
        data = d
        step = .pick
        // Each still is a real frame, partway through the first line.
        let specs = LyricVideoLook.allCases.map { specOf($0) }
        let stills = await LyricVideoSession.stills(d, specs)
        previews.merge(stills) { _, new in new }
        for sp in specs where LyricVideoMaker.ready(d, spec: sp) != nil { made.insert(sp.id) }
        scheduleAhead()
        // The song is fetched while the person chooses, so the preview already changes on the beat.
        _ = try? await LyricVideoMaker.prepare(d)
        for k in previews.keys where k.hasPrefix("custom") { previews[k] = nil }
        beatsReady = true
        customChanged()
    }

    nonisolated static func stills(_ d: LyricVideoData, _ specs: [LyricSpec]) async -> [String: UIImage] {
        let t = d.stillTime
        return await Task.detached(priority: .userInitiated) { () -> [String: UIImage] in
            var out: [String: UIImage] = [:]
            for sp in specs { out[sp.id] = LyricScenes.still(LyricVideoMaker.scene(d, sp), t, height: 432) }
            return out
        }.value
    }

    /// Your style's still follows its text animation and photos.
    private var stillTask: Task<Void, Never>?

    private func customChanged() {
        guard let d = data else { return }
        let sp = specOf(.custom)
        if look == .custom { scheduleAhead() }
        guard previews[sp.id] == nil else { return }
        stillTask?.cancel()
        stillTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let still = await LyricVideoSession.stills(d, [sp])
            previews.merge(still) { _, new in new }
            if LyricVideoMaker.ready(d, spec: sp) != nil { made.insert(sp.id) }
        }
    }

    /// The photos picked, added after the ones already there.
    func addPhotos(_ picked: [(id: String, data: Data)]) async {
        guard !picked.isEmpty else { return }
        addingPhotos = true
        photos = await LyricVideoMaker.photos(picked, adding: photos)
        addingPhotos = false
        look = .custom
    }

    func removePhoto(at i: Int) {
        guard photos.images.indices.contains(i) else { return }
        photos = photos.removing(at: i)
    }

    /// The video picked starts being made a moment after it is picked, so Make usually finds
    /// it done. One left behind is stopped unless it is nearly done.
    private func scheduleAhead() {
        ahead?.cancel()
        let want = spec
        guard let d = data, step == .pick, !made.contains(want.id) else { return }
        ahead = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let self, !Task.isCancelled else { return }
            for (id, r) in self.renders where id != want.id && r.isActive && r.progress < 0.6 {
                r.task?.cancel()
                self.renders[id] = nil
            }
            _ = self.render(d, want)
        }
    }

    func render(_ d: LyricVideoData, _ sp: LyricSpec) -> LyricRender {
        if let r = renders[sp.id], !r.failed, r.task != nil { return r }
        let r = LyricRender(spec: sp)
        r.task = Task.detached(priority: .userInitiated) {
            try await LyricVideoMaker.make(d, spec: sp, progress: { ph, p in
                Task { @MainActor in
                    r.phase = ph
                    r.progress = ph == .song ? p * 0.15 : 0.15 + p * 0.85
                }
            }, preview: { image in
                Task { @MainActor in r.frame = image }
            })
        }
        renders[sp.id] = r
        Task { [weak self] in
            do {
                r.file = try await r.task!.value
                self?.made.insert(sp.id)
            } catch {
                r.failed = true
                if self?.renders[sp.id] === r { self?.renders[sp.id] = nil }
            }
        }
        return r
    }

    func make() {
        guard let d = data else { return }
        let sp = spec
        UIApplication.shared.isIdleTimerDisabled = true
        let r = render(d, sp)
        step = .making(sp.id)
        Task {
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            do {
                let file = try await r.task!.value
                made.insert(sp.id)
                step = .done(withSound ? file : try await LyricVideoMaker.withoutSound(file))
            } catch is CancellationError {
                return
            } catch {
                renders[sp.id] = nil
                step = .failed
            }
        }
    }

    func close() {
        ahead?.cancel()
        for r in renders.values where r.isActive { r.task?.cancel() }
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

/// The lyric video: the lines picked on the lyrics screen, sung word by word over the song's
/// own sound, in a look of the person's choosing. Pick a look, wait a few seconds, share or save.
struct LyricVideoView: View {
    @StateObject private var session: LyricVideoSession
    @Environment(\.dismiss) private var dismiss

    init(request: LyricVideoRequest) {
        _session = StateObject(wrappedValue: LyricVideoSession(request: request))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(session.step == .pick ? "" : String(localized: "Lyrics as a video"))
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button { session.close(); dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Close"))
            }
            .padding(.top, 6)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.25), value: session.step)
        }
        .padding(.horizontal, 22)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task { await session.start() }
        .onDisappear { session.close() }
    }

    @ViewBuilder private var content: some View {
        switch session.step {
        case .loading:
            ProgressView().tint(Blaze.amber)
        case .noTiming:
            LyricVideoNote(text: String(localized: "These lyrics have no timing, so a video can't follow them. Try lyrics from another source in the lyrics menu."))
        case .failed:
            VStack(spacing: 20) {
                LyricVideoNote(text: String(localized: "Couldn't make the video. Check your connection and try again."))
                LyricVideoPill(title: String(localized: "Try again"), primary: true) {
                    if session.data != nil { session.step = .pick } else { dismiss() }
                }
            }
        case .pick:
            LyricVideoPick(session: session)
        case .making(let id):
            if let r = session.renders[id] {
                LyricVideoMaking(render: r, data: session.data)
            } else {
                ProgressView().tint(Blaze.amber)
            }
        case .done(let url):
            LyricVideoDone(file: url, startAt: session.withSound ? nil : session.data?.songStart) {
                session.step = .pick
            }
        }
    }
}

private struct LyricVideoPick: View {
    @ObservedObject var session: LyricVideoSession

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("BLAZIFY · " + String(localized: "Lyrics").uppercased())
                            .font(.system(size: 12, weight: .bold))
                            .tracking(2.5)
                            .foregroundStyle(Blaze.amber)
                            .padding(.top, 12)
                        Text("Lyrics as a video")
                            .font(.system(size: 40, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.top, 10)
                        Text(String(format: String(localized: "%@ · %lld s"), session.request.title,
                                    Int((session.data?.seconds ?? 0).rounded())))
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                            .padding(.top, 12)
                        HStack(spacing: 8) {
                            ForEach(LyricVideoLook.allCases) { l in
                                let sp = session.specOf(l)
                                LyricLookCard(look: l, preview: session.previews[sp.id], selected: l == session.look,
                                              ready: session.made.contains(sp.id), render: session.renders[sp.id]) {
                                    session.look = l
                                }
                            }
                        }
                        .padding(.top, 22)
                        if session.look == .custom, let data = session.data {
                            LyricStylePanel(session: session, data: data)
                                .padding(.top, 22)
                                .id("panel")
                            LyricPhotoRow(session: session)
                                .padding(.top, 20)
                        }
                        soundRow
                            .padding(.top, 18)
                            .padding(.bottom, 16)
                            .id("end")
                    }
                }
                // Picking Your style scrolls its preview up to the top, whole, with the choices below it.
                .onChange(of: session.look) {
                    guard session.look == .custom else { return }
                    Task {
                        try? await Task.sleep(nanoseconds: 80_000_000)
                        withAnimation { proxy.scrollTo("panel", anchor: .top) }
                    }
                }
            }
            Text("For personal sharing. Songs and lyrics belong to their owners, and apps may mute or claim videos with music.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.35))
            LyricVideoPill(title: String(localized: "Make video"), primary: true) { session.make() }
                .padding(.top, 10)
                .padding(.bottom, 16)
        }
    }

    private var soundRow: some View {
        Button { session.withSound.toggle() } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Song in the video")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(session.withSound
                         ? String(localized: "Ready for WhatsApp Status and anywhere else.")
                         : String(localized: "Add the song yourself in TikTok or Instagram, so the video joins the song's page."))
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Toggle("", isOn: $session.withSound).labelsHidden().tint(Blaze.amber)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct LyricLookCard: View {
    let look: LyricVideoLook
    let preview: UIImage?
    let selected: Bool
    let ready: Bool
    let render: LyricRender?
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.white.opacity(0.06))
                        .aspectRatio(9.0 / 16.0, contentMode: .fit)
                        .overlay {
                            if let preview {
                                Image(uiImage: preview).resizable().scaledToFill()
                            } else {
                                ProgressView().tint(Blaze.amber)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .stroke(selected ? Blaze.amber : Color.white.opacity(0.12), lineWidth: selected ? 2.5 : 1))
                    if ready {
                        Text("Ready")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Blaze.amber, in: Capsule())
                            .padding(6)
                    }
                }
                Text(look.name)
                    .font(.system(size: 14, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? Blaze.amber : .white)
                Group {
                    if let render, !ready, render.isActive {
                        LyricRenderBar(render: render)
                    } else {
                        Color.clear
                    }
                }
                .frame(height: 4)
                .padding(.horizontal, 12)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct LyricRenderBar: View {
    @ObservedObject var render: LyricRender

    var body: some View {
        ProgressView(value: render.progress).tint(Blaze.amber)
    }
}

/// The wait: the video taking shape, a turning spark, what is happening.
private struct LyricVideoMaking: View {
    @ObservedObject var render: LyricRender
    let data: LyricVideoData?
    @State private var tick = 0

    private static let glyphs = ["✦", "✧", "✶", "✷", "✸", "✹"]
    private static let verbs = ["Spinning", "Mixing", "Grooving", "Tuning", "Layering", "Beat-matching",
                                "Polishing", "Remixing", "Humming along", "Pressing the record",
                                "Turning it up", "Adding sparkle"]

    private var stepText: String {
        let drawn = min(max((render.progress - 0.15) / 0.85, 0), 1)
        let lines = data?.lines ?? []
        if render.phase == .song { return String(localized: "Getting the song") }
        if drawn >= 0.985 || lines.isEmpty { return String(localized: "Finishing the video") }
        let t = drawn * (data?.seconds ?? 1)
        let k = max(lines.lastIndex { t >= $0.start - 0.25 } ?? 0, 0)
        return String(format: String(localized: "Drawing line %lld of %lld"), k + 1, lines.count)
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            RoundedRectangle(cornerRadius: 18)
                .fill(Color.white.opacity(0.06))
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .frame(height: 300)
                .overlay {
                    if let frame = render.frame { Image(uiImage: frame).resizable().scaledToFill() }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18))
            HStack(spacing: 0) {
                Text(Self.glyphs[tick % Self.glyphs.count])
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Blaze.amber)
                    .frame(width: 28)
                Text(NSLocalizedString(Self.verbs[(tick / 12) % Self.verbs.count], comment: "") + "…")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                Text("\(Int(render.progress * 100))%")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Blaze.amber)
                    .padding(.leading, 10)
            }
            .padding(.top, 26)
            Text(stepText)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
                .padding(.top, 8)
            ProgressView(value: render.progress)
                .tint(Blaze.amber)
                .frame(maxWidth: 240)
                .padding(.top, 14)
            LyricVideoNote(text: String(localized: "Keep Blazify open until it's done."))
                .padding(.top, 10)
            Spacer()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 130_000_000)
                tick += 1
            }
        }
    }
}

/// Plays a finished video on a loop.
@MainActor
final class LyricLoopPlayer: ObservableObject {
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?

    func load(_ url: URL) {
        let item = AVPlayerItem(url: url)
        looper = AVPlayerLooper(player: player, templateItem: item)
        player.play()
    }

    func stop() {
        player.pause()
        looper = nil
    }
}

private struct LyricVideoDone: View {
    let file: URL
    let startAt: Double?
    let onAnother: () -> Void
    @StateObject private var loop = LyricLoopPlayer()
    @State private var saved: Bool?

    var body: some View {
        VStack(spacing: 0) {
            VideoPlayer(player: loop.player)
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .frame(maxHeight: .infinity)
                .padding(.top, 8)
            // Without sound: where to start the song in the app it is posted to, so the words land.
            if let startAt {
                LyricVideoNote(text: String(format: String(localized: "Add the song in the app you post to and start it at %@."),
                                            LV.time(startAt)))
                    .padding(.top, 10)
            }
            HStack(spacing: 10) {
                LyricVideoPill(title: String(localized: "Share"), primary: true) { LyricShare.present([file]) }
                LyricVideoPill(title: saved == true ? String(localized: "Saved to Photos") : String(localized: "Save to Photos"),
                               primary: false) { save() }
            }
            .padding(.top, 16)
            Button(action: onAnother) {
                Text("Try another look").foregroundStyle(.white.opacity(0.7))
            }
            .padding(.vertical, 12)
        }
        .onAppear { loop.load(file) }
        .onDisappear { loop.stop() }
    }

    private func save() {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in saved = false }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
            }, completionHandler: { ok, _ in
                Task { @MainActor in saved = ok }
            })
        }
    }
}

/// Presents the system share sheet over whatever is on screen.
enum LyricShare {
    @MainActor
    static func present(_ items: [Any]) {
        guard var top = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow })
            .first?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = top.view
        top.present(sheet, animated: true)
    }
}

struct LyricVideoNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(.white.opacity(0.7))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

struct LyricVideoPill: View {
    let title: String
    let primary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(primary ? .black : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(primary ? AnyShapeStyle(Blaze.gradient) : AnyShapeStyle(Color.white.opacity(0.1)),
                            in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
