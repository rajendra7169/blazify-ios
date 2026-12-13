import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Holds the latest place for the drawing loop, which outlives any one value of the view.
final class LyricPlaceBox {
    var place = TextPlace()
}

/// The video playing in small, drawn as it plays so a change shows at once. About 25 frames a
/// second, drawn off the main thread; a move only shifts the words, anything else makes the
/// scene again. With Reduce Motion on it shows the still.
///
/// When `movable`, the words work as in CapCut: tap them and a box comes up round them; drag
/// inside it to move them, drag the round handle at its corner to size them, or pinch anywhere.
/// Tapping off the words puts the box away.
struct LyricLivePreview: View {
    @Environment(\.palette) private var palette
    let data: LyricVideoData
    let spec: LyricSpec
    let still: UIImage?
    let beatsReady: Bool
    let place: TextPlace
    var movable = true
    let onPlace: (TextPlace) -> Void

    @State private var frame: UIImage?
    @State private var box = LyricPlaceBox()
    /// The words' box in the frame's units, and the text size the scene drew it at.
    @State private var area: CGRect?
    @State private var areaScale: Double = 1
    @State private var selected = false
    /// What the finger is doing, decided where it lands.
    @State private var grab: Grab?
    @State private var grabFrom = TextPlace()
    /// The size being dragged or pinched to, ahead of the sizes the scene is made at.
    @State private var liveScale: Double?
    @State private var pinchFrom: Double?
    @Environment(\.accessibilityReduceMotion) private var calm

    private enum Grab { case handle, words, nothing }

    private let handleR: CGFloat = 14
    private let reach: CGFloat = 30
    private let slack: CGFloat = 14

