import AVKit
import Photos
import PhotosUI
import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The lyric video: the lines picked on the lyrics screen, sung word by word over the song's
/// own sound, in a look of the person's choosing. Pick a look, shape it with the tools, wait a
/// few seconds, share or save. Follows the app's light or dark theme.
struct LyricVideoView: View {
    @StateObject private var session: LyricVideoSession
    @ObservedObject private var theme = AppTheme.shared
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    init(request: LyricVideoRequest) {
        _session = StateObject(wrappedValue: LyricVideoSession(request: request))
    }

    private var dark: Bool {
        switch theme.darkMode {
        case .on: return true
        case .off: return false
        case .auto: return scheme == .dark
        }
    }

    var body: some View {
        let palette = Palette(dark: dark)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Lyrics as a video")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(palette.onSurface)
                    .lineLimit(1)
                Spacer()
                if session.step == .pick, !session.history.isEmpty {
                    Button { session.undo() } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(palette.onSurface)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("Undo"))
                }
                Button { session.close(); dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.onSurface)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Close"))
            }
            .padding(.top, 4)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.25), value: session.step)
        }
        .padding(.horizontal, 20)
        .background(palette.surface.ignoresSafeArea())
        .environment(\.palette, palette)
        .preferredColorScheme(dark ? .dark : .light)
        .task { await session.start() }
        .onDisappear { session.close() }
    }

    @ViewBuilder private var content: some View {
        switch session.step {
        case .loading:
            ProgressView()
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
            if let data = session.data {
                LyricVideoPick(session: session, data: data)
            } else {
                ProgressView()
            }
        case .making(let id):
            if let r = session.renders[id] {
                LyricVideoMaking(render: r, data: session.data)
            } else {
                ProgressView()
            }
        case .done(let url, let frameH):
            LyricVideoDone(file: url, frameH: frameH, startAt: session.withSound ? nil : session.data?.songStart) {
                session.step = .pick
            }
        }
    }
}

/// The editor: the looks, Your style's preview, the tools and the open tool's choices, the
/// song switch, and Make video.
private struct LyricVideoPick: View {
    @Environment(\.palette) private var palette
    @ObservedObject var session: LyricVideoSession
    let data: LyricVideoData
    @State private var picked: [PhotosPickerItem] = []

