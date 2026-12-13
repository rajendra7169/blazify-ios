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
            // Close on the left, Make video on the right, where CapCut keeps Export.
            HStack(spacing: 0) {
                Button { session.close(); dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.onSurface)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Close"))
                Text("Lyrics as a video")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(palette.onSurface)
                    .lineLimit(1)
                    .padding(.leading, 4)
                Spacer(minLength: 8)
                if session.step == .pick, session.data != nil {
                    Button { session.make() } label: {
                        Text("Make video")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 18)
                            .frame(height: 40)
                            .background(Blaze.gradient, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 56)
            .padding(.leading, 4)
            .padding(.trailing, 12)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.25), value: session.step)
        }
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
                .padding(.horizontal, 20)
        case .failed:
            VStack(spacing: 20) {
                LyricVideoNote(text: String(localized: "Couldn't make the video. Check your connection and try again."))
                LyricVideoPill(title: String(localized: "Try again"), primary: true) {
                    if session.data != nil { session.step = .pick } else { dismiss() }
                }
            }
            .padding(.horizontal, 20)
        case .pick:
            if let data = session.data {
                LyricVideoPick(session: session, data: data)
            } else {
                ProgressView()
            }
        case .making(let id):
            if let r = session.renders[id] {
                LyricVideoMaking(render: r, data: session.data)
                    .padding(.horizontal, 20)
            } else {
                ProgressView()
            }
        case .done(let url, let frameH):
            LyricVideoDone(file: url, frameH: frameH, startAt: session.withSound ? nil : session.data?.songStart) {
                session.step = .pick
            }
            .padding(.horizontal, 20)
        }
    }
}

/// The editor, CapCut style: the video big on top and always playing, the tools in a bar at the
/// foot, and the one open in a panel just above the bar; tapping it again, or the tick, closes it.
private struct LyricVideoPick: View {
    @Environment(\.palette) private var palette
    @ObservedObject var session: LyricVideoSession
    let data: LyricVideoData
    @State private var picked: [PhotosPickerItem] = []
    /// How tall the open tool's choices are, so the panel is only as tall as it needs.
    @State private var panelContentH: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let panelH = min(max(geo.size.height * 0.42, 210), 340)
            VStack(spacing: 0) {
                GeometryReader { stage in
                    self.stage(stage.size.width, stage.size.height)
                        .frame(width: stage.size.width, height: stage.size.height)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                if let t = session.tool {
                    panel(t, width: geo.size.width, maxH: panelH)
                }
                LyricToolBar(session: session)
            }
            .animation(.easeInOut(duration: 0.22), value: session.tool)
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

    /// The video playing, as big as `w` by `h` allows, with its length and Undo under it.
    private func stage(_ w: CGFloat, _ h: CGFloat) -> some View {
        let spec = session.spec
        let custom = session.look == .custom
        let size = fit(w, h - 44, spec.frameH)
        return VStack(spacing: 0) {
            LyricLivePreview(data: data, spec: spec, still: session.previews[spec.id],
                             beatsReady: session.beatsReady, place: spec.text.place, movable: custom) { p in
                guard custom else { return }
                var t = session.text
                t.place = p
                session.change(text: t)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            HStack(spacing: 0) {
                Text(String(format: String(localized: "%@ · %lld s"), session.request.title,
                            Int(data.seconds.rounded())))
                    .font(.system(size: 13))
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button { session.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.onSurface.opacity(session.history.isEmpty ? 0.3 : 1))
                        .frame(width: 44, height: 44)
                }
                .disabled(session.history.isEmpty)
                .accessibilityLabel(Text("Undo"))
            }
            .frame(width: max(size.width, 240), height: 44)
        }
    }

    /// The open tool: its name and a tick to close it, then its choices. As tall as they need,
    /// up to `maxH`, then they scroll.
    private func panel(_ t: LyricTool, width: CGFloat, maxH: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(t.label)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.onSurface)
                Spacer()
                Button { session.tool = nil } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Close tool"))
            }
            .frame(height: 44)
            .padding(.leading, 20)
            .padding(.trailing, 8)
            ScrollView(showsIndicators: false) {
                content(t, width: width, maxH: maxH)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in
                        Color.clear.preference(key: LyricPanelHeight.self, value: g.size.height)
                    })
            }
            .frame(height: min(max(panelContentH, 1), max(maxH - 44, 60)))
            .onPreferenceChange(LyricPanelHeight.self) { panelContentH = $0 }
        }
        .background(palette.scaffold)
    }

    @ViewBuilder
    private func content(_ t: LyricTool, width: CGFloat, maxH: CGFloat) -> some View {
        switch t {
        case .look:
            // Cards as tall as the panel allows, four and a half across at most.
            cards(width: min(max(min((maxH - 44 - 64) * 9 / 16, (width - 40) / 4.5), 56), 110))
        case .sound:
            soundRow
        default:
            LyricToolPanel(session: session, data: data, tool: t)
        }
    }

    /// The biggest frame of this shape that fits `w` by `h`.
    private func fit(_ w: CGFloat, _ h: CGFloat, _ frameH: CGFloat) -> CGSize {
        let ratio = frameH / LV.W
        let height = max(min(h, w * ratio), 1)
        return CGSize(width: height / ratio, height: height)
    }

    private func cards(width: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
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
        VStack(alignment: .leading, spacing: 14) {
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
            Text("For personal sharing. Songs and lyrics belong to their owners, and apps may mute or claim videos with music.")
                .font(.system(size: 12))
                .foregroundStyle(palette.onSurfaceVariant.opacity(0.75))
        }
    }
}

/// The open tool's choices, measured.
private struct LyricPanelHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Text size by tap, for those who would rather not pinch, and Reset for size and place.
struct LyricSizeRow: View {
    @Environment(\.palette) private var palette
    @ObservedObject var session: LyricVideoSession

    var body: some View {
        let place = session.text.place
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
