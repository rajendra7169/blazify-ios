import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Holds the latest place for the drawing loop, which outlives any one value of the view.
final class LyricPlaceBox {
    var place = TextPlace()
}

/// The video playing in small, drawn as it plays so a new animation shows at once; drag the
/// words to move them and pinch to size them. About 25 frames a second, drawn off the main
/// thread; a move only shifts the words, a new size makes the scene again. With Reduce Motion
/// on it shows the still, and the words can still be moved.
struct LyricLivePreview: View {
    let data: LyricVideoData
    let spec: LyricSpec
    let still: UIImage?
    let beatsReady: Bool
    let place: TextPlace
    /// Photos keeps its words where they are; only Your style's can be moved.
    var movable = true
    let onPlace: (TextPlace) -> Void

    @State private var frame: UIImage?
    @State private var box = LyricPlaceBox()
    @State private var dragFrom: TextPlace?
    @State private var pinchFrom: Double?
    @Environment(\.accessibilityReduceMotion) private var calm

    /// What is baked into the scene; the place's x and y are not.
    private var sceneKey: String {
        "\(spec.look.rawValue)-\(spec.text.bakedKey)-\(spec.photos.key)-\(beatsReady)-\(calm)"
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.white.opacity(0.06)
                if let image = frame ?? still {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .contentShape(Rectangle())
            .gesture(drag(geo.size).simultaneously(with: pinch), including: movable ? .all : .none)
        }
        .onAppear { box.place = place }
        .onChange(of: place) { box.place = place }
        .task(id: sceneKey) {
            frame = nil
            guard !calm, let first = data.lines.first else { return }
            let from = max(first.start - 0.4, 0)
            let next = data.lines.count > 2 ? data.lines[2].end : (data.lines.count > 1 ? data.lines[1].end : first.end)
            let to = min(data.seconds, next + 0.4, from + 9)
            guard to - from >= 0.5 else { return }
            let d = data
            let sp = spec
            let scene = await Task.detached(priority: .userInitiated) { LyricVideoMaker.scene(d, sp) }.value
            let holder = box
            let t0 = Date()
            while !Task.isCancelled {
                let began = Date()
                let t = from + began.timeIntervalSince(t0).truncatingRemainder(dividingBy: to - from)
                let image = await Task.detached(priority: .userInitiated) { () -> UIImage in
                    (scene as? StyleLyricScene)?.place = holder.place
                    return LyricScenes.still(scene, t, height: 480)
                }.value
                guard !Task.isCancelled else { break }
                frame = image
                let spent = Date().timeIntervalSince(began)
                try? await Task.sleep(nanoseconds: UInt64(max(0.04 - spent, 0.008) * 1_000_000_000))
            }
        }
    }

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                let start = dragFrom ?? place
                if dragFrom == nil { dragFrom = place }
                var p = place
                p.x = min(max(start.x + v.translation.width / max(size.width, 1), 0), 1)
                p.y = min(max(start.y + v.translation.height / max(size.height, 1), 0), 1)
                box.place = p
                onPlace(p)
            }
            .onEnded { _ in dragFrom = nil }
    }

    private var pinch: some Gesture {
        MagnificationGesture()
            .onChanged { z in
                let start = pinchFrom ?? place.scale
                if pinchFrom == nil { pinchFrom = place.scale }
                let next = TextPlace.sized(start * z)
                if next != place.scale {
                    var p = place
                    p.scale = next
                    onPlace(p)
                }
            }
            .onEnded { _ in pinchFrom = nil }
    }
}
