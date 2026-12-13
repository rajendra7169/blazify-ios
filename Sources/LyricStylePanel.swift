import PhotosUI
import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Your style: the video moving in the text animation picked, and the animations to pick from.
struct LyricStylePanel: View {
    @ObservedObject var session: LyricVideoSession
    let data: LyricVideoData

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                let sp = session.specOf(.custom)
                LyricLivePreview(data: data, spec: sp, still: session.previews[sp.id],
                                 beatsReady: session.beatsReady,
                                 place: session.place) { session.place = $0 }
                    .aspectRatio(9.0 / 16.0, contentMode: .fit)
                    .frame(height: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "Text animation").uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .tracking(1.5)
                        .foregroundStyle(Blaze.amber)
                        .padding(.bottom, 2)
                    ForEach(LyricTextStyle.allCases) { s in
                        let on = s == session.style
                        Button { session.style = s } label: {
                            Text(s.name)
                                .font(.system(size: 14, weight: on ? .bold : .medium))
                                .foregroundStyle(on ? .black : .white)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(on ? Blaze.amber : Color.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    // Size, for those who would rather tap than pinch.
                    HStack(spacing: 6) {
                        sizeButton("A−", String(localized: "Smaller words"), -0.1)
                        sizeButton("A+", String(localized: "Bigger words"), 0.1)
                    }
                    .padding(.top, 4)
                }
            }
            HStack(alignment: .center) {
                Text("Drag the words to move them. Pinch or use A− and A+ to resize.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.7))
                Spacer(minLength: 8)
                if session.place != TextPlace() {
                    Button("Reset") { session.place = TextPlace() }.tint(Blaze.amber)
                }
            }
        }
    }

    private func sizeButton(_ label: String, _ description: String, _ step: Double) -> some View {
        Button {
            session.place.scale = TextPlace.sized(session.place.scale + step)
        } label: {
            Text(label)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(description))
    }
}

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
    let onPlace: (TextPlace) -> Void

    @State private var frame: UIImage?
    @State private var box = LyricPlaceBox()
    @State private var dragFrom: TextPlace?
    @State private var pinchFrom: Double?
    @Environment(\.accessibilityReduceMotion) private var calm

    /// What is baked into the scene; the place's x and y are not.
    private var sceneKey: String {
        "\(spec.style.rawValue)-\(spec.photos.key)-\(place.scale)-\(beatsReady)-\(calm)"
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
            .gesture(drag(geo.size).simultaneously(with: pinch))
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

/// The person's photos for Your style: add up to ten, remove any.
struct LyricPhotoRow: View {
    @ObservedObject var session: LyricVideoSession
    @State private var items: [PhotosPickerItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "Your photos").uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(1.5)
                .foregroundStyle(Blaze.amber)
            Text(String(format: String(localized: "Add up to %lld. A new one comes with every line."), PhotoSet.maxPhotos))
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.top, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if session.photos.count < PhotoSet.maxPhotos {
                        PhotosPicker(selection: $items, maxSelectionCount: PhotoSet.maxPhotos - session.photos.count,
                                     matching: .images) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08))
                                if session.addingPhotos {
                                    ProgressView().tint(Blaze.amber)
                                } else {
                                    Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
                                        .foregroundStyle(Blaze.amber)
                                }
                            }
                            .frame(width: 72, height: 128)
                        }
                        .accessibilityLabel(Text("Add photos"))
                    }
                    ForEach(Array(session.photos.images.enumerated()), id: \.offset) { i, image in
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: 72, height: 128)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            Button { session.removePhoto(at: i) } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(Color.black.opacity(0.6), in: Circle())
                            }
                            .padding(4)
                            .accessibilityLabel(Text("Remove photo"))
                        }
                    }
                }
            }
            .padding(.top, 10)
        }
        .onChange(of: items) {
            let picked = items
            guard !picked.isEmpty else { return }
            items = []
            Task {
                var loaded: [(id: String, data: Data)] = []
                for item in picked {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        loaded.append((item.itemIdentifier ?? UUID().uuidString, data))
                    }
                }
                await session.addPhotos(loaded)
            }
        }
    }
}