    /// What is baked into the scene; the place's x and y are not.
    private var sceneKey: String {
        "\(spec.look.rawValue)-\(spec.text.bakedKey)-\(spec.photos.key)-\(beatsReady)-\(calm)"
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                Color.white.opacity(0.06)
                if let image = frame ?? still {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: size.width, height: size.height)
                }
                if movable, selected, let r = screenBox(size) {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.black.opacity(0.25), lineWidth: 1.5)
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX + 1.5, y: r.minY + 1.5)
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.white, lineWidth: 1.5)
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                    // The resize handle: a white dot with a two-way arrow across it.
                    let hc = handleAt(r, size)
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.accent)
                        .frame(width: handleR * 2, height: handleR * 2)
                        .background(Circle().fill(Color.white).shadow(color: .black.opacity(0.25), radius: 1, y: 1.5))
                        .offset(x: hc.x - handleR, y: hc.y - handleR)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(drag(size).simultaneously(with: pinch), including: movable ? .all : .none)
        }
        .onAppear { box.place = place }
        .onChange(of: place) {
            box.place = place
            if calm { refreshArea() }
        }
        .onChange(of: movable) { if !movable { selected = false } }
        .task(id: sceneKey) {
            frame = nil
            area = nil
            let d = data
            let sp = spec
            let scene = await Task.detached(priority: .userInitiated) { LyricVideoMaker.scene(d, sp) }.value
            guard !Task.isCancelled else { return }
            let holder = box
            // A still phone draws no frames, so the box comes from the still's moment.
            if calm {
                styleScene = scene as? StyleLyricScene
                refreshArea()
                return
            }
            guard let first = data.lines.first else { return }
            let from = max(first.start - 0.4, 0)
            let next = data.lines.count > 2 ? data.lines[2].end : (data.lines.count > 1 ? data.lines[1].end : first.end)
            let to = min(data.seconds, next + 0.4, from + 9)
            guard to - from >= 0.5 else { return }
            let t0 = Date()
            while !Task.isCancelled {
                let began = Date()
                let t = from + began.timeIntervalSince(t0).truncatingRemainder(dividingBy: to - from)
                let drawn = await Task.detached(priority: .userInitiated) { () -> (UIImage, CGRect?, Double) in
                    let sc = scene as? StyleLyricScene
                    sc?.place = holder.place
                    return (LyricScenes.still(scene, t, height: 480), sc?.textArea(), sc?.textScale ?? 1)
                }.value
                guard !Task.isCancelled else { break }
                frame = drawn.0
                area = drawn.1
                areaScale = drawn.2
                let spent = Date().timeIntervalSince(began)
                try? await Task.sleep(nanoseconds: UInt64(max(0.04 - spent, 0.008) * 1_000_000_000))
            }
        }
    }

    /// Kept for a still phone, whose box follows each move without frames being drawn.
    @State private var styleScene: StyleLyricScene?

    private func refreshArea() {
        guard let sc = styleScene else { return }
        sc.place = box.place
        area = sc.textArea()
        areaScale = sc.textScale
    }

    /// The box on screen: the scene's, grown or shrunk at once to the size being dragged to.
    private func screenBox(_ size: CGSize) -> CGRect? {
        guard let b = area else { return nil }
        let k = CGFloat(min(max((liveScale ?? place.scale) / max(areaScale, 0.01), 0.3), 3))
        let sx = size.width / LV.W
        let sy = size.height / spec.frameH
        let hw = b.width / 2 * sx * k + slack
        let hh = b.height / 2 * sy * k + slack
        return CGRect(x: b.midX * sx - hw, y: b.midY * sy - hh, width: hw * 2, height: hh * 2)
    }

    /// The resize handle's middle: the box's lower right corner, kept whole inside the preview.
    private func handleAt(_ r: CGRect, _ size: CGSize) -> CGPoint {
        CGPoint(x: min(r.maxX, size.width - handleR - 3), y: min(r.maxY, size.height - handleR - 3))
    }

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if grab == nil {
                    let r = screenBox(size)
                    let start = v.startLocation
                    let onHandle = selected && r.map { hypot(start.x - handleAt($0, size).x, start.y - handleAt($0, size).y) < reach } == true
                    let onWords = r?.contains(start) == true
                    grab = onHandle ? .handle : (onWords ? .words : .nothing)
                    grabFrom = place
                }
                guard hypot(v.translation.width, v.translation.height) > 2 else { return }
                switch grab {
                case .words:
                    selected = true
                    var p = grabFrom
                    p.x = min(max(grabFrom.x + v.translation.width / max(size.width, 1), 0), 1)
                    p.y = min(max(grabFrom.y + v.translation.height / max(size.height, 1), 0), 1)
                    box.place = p
                    onPlace(p)
                case .handle:
                    // Resizing pulls away from or towards the words' middle.
                    guard let r = screenBox(size) else { return }
                    let c = CGPoint(x: r.midX, y: r.midY)
                    let d0 = max(hypot(v.startLocation.x - c.x, v.startLocation.y - c.y), 1)
                    let d1 = hypot(v.location.x - c.x, v.location.y - c.y)
                    let raw = min(max(grabFrom.scale * Double(d1 / d0), TextPlace.minScale), TextPlace.maxScale)
                    liveScale = raw
                    var p = place
                    p.scale = TextPlace.sized(raw)
                    if p.scale != place.scale { onPlace(p) }
                default:
                    break
                }
            }
            .onEnded { v in
                // A tap: on the words brings the box up, anywhere else puts it away.
                if hypot(v.translation.width, v.translation.height) <= 2 {
                    selected = grab == .words || grab == .handle
                }
                grab = nil
                liveScale = nil
            }
    }

    private var pinch: some Gesture {
        MagnificationGesture()
            .onChanged { z in
                selected = true
                let start = pinchFrom ?? place.scale
                if pinchFrom == nil { pinchFrom = place.scale }
                let raw = min(max(start * Double(z), TextPlace.minScale), TextPlace.maxScale)
                liveScale = raw
                let next = TextPlace.sized(raw)
                if next != place.scale {
                    var p = place
                    p.scale = next
                    onPlace(p)
                }
            }
            .onEnded { _ in
                pinchFrom = nil
                liveScale = nil
            }
    }
}
