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

    private enum Grab { case corner, smaller, bigger, words, nothing }

    /// The middle lines show while the words sit exactly in the middle of a drag.
    @State private var guideX = false
    @State private var guideY = false

    private let handleR: CGFloat = 8
    private let reach: CGFloat = 28
    private let slack: CGFloat = 14
    private let btnR: CGFloat = 17
    private let btnGap: CGFloat = 22
    private let btnOff: CGFloat = 30
    /// How near the middle (as a share of the frame) a drag is pulled to it.
    private let snap = 0.02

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
                // The middle lines, across the whole frame, while the words are snapped there.
                if movable, guideX {
                    Rectangle().fill(palette.accent).frame(width: 1.5, height: size.height)
                        .offset(x: size.width / 2 - 0.75)
                }
                if movable, guideY {
                    Rectangle().fill(palette.accent).frame(width: size.width, height: 1.5)
                        .offset(y: size.height / 2 - 0.75)
                }
                if movable, selected, let r = screenBox(size) {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.black.opacity(0.3), lineWidth: 1.5)
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX + 1.5, y: r.minY + 1.5)
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.white, lineWidth: 1.5)
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                    // A handle on each corner: drag any of them to size the words.
                    ForEach(Array(corners(r, size).enumerated()), id: \.offset) { _, c in
                        Circle()
                            .fill(Color.white)
                            .overlay(Circle().fill(palette.accent).padding(handleR * 0.55))
                            .shadow(color: .black.opacity(0.3), radius: 1, y: 1.5)
                            .frame(width: handleR * 2, height: handleR * 2)
                            .offset(x: c.x - handleR, y: c.y - handleR)
                    }
                    // Smaller and bigger, to tap.
                    let pair = buttons(r, size)
                    let minus = pair.0
                    let plus = pair.1
                    HStack(spacing: 0) {
                        Image(systemName: "minus").frame(width: plus.x - minus.x)
                        Rectangle().fill(Color.white).frame(width: 1, height: btnR)
                        Image(systemName: "plus").frame(width: plus.x - minus.x)
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: plus.x - minus.x + btnR * 2, height: btnR * 2)
                    .background(Color.black.opacity(0.6), in: Capsule())
                    .offset(x: minus.x - btnR, y: minus.y - btnR)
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
            // From the first line that stays a while, as the stills (one already being sung when a
            // chosen part starts is gone in a moment).
            let lead = lyricLeadLine(data.lines, data.seconds)
            guard lead >= 0 else { return }
            let first = data.lines[lead]
            let from = max(first.start - 0.4, 0)
            let next = data.lines.indices.contains(lead + 2) ? data.lines[lead + 2].end
                : (data.lines.indices.contains(lead + 1) ? data.lines[lead + 1].end : first.end)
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

    /// The four corner handles, each kept whole inside the preview.
    private func corners(_ r: CGRect, _ size: CGSize) -> [CGPoint] {
        let m = handleR + 3
        let l = max(r.minX, m), rt = min(r.maxX, size.width - m)
        let t = max(r.minY, m), b = min(r.maxY, size.height - m)
        return [CGPoint(x: l, y: t), CGPoint(x: rt, y: t), CGPoint(x: l, y: b), CGPoint(x: rt, y: b)]
    }

    /// The smaller and bigger buttons' middles: under the box, or over it when there is no room.
    private func buttons(_ r: CGRect, _ size: CGSize) -> (CGPoint, CGPoint) {
        let y = r.maxY + btnOff + btnR <= size.height ? r.maxY + btnOff : max(r.minY - btnOff, btnR)
        // A preview narrower than both buttons just centres them.
        let lo = btnGap + btnR
        let cx = size.width > 2 * lo ? min(max(r.midX, lo), size.width - lo) : size.width / 2
        return (CGPoint(x: cx - btnGap, y: y), CGPoint(x: cx + btnGap, y: y))
    }

    /// A drag's place, pulled to the exact middle when near it, lighting that middle's line.
    private func snapped(_ x: Double, _ y: Double) -> (Double, Double) {
        let sx = abs(x - 0.5) < snap
        let sy = abs(y - 0.5) < snap
        guideX = sx
        guideY = sy
        return (sx ? 0.5 : min(max(x, 0), 1), sy ? 0.5 : min(max(y, 0), 1))
    }

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if grab == nil {
                    let r = screenBox(size)
                    let at = v.startLocation
                    func near(_ o: CGPoint, _ d: CGFloat) -> Bool { hypot(at.x - o.x, at.y - o.y) < d }
                    if selected, let r {
                        let (minus, plus) = buttons(r, size)
                        if near(minus, btnR * 1.4) { grab = .smaller }
                        else if near(plus, btnR * 1.4) { grab = .bigger }
                        else if corners(r, size).contains(where: { near($0, reach) }) { grab = .corner }
                    }
                    if grab == nil { grab = r?.contains(at) == true ? .words : .nothing }
                    grabFrom = place
                }
                guard hypot(v.translation.width, v.translation.height) > 2 else { return }
                switch grab {
                case .words:
                    selected = true
                    var p = grabFrom
                    (p.x, p.y) = snapped(grabFrom.x + v.translation.width / max(size.width, 1),
                                         grabFrom.y + v.translation.height / max(size.height, 1))
                    box.place = p
                    onPlace(p)
                case .corner:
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
                if hypot(v.translation.width, v.translation.height) <= 2 {
                    switch grab {
                    case .smaller, .bigger:
                        var p = place
                        p.scale = TextPlace.sized(place.scale + (grab == .bigger ? 0.1 : -0.1))
                        onPlace(p)
                    default:
                        // A tap: on the words brings the box up, anywhere else puts it away.
                        selected = grab == .words || grab == .corner
                    }
                }
                guideX = false
                guideY = false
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
