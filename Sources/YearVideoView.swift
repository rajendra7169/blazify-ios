import AVFoundation
import Photos
import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The Year in Music video: pick a look (real frames as previews), wait, then share or save.
/// The same steps, words and colours as the Android app's.
struct YearVideoView: View {
    @ObservedObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = YearVideoModel()
    @ObservedObject private var renders = YVRendersState.shared

    static let amber = Color(hex: 0xFFA726)
    static let ink = Color(hex: 0x0E0B09)
    static let soft = Color.white.opacity(0.68)

    var body: some View {
        ZStack {
            Self.ink.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    // The picker has the big heading of its own; the other steps keep a small one
                    // here, as the video needs the room.
                    if !model.picking {
                        Text("Your year as a video")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("Close"))
                }
                .padding(.top, 6)

                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.easeInOut(duration: 0.26), value: model.stageKey)
            }
            .padding(.horizontal, 22)
        }
        .preferredColorScheme(.dark)
        .task { await model.load() }
        .onDisappear { model.close() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.stage {
        case .loading:
            centered {
                ProgressView().tint(Self.amber)
                note("Getting your songs ready…").padding(.top, 16)
            }
        case .notEnough:
            centered { note("Play at least five different songs this year to make a video.") }
        case .failed:
            centered {
                note("Couldn't make the video. Check your connection and try again.")
                pill("Try again", primary: true) {
                    if model.data != nil { model.stage = .pick } else { dismiss() }
                }
                .padding(.top, 20)
            }
        case .pick:
            pick
        case .making(let render):
            YVMakingView(render: render, data: model.data, still: model.previews[render.theme])
        case .done(let file, let silent):
            done(file, silent)
        }
    }

    private var pick: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "BLAZIFY · WRAPPED \(model.data?.year ?? YVYearStats.year())")
                .font(.system(size: 12, weight: .bold))
                .tracking(2.5)
                .foregroundStyle(Self.amber)
                .padding(.top, 12)
            Text("Your year as a video")
                .font(.system(size: 42, weight: .heavy))
                .foregroundStyle(.white)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .padding(.bottom, 14)
            Text("30 seconds of your top five songs, with their real sound and lyrics. Pick a look.")
                .font(.system(size: 15))
                .foregroundStyle(Self.soft)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                ForEach(YearVideoTheme.allCases) { th in
                    themeCard(th)
                }
            }
            .padding(.top, 28)
            Spacer()
            pill("Make video", primary: true) { model.start() }
                .padding(.bottom, 16)
        }
        // The look picked starts being made while the picker is still open, once it has been the
        // choice for a moment, so pressing Make usually finds it well under way or done.
        .task(id: model.pickKey) { await model.makeAhead() }
        // Looks made in the background are marked Ready as they finish.
        .onReceive(YVRendersState.shared.finished) { model.made.insert($0) }
    }

    private func themeCard(_ theme: YearVideoTheme) -> some View {
        let selected = theme == model.theme
        return Button { model.theme = theme } label: {
            VStack(spacing: 8) {
                ZStack {
                    Color.white.opacity(0.06)
                    if let preview = model.previews[theme] {
                        Image(uiImage: preview).resizable().scaledToFill()
                    } else {
                        ProgressView().tint(Self.amber)
                    }
                }
                // Already made: Make shows it at once.
                .overlay(alignment: .topTrailing) {
                    if model.made.contains(theme) {
                        Text("Ready")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Self.ink)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Self.amber))
                            .padding(6)
                    }
                }
                .aspectRatio(9 / 16, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(selected ? Self.amber : Color.white.opacity(0.12), lineWidth: selected ? 2.5 : 1)
                )
                Text(theme.title)
                    .font(.system(size: 14, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? Self.amber : .white)
                // While this look is being made: a thin bar, gone once it is Ready. The space
                // stays, so the row never jumps.
                ZStack {
                    if let render = renders.active[theme], !model.made.contains(theme) {
                        YVCardBar(render: render)
                    }
                }
                .frame(height: 4)
                .padding(.horizontal, 12)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func done(_ file: URL, _ silent: Int) -> some View {
        VStack(spacing: 0) {
            YVLoopingVideo(url: file)
                .aspectRatio(9 / 16, contentMode: .fit)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.top, 8)
                .frame(maxHeight: .infinity)
                .onAppear { if player.isPlaying { player.toggle() } }
            if silent > 0 {
                note("\(silent) of the songs couldn't be fetched, so their part is silent.").padding(.top, 10)
            }
            HStack(spacing: 10) {
                pill("Share", primary: true) { YVShare.share(file) }
                pill("Save to Photos", primary: false) { model.save(file) }
            }
            .padding(.top, 16)
            Button { model.stage = .pick } label: {
                Text("Try another look").font(.system(size: 15)).foregroundStyle(Self.soft)
            }
            .padding(.vertical, 12)
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.white.opacity(0.16)))
                    .padding(.bottom, 120)
                    .transition(.opacity)
            }
        }
    }

    // MARK: Parts

    private func centered<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(Self.soft)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .padding(.horizontal, 12)
    }

    private func bar(_ value: CGFloat) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(Self.amber).frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
    }

    private func pill(_ title: LocalizedStringKey, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(primary ? Color(hex: 0x1A0E00) : .white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(primary ? Self.amber : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(primary ? Color.clear : Self.amber, lineWidth: 1.5)
                )
        }
        .buttonStyle(.plain)
    }
}