    var body: some View {
        let custom = session.look == .custom
        let styled = custom || session.look == .photos
        let spec = session.spec
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(String(format: String(localized: "%@ · %lld s"), session.request.title,
                                        Int(data.seconds.rounded())))
                                .font(.system(size: 14))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .lineLimit(1)
                            // Four and a half cards across, so the last one peeking says the row scrolls.
                            cards(width: min((geo.size.width - 32) / 4.5, 110))
                                .padding(.top, 12)
                            if styled {
                                let size = fit(geo.size.width, min(geo.size.height * 0.58, 520), spec.frameH)
                                VStack(spacing: 0) {
                                    LyricLivePreview(data: data, spec: spec, still: session.previews[spec.id],
                                                     beatsReady: session.beatsReady, place: spec.text.place,
                                                     movable: custom) { p in
                                        guard custom else { return }
                                        var t = session.text
                                        t.place = p
                                        session.change(text: t)
                                    }
                                    .frame(width: size.width, height: size.height)
                                    .clipShape(RoundedRectangle(cornerRadius: 16))
                                    if custom { LyricSizeRow(session: session) }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, 16)
                                .id("preview")
                            }
                            LyricToolBar(session: session)
                                .padding(.top, 16)
                            LyricToolPanel(session: session, data: data)
                                .padding(.top, 14)
                            soundRow
                                .padding(.top, 18)
                                .padding(.bottom, 14)
                        }
                    }
                    // Picking Your style or Photos scrolls its preview up into view, whole.
                    .onChange(of: session.look) {
                        guard session.look == .custom || session.look == .photos else { return }
                        Task {
                            try? await Task.sleep(nanoseconds: 80_000_000)
                            withAnimation { proxy.scrollTo("preview", anchor: .top) }
                        }
                    }
                }
                Text("For personal sharing. Songs and lyrics belong to their owners, and apps may mute or claim videos with music.")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.onSurfaceVariant.opacity(0.7))
                LyricVideoPill(title: String(localized: "Make video"), primary: true) { session.make() }
                    .padding(.top, 8)
                    .padding(.bottom, 12)
            }
        }
        .photosPicker(isPresented: $session.pickPhotos, selection: $picked,
                      maxSelectionCount: PhotoSet.maxPhotos, matching: .images)
        .onChange(of: picked) {
            let items = picked
            guard !items.isEmpty else { return }
            picked = []
            Task { await session.addPhotos(items) }
        }
    }

    /// The biggest frame of this shape that fits `w` by `h`.
    private func fit(_ w: CGFloat, _ h: CGFloat, _ frameH: CGFloat) -> CGSize {
        let ratio = frameH / LV.W
        let height = min(h, w * ratio)
        return CGSize(width: height / ratio, height: height)
    }

    private func cards(width: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LyricVideoLook.allCases) { l in
                    let sp = session.specOf(l)
                    LyricLookCard(look: l, preview: session.previews[sp.id], selected: l == session.look,
                                  ready: session.made.contains(sp.id), render: session.renders[sp.id]) {
                        session.choose(l)
                    }
                    .frame(width: width)
                }
            }
        }
    }

    private var soundRow: some View {
        Button { session.withSound.toggle() } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Song in the video")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.onSurface)
                    Text(session.withSound
                         ? String(localized: "Ready for WhatsApp Status and anywhere else.")
                         : String(localized: "Add the song yourself in TikTok or Instagram, so the video joins the song's page."))
                        .font(.system(size: 13))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Toggle("", isOn: $session.withSound).labelsHidden().tint(palette.accent)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Text size by tap, for those who would rather not pinch, and Reset for size and place.
struct LyricSizeRow: View {
    @Environment(\.palette) private var palette
    @ObservedObject var session: LyricVideoSession

    var body: some View {
        let place = session.text.place
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                sizeButton("A−", String(localized: "Smaller words"), -0.1)
                sizeButton("A+", String(localized: "Bigger words"), 0.1)
                if place != TextPlace() {
                    Button("Reset") {
                        var t = session.text
                        t.place = TextPlace()
                        session.change(text: t)
                    }
                    .tint(palette.accent)
                }
            }
            Text("Drag the words to move them. Pinch or use A− and A+ to resize.")
                .font(.system(size: 12))
                .foregroundStyle(palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private func sizeButton(_ label: String, _ description: String, _ step: Double) -> some View {
        Button {
            var t = session.text
            t.place.scale = TextPlace.sized(t.place.scale + step)
            session.change(text: t)
        } label: {
            Text(label)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(palette.onSurface)
                .frame(width: 56, height: 34)
                .overlay(Capsule().stroke(palette.onSurfaceVariant.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(description))
    }
}

private struct LyricLookCard: View {
    @Environment(\.palette) private var palette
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
                        .fill(palette.surfaceHigh)
                        .aspectRatio(9.0 / 16.0, contentMode: .fit)
                        .overlay {
                            if let preview {
                                Image(uiImage: preview).resizable().scaledToFill()
                            } else {
                                ProgressView()
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14)
                            .stroke(selected ? palette.accent : palette.onSurfaceVariant.opacity(0.2),
                                    lineWidth: selected ? 2.5 : 1))
                    if ready {
                        Text("Ready")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(palette.onAccent)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(palette.accent, in: Capsule())
                            .padding(6)
                    }
                }
                Text(look.name)
                    .font(.system(size: 14, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? palette.accent : palette.onSurface)
                    .lineLimit(1)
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
    @Environment(\.palette) private var palette
    @ObservedObject var render: LyricRender

    var body: some View {
        ProgressView(value: render.progress).tint(palette.accent)
    }
}

/// The wait: the video taking shape, a turning spark, what is happening.
private struct LyricVideoMaking: View {
    @Environment(\.palette) private var palette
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
                .fill(palette.surfaceHigh)
                .aspectRatio(LV.W / render.spec.frameH, contentMode: .fit)
                .frame(height: 300)
                .overlay {
                    if let frame = render.frame { Image(uiImage: frame).resizable().scaledToFill() }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18))
            HStack(spacing: 0) {
                Text(Self.glyphs[tick % Self.glyphs.count])
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(palette.accent)
                    .frame(width: 28)
                Text(NSLocalizedString(Self.verbs[(tick / 12) % Self.verbs.count], comment: "") + "…")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.onSurface)
                Text("\(Int(render.progress * 100))%")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.accent)
                    .padding(.leading, 10)
            }
            .padding(.top, 26)
            Text(stepText)
                .font(.system(size: 14))
                .foregroundStyle(palette.onSurfaceVariant)
                .lineLimit(1)
                .padding(.top, 8)
            ProgressView(value: render.progress)
                .tint(palette.accent)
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
    @Environment(\.palette) private var palette
    let file: URL
    let frameH: CGFloat
    let startAt: Double?
    let onAnother: () -> Void
    @StateObject private var loop = LyricLoopPlayer()
    @State private var saved: Bool?

    var body: some View {
        VStack(spacing: 0) {
            VideoPlayer(player: loop.player)
                .aspectRatio(LV.W / frameH, contentMode: .fit)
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
                Text("Try another look").foregroundStyle(palette.onSurfaceVariant)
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
    @Environment(\.palette) private var palette
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(palette.onSurfaceVariant)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }
}

struct LyricVideoPill: View {
    @Environment(\.palette) private var palette
    let title: String
    let primary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(primary ? .black : palette.onSurface)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(primary ? AnyShapeStyle(Blaze.gradient) : AnyShapeStyle(palette.surfaceHigh),
                            in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
