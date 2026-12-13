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
        HStack(alignment: .top, spacing: 14) {
            let sp = session.specOf(.custom)
            LyricLivePreview(data: data, spec: sp, still: session.previews[sp.id])
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .frame(height: 300)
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
            }
        }
    }
}

/// The video playing in small, drawn as it plays so a new animation shows at once: about
/// 15 frames a second, drawn off the main thread. With Reduce Motion on it shows the still.
struct LyricLivePreview: View {
    let data: LyricVideoData
    let spec: LyricSpec
    let still: UIImage?
    @State private var frame: UIImage?
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        ZStack {
            Color.white.opacity(0.06)
            if let image = frame ?? still {
                Image(uiImage: image).resizable().scaledToFill()
            }
        }
        .task(id: spec.id + (calm ? "-calm" : "")) {
            frame = nil
            guard !calm, let first = data.lines.first else { return }
            let from = max(first.start - 0.4, 0)
            let to = min(data.seconds, (data.lines.count > 1 ? data.lines[1].end : first.end) + 0.4, from + 7)
            guard to - from >= 0.5 else { return }
            let d = data
            let sp = spec
            let scene = await Task.detached(priority: .userInitiated) { LyricScenes.make(sp, d) }.value
            let t0 = Date()
            while !Task.isCancelled {
                let t = from + Date().timeIntervalSince(t0).truncatingRemainder(dividingBy: to - from)
                let image = await Task.detached(priority: .userInitiated) {
                    LyricScenes.still(scene, t, height: 480)
                }.value
                guard !Task.isCancelled else { break }
                frame = image
                try? await Task.sleep(nanoseconds: 66_000_000)
            }
        }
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