/// "Make my year video": the year as a 30-second video with the real songs, ready for Stories.
/// Opens the maker over the screen it sits on.
struct YearVideoMakeButton: View {
    @ObservedObject var player: Player
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Text("Make my year video")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color(hex: 0x1A0E00))
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(YearVideoView.amber))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .fullScreenCover(isPresented: $open) { YearVideoView(player: player) }
    }
}

extension YearVideoTheme {
    var title: LocalizedStringKey {
        switch self {
        case .vinyl: return "Vinyl"
        case .neon: return "Neon"
        case .paper: return "Paper"
        }
    }
}

/// What the video screen is doing, and the work behind it.
@MainActor
final class YearVideoModel: ObservableObject {
    enum Stage {
        case loading, notEnough, pick, failed
        case making(YVRender)
        case done(URL, Int)
    }

    @Published var stage: Stage = .loading
    @Published var theme: YearVideoTheme = .vinyl
    @Published var previews: [YearVideoTheme: UIImage] = [:]
    @Published var toast: String?
    /// Looks already made for this year, marked Ready in the picker.
    @Published var made: Set<YearVideoTheme> = []
    @Published var previewsDone = false
    private(set) var data: YearVideoData?
    let maker = YearVideoMaker()
    private var job: Task<Void, Never>?

    /// Changes whenever the screen shows a different step, for the cross-fade.
    var stageKey: Int {
        switch stage {
        case .loading: return 0
        case .notEnough: return 1
        case .pick: return 2
        case .failed: return 3
        case .making: return 4
        case .done: return 5
        }
    }

    var picking: Bool {
        if case .pick = stage { return true }
        return false
    }

    /// Changes when the picker's look, or whether the picker is showing, changes.
    var pickKey: String {
        let picking: Bool
        if case .pick = stage { picking = true } else { picking = false }
        return "\(theme.rawValue)|\(previewsDone)|\(picking)"
    }

    /// The look picked first, once it has been the choice for a moment, then the others after it,
    /// so pressing Make usually finds the video done and trying another look needs no wait either.
    func makeAhead() async {
        guard let d = data, previewsDone, case .pick = stage else { return }
        let th = theme
        if !made.contains(th) {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if Task.isCancelled { return }
            YVRenders.stopBackground(except: th)
            let r = YVRenders.request(maker, d, th, background: true)
            guard case .success = await r.task.result else { return }
            made.insert(th)
            if Task.isCancelled { return }
        }
        YVRenders.makeOthers(maker, d, done: th)
    }

    func load() async {
        guard data == nil else { return }
        let year = YVYearStats.year()
        let maker = self.maker
        guard let d = await maker.load(year: year) else {
            let enough = YVYearStats.read(year).top.count >= 5
            stage = enough ? .failed : .notEnough
            return
        }
        data = d
        stage = .pick
        // Each preview is the real renderer's frame from #1's scene.
        for th in YearVideoTheme.allCases {
            let still = await Task.detached(priority: .userInitiated) {
                yearScene(th, d).still(YVTimeline.song[4] + 3.2, width: 432)
            }.value
            previews[th] = still
        }
        for th in YearVideoTheme.allCases where maker.ready(d, th) != nil { made.insert(th) }
        previewsDone = true
    }

    func start() {
        guard let d = data else { return }
        job?.cancel()
        UIApplication.shared.isIdleTimerDisabled = true
        let picked = theme
        let maker = self.maker
        let r = YVRenders.request(maker, d, picked)
        stage = .making(r)
        job = Task { [weak self] in
            do {
                let (file, silent) = try await r.task.value
                self?.made.insert(picked)
                // The other looks are made behind this one, so trying another is quick.
                YVRenders.makeOthers(maker, d, done: picked)
                self?.stage = .done(file, silent)
            } catch is CancellationError {
            } catch {
                YVTimes.note("failed: \(error)")
                self?.stage = .failed
            }
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func save(_ file: URL) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in self.show(String(localized: "Couldn't make the video. Check your connection and try again.")) }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
            }) { ok, _ in
                Task { @MainActor in
                    self.show(ok ? String(localized: "Saved to Photos")
                        : String(localized: "Couldn't make the video. Check your connection and try again."))
                }
            }
        }
    }

    private func show(_ message: String) {
        withAnimation { toast = message }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation { if self.toast == message { self.toast = nil } }
        }
    }

    func close() {
        job?.cancel()
        YVRenders.stopAll()
        UIApplication.shared.isIdleTimerDisabled = false
        maker.cleanUp()
    }
}

/// The share sheet, from whatever is on top.
enum YVShare {
    @MainActor
    static func share(_ file: URL) {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow })
            .first?.rootViewController else { return }
        var top = root
        while let next = top.presentedViewController { top = next }
        sheet.popoverPresentationController?.sourceView = top.view
        top.present(sheet, animated: true)
    }
}

/// The finished video, playing on a loop with its sound.
struct YVLoopingVideo: UIViewRepresentable {
    let url: URL

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
        var looper: AVPlayerLooper?
        var queue: AVQueuePlayer?
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.backgroundColor = .black
        let queue = AVQueuePlayer()
        view.looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
        view.queue = queue
        view.playerLayer?.player = queue
        view.playerLayer?.videoGravity = .resizeAspect
        queue.play()
        return view
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {}

    static func dismantleUIView(_ uiView: PlayerView, coordinator: ()) {
        uiView.queue?.pause()
        uiView.looper?.disableLooping()
        uiView.playerLayer?.player = nil
    }
}

/// The thin bar under a look's card while that look is being made.
private struct YVCardBar: View {
    @ObservedObject var render: YVRender

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(YearVideoView.amber)
                    .frame(width: geo.size.width * min(max(render.progress, 0), 1))
            }
        }
    }
}
