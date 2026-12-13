import PhotosUI
import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The lyric video editor's tools: Your style's own (text, photos, shape) and the ones every look
/// has (length, fix lyrics).

/// The tools in the bar at the foot, CapCut style, kept few so nothing scrolls: Looks first, then
/// Text, Photos and Shape (Your style; Photos has Text and Photos), then the ones every look has.
enum LyricTool: String, CaseIterable, Identifiable {
    case look, text, photos, shape, length, fix, sound

    var id: String { rawValue }

    /// Photos has this one too.
    var photo: Bool { self == .text || self == .photos }

    /// The tools a look has.
    static func of(_ look: LyricVideoLook) -> [LyricTool] {
        allCases.filter { t in
            switch look {
            case .custom: return true
            case .photos: return !t.custom || t.photo
            default: return !t.custom
            }
        }
    }

    var custom: Bool {
        switch self {
        case .text, .photos, .shape: return true
        case .look, .length, .fix, .sound: return false
        }
    }

    var icon: String {
        switch self {
        case .look: return "square.grid.2x2"
        case .text: return "textformat"
        case .photos: return "photo.on.rectangle"
        case .shape: return "crop"
        case .length: return "timer"
        case .fix: return "pencil"
        case .sound: return "speaker.wave.2"
        }
    }

    var label: String {
        switch self {
        case .look: return String(localized: "Looks")
        case .text: return String(localized: "Text")
        case .photos: return String(localized: "Photos")
        case .shape: return String(localized: "Shape")
        case .length: return String(localized: "Length")
        case .fix: return String(localized: "Lyrics")
        case .sound: return String(localized: "Sound")
        }
    }
}

/// What a panel shows; Text has the first four as tabs, Fix lyrics the last two one above the other.
enum LyricPart: String, CaseIterable, Identifiable {
    case animation, font, colour, effect, photos, shape, length, timing, words

    var id: String { rawValue }

    static let textTabs: [LyricPart] = [.animation, .font, .colour, .effect]

    var label: String {
        switch self {
        case .animation: return String(localized: "Animation")
        case .font: return String(localized: "Font")
        case .colour: return String(localized: "Colour")
        case .effect: return String(localized: "Effect")
        case .photos: return String(localized: "Photos")
        case .shape: return String(localized: "Shape")
        case .length: return String(localized: "Length")
        case .timing: return String(localized: "Timing")
        case .words: return String(localized: "Words")
        }
    }
}

/// The bar at the foot: each tool an icon over its name, the one open lit. They share the width
/// when they fit, and scroll sideways when they do not. Tapping the open one closes it.
struct LyricToolBar: View {
    @Environment(\.palette) private var palette
    @ObservedObject var session: LyricVideoSession

    private static let itemW: CGFloat = 58

    var body: some View {
        let tools = LyricTool.of(session.look)
        GeometryReader { geo in
            // Seven or fewer always share the width, so the bar never hides one; more than that
            // scroll, with half of one peeking out at the edge.
            let fits = tools.count <= 7 || Self.itemW * CGFloat(tools.count) <= geo.size.width
            let w = fits ? geo.size.width / CGFloat(tools.count)
                : geo.size.width / (floor(geo.size.width / Self.itemW) - 0.5)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    // Narrow slots (small phones, big text) get smaller names.
                    ForEach(tools) { t in item(t, width: w, labelSize: w < 56 ? 10 : 11) }
                }
            }
            .scrollDisabled(fits)
        }
        .frame(height: 62)
        .padding(.vertical, 6)
        .background(palette.surfaceHigh)
    }

    private func item(_ t: LyricTool, width: CGFloat, labelSize: CGFloat) -> some View {
        let on = t == session.tool
        return Button { session.tool = on ? nil : t } label: {
            VStack(spacing: 3) {
                Image(systemName: t.icon)
                    .font(.system(size: 19))
                    .foregroundStyle(on ? palette.onAccent : palette.onSurfaceVariant)
                    .frame(width: 48, height: 30)
                    .background(on ? palette.accent : Color.clear, in: Capsule())
                Text(t.label)
                    .font(.system(size: labelSize, weight: on ? .bold : .medium))
                    .foregroundStyle(on ? palette.accent : palette.onSurfaceVariant)
                    .lineLimit(1)
            }
            .frame(width: width)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A choice: a rounded chip, filled when picked.
struct LyricChoice: View {
    @Environment(\.palette) private var palette
    let label: String
    let selected: Bool
    var font: Font? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(font ?? .system(size: 14, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? palette.onAccent : palette.onSurface)
                .lineLimit(1)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(selected ? palette.accent : palette.surfaceHigh, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct LyricLabel: View {
    @Environment(\.palette) private var palette
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .bold))
            .tracking(1.5)
            .foregroundStyle(palette.accent)
    }
}

struct LyricHint: View {
    @Environment(\.palette) private var palette
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(palette.onSurfaceVariant)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Chips that wrap onto as many rows as they need.
struct LyricChips: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width {
                y += row + spacing
                x = 0
                row = 0
            }
            x += s.width + spacing
            widest = max(widest, x - spacing)
            row = max(row, s.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX {
                y += row + spacing
                x = bounds.minX
                row = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            row = max(row, s.height)
        }
    }
}

/// The open tool's choices.
struct LyricToolPanel: View {
    @Environment(\.palette) private var palette
    @ObservedObject var session: LyricVideoSession
    let data: LyricVideoData
    let tool: LyricTool

    @State private var tab: LyricPart = .animation

    private var text: TextLook { session.text }

    /// Text keeps its four parts in tabs (Photos has only Animation, so no tabs); Fix lyrics has
    /// the timing above the lines.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch tool {
            case .text:
                if session.look == .photos {
                    part(.animation)
                } else {
                    tabs
                    part(tab).padding(.top, 14)
                }
            case .photos: part(.photos)
            case .shape: part(.shape)
            case .length: part(.length)
            case .fix:
                LyricLabel(text: String(localized: "Timing"))
                part(.timing).padding(.top, 10)
                LyricLabel(text: String(localized: "Words")).padding(.top, 18)
                part(.words).padding(.top, 10)
            // Looks and Sound are laid out by the screen.
            case .look, .sound: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Tabs across the panel: the open one in the theme colour with a bar under it.
    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(LyricPart.textTabs) { p in
                let on = p == tab
                Button { tab = p } label: {
                    VStack(spacing: 6) {
                        Text(p.label)
                            .font(.system(size: 14, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? palette.accent : palette.onSurfaceVariant)
                            .lineLimit(1)
                        Capsule()
                            .fill(on ? palette.accent : Color.clear)
                            .frame(width: 28, height: 3)
                    }
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func part(_ p: LyricPart) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch p {
            case .animation: animation
            case .font: fonts
            case .colour: colours
            case .effect: effects
            case .photos: LyricPhotoStrip(session: session)
            case .shape: shapes
            case .length: lengths
            case .timing: timing
            case .words: LyricWordsPanel(session: session, data: data)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func setText(_ change: (inout TextLook) -> Void) {
        var t = session.text
        change(&t)
        session.change(text: t)
    }

    @ViewBuilder private var animation: some View {
        if session.look == .photos {
            LyricChips {
                ForEach(LyricTextStyle.simple) { s in
                    LyricChoice(label: s.name, selected: s == session.simple) { session.change(simple: s) }
                }
            }
        } else {
            styleAnimation
        }
    }

    private var styleAnimation: some View {
        VStack(alignment: .leading, spacing: 10) {
            LyricChips {
                ForEach(LyricTextStyle.allCases) { s in
                    LyricChoice(label: s.name, selected: s == text.style) { setText { $0.style = s } }
                }
            }
            LyricLabel(text: String(localized: "Speed"))
            LyricChips {
                ForEach(TextPace.allCases) { p in
                    LyricChoice(label: p.name, selected: p == text.pace) { setText { $0.pace = p } }
                }
            }
        }
    }

    private var fonts: some View {
        // Each font shows the song's own words, so the choice is what the video will say.
        let sample = String((data.lines.first?.text ?? "").prefix(18)).trimmingCharacters(in: .whitespaces)
        let shown = sample.isEmpty ? "Blazify" : sample
        return VStack(alignment: .leading, spacing: 10) {
            LyricLabel(text: String(localized: "Size"))
            LyricSizeRow(session: session)
            LyricHint(text: String(localized: "Drag the words to move them. Pinch or use A− and A+ to resize."))
            LyricLabel(text: String(localized: "Font"))
            LyricChips {
                ForEach(LyricFont.allCases.filter(\.available)) { f in
                    LyricChoice(label: f == .auto ? String(localized: "Auto") : shown, selected: f == text.font,
                                font: f.font(15).map { Font($0) }) { setText { $0.font = f } }
                }
            }
            LyricHint(text: String(localized: "Auto uses the animation's own font."))
        }
    }

    private var colours: some View {
        VStack(alignment: .leading, spacing: 10) {
            LyricLabel(text: String(localized: "Words"))
            LyricDots(colors: [0xFFFFFF, 0x111111] + session.colours + [0xFFA726], selected: text.color,
                      auto: data.color.rgb) { c in setText { $0.color = c } }
            LyricLabel(text: String(localized: "Highlight"))
            LyricDots(colors: [lyricAutoColor] + session.colours + [0xFFFFFF, 0xFFA726, 0xFF5C93],
                      selected: text.highlight, auto: data.color.rgb) { c in setText { $0.highlight = c } }
        }
    }

    private var effects: some View {
        VStack(alignment: .leading, spacing: 10) {
            LyricChips {
                ForEach(TextEffect.allCases) { e in
                    LyricChoice(label: e.name, selected: e == text.effect) { setText { $0.effect = e } }
                }
            }
            LyricHint(text: String(localized: "Makes the words easy to read on busy photos."))
        }
    }

    private var shapes: some View {
        HStack(spacing: 10) {
            ForEach(VideoShape.allCases) { s in
                let on = s == text.shape
                Button { setText { $0.shape = s } } label: {
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(on ? palette.onAccent : palette.onSurfaceVariant, lineWidth: 2)
                            .frame(width: 40 * LV.W / s.h, height: 40)
                            .frame(height: 44)
                        Text("\(s.name) · \(s.ratio)")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(on ? palette.onAccent : palette.onSurface)
                            .lineLimit(1)
                        Text(s.use)
                            .font(.system(size: 11))
                            .foregroundStyle(on ? palette.onAccent : palette.onSurfaceVariant)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(on ? palette.accent : palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var lengths: some View {
        VStack(alignment: .leading, spacing: 10) {
            LyricChips {
                // Opened from the lyrics screen's button there are no picked lines to offer.
                ForEach(ClipLength.allCases.filter { !(session.request.direct && $0 == .picked) }) { l in
                    let name: String = {
                        switch l {
                        case .picked: return String(localized: "Lines you picked")
                        case .custom: return String(localized: "Choose part")
                        default: return String(format: String(localized: "%lld s"), l.rawValue)
                        }
                    }()
                    LyricChoice(label: name, selected: l == session.edits.length) {
                        var e = session.edits
                        // Choose part starts from the part the video has now.
                        if l == .custom, e.to <= e.from {
                            e.from = data.songStart
                            e.to = data.songEnd
                        }
                        e.length = l
                        session.change(edits: e)
                    }
                }
            }
            if session.edits.length == .custom {
                LyricRangePanel(session: session, data: data)
            } else {
                LyricHint(text: String(localized: "Longer videos take a little longer to make."))
            }
        }
    }

    private var timing: some View {
        let shift = session.edits.shift
        func move(_ by: Double) {
            var e = session.edits
            e.shift = min(max(((shift + by) * 10).rounded() / 10, -ClipEdits.shiftMax), ClipEdits.shiftMax)
            session.change(edits: e)
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                LyricChoice(label: "− " + String(localized: "Earlier"), selected: false) { move(ClipEdits.shiftStep) }
                Text(String(format: String(localized: "%@ s"), String(format: "%+.1f", -shift)))
                    .font(.system(size: 16, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(palette.onSurface)
                LyricChoice(label: String(localized: "Later") + " +", selected: false) { move(-ClipEdits.shiftStep) }
            }
            HStack {
                LyricHint(text: String(localized: "Words coming too early or too late? Move them until they match the song."))
                if shift != 0 {
                    Button("Reset") {
                        var e = session.edits
                        e.shift = 0
                        session.change(edits: e)
                    }
                    .tint(palette.accent)
                }
            }
        }
    }
}

/// Colour dots; the song's own colour shows with an A.
struct LyricDots: View {
    @Environment(\.palette) private var palette
    let colors: [UInt32]
    let selected: UInt32
    let auto: UInt32
    let onPick: (UInt32) -> Void

    var body: some View {
        LyricChips(spacing: 10) {
            ForEach(Array(unique.enumerated()), id: \.offset) { _, c in
                let on = c == selected
                let shown = c == lyricAutoColor ? auto : c
                Button { onPick(c) } label: {
                    ZStack {
                        Circle().fill(Color(uiColor: UIColor(rgb: shown)))
                            .padding(on ? 5 : 3)
                        Circle().stroke(on ? palette.accent : palette.onSurfaceVariant.opacity(0.4), lineWidth: on ? 3 : 1)
                        if c == lyricAutoColor {
                            Text("A")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(LyricColours.isLight(shown) ? .black : .white)
                        }
                    }
                    .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(c == lyricAutoColor ? String(localized: "From the song") : "#" + String(c, radix: 16)))
            }
        }
    }

    private var unique: [UInt32] {
        var out: [UInt32] = []
        for c in colors where !out.contains(c) { out.append(c) }
        return out
    }
}

/// The lines, each tappable to fix its words.
struct LyricWordsPanel: View {
    @Environment(\.palette) private var palette
    @ObservedObject var session: LyricVideoSession
    let data: LyricVideoData
    @State private var editing: Int?
    @State private var value = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LyricHint(text: String(localized: "Tap a line to fix a word."))
            ForEach(Array(data.lines.enumerated()), id: \.offset) { j, line in
                if data.entryIndex.indices.contains(j) {
                    let fixed = session.edits.texts[data.entryIndex[j]] != nil
                    Button {
                        value = line.text
                        editing = j
                    } label: {
                        HStack {
                            Text(line.text)
                                .font(.system(size: 15))
                                .foregroundStyle(palette.onSurface)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "pencil")
                                .foregroundStyle(fixed ? palette.accent : palette.onSurfaceVariant)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(palette.surfaceHigh, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .alert(String(localized: "Fix this line"), isPresented: Binding(get: { editing != nil },
                                                                       set: { if !$0 { editing = nil } })) {
            TextField("", text: $value)
            Button("Save") {
                let t = value.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                if let j = editing, data.entryIndex.indices.contains(j), !t.isEmpty {
                    var e = session.edits
                    e.texts[data.entryIndex[j]] = t
                    session.change(edits: e)
                }
                editing = nil
            }
            if let j = editing, data.entryIndex.indices.contains(j), session.edits.texts[data.entryIndex[j]] != nil {
                Button(String(localized: "Original")) {
                    var e = session.edits
                    e.texts[data.entryIndex[j]] = nil
                    session.change(edits: e)
                    editing = nil
                }
            }
            Button("Cancel", role: .cancel) { editing = nil }
        }
    }
}

/// The photos in the order they show, the add button first. Hold one and drag it sideways
/// to move it; the cross takes it out. Filters, dark edges and film grain below.
struct LyricPhotoStrip: View {
    @Environment(\.palette) private var palette
    @ObservedObject var session: LyricVideoSession
    @State private var items: [PhotosPickerItem] = []
    @State private var dragging: String?
    @State private var dragX: CGFloat = 0
    @State private var startIndex: Int?

    private let step: CGFloat = 64 + 8

    var body: some View {
        let text = session.text
        VStack(alignment: .leading, spacing: 10) {
            LyricHint(text: session.look == .photos
                      ? String(format: String(localized: "Add up to %lld. Each one gets an equal share of the video, with just the words on top."), PhotoSet.maxPhotos)
                      : String(format: String(localized: "Add up to %lld. They change on the song's beat."), PhotoSet.maxPhotos))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if session.photos.count < PhotoSet.maxPhotos {
                        PhotosPicker(selection: $items, maxSelectionCount: PhotoSet.maxPhotos - session.photos.count,
                                     matching: .images) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12).fill(palette.surfaceHigh)
                                if session.addingPhotos {
                                    ProgressView().tint(palette.accent)
                                } else {
                                    Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
                                        .foregroundStyle(palette.onSurfaceVariant)
                                }
                            }
                            .frame(width: 64, height: 96)
                        }
                        .disabled(session.addingPhotos)
                        .accessibilityLabel(Text("Add photos"))
                    }
                    ForEach(Array(session.photos.ids.enumerated()), id: \.element) { i, id in
                        thumb(i, id)
                    }
                }
            }
            if session.photos.count > 1 {
                LyricHint(text: String(localized: "Hold a photo and drag it to change the order."))
            }
            LyricLabel(text: String(localized: "Filter"))
            LyricChips {
                ForEach(PhotoFilter.allCases) { f in
                    LyricChoice(label: f.name, selected: f == text.filter) { set { $0.filter = f } }
                }
            }
            LyricChips {
                LyricChoice(label: String(localized: "Dark edges"), selected: text.vignette) { set { $0.vignette.toggle() } }
                LyricChoice(label: String(localized: "Film grain"), selected: text.grain) { set { $0.grain.toggle() } }
            }
        }
        .onChange(of: items) {
            let picked = items
            guard !picked.isEmpty else { return }
            items = []
            Task { await session.addPhotos(picked) }
        }
    }

    private func set(_ change: (inout TextLook) -> Void) {
        var t = session.text
        change(&t)
        session.change(text: t)
    }

    private func thumb(_ i: Int, _ id: String) -> some View {
        let lifted = dragging == id
        return ZStack(alignment: .topTrailing) {
            Image(uiImage: session.photos.images[i]).resizable().scaledToFill()
                .frame(width: 64, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(lifted ? palette.accent : .clear, lineWidth: 2))
            Button { session.removePhoto(at: i) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.black.opacity(0.6), in: Circle())
            }
            .padding(4)
            .accessibilityLabel(Text("Remove photo"))
        }
        .offset(x: lifted ? dragX : 0)
        .zIndex(lifted ? 1 : 0)
        .gesture(
            LongPressGesture(minimumDuration: 0.3)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .onChanged { value in
                    guard case .second(true, let drag?) = value,
                          let at = session.photos.ids.firstIndex(of: id) else { return }
                    if dragging != id {
                        dragging = id
                        startIndex = at
                    }
                    let from = startIndex ?? at
                    dragX = drag.translation.width - CGFloat(at - from) * step
                    if dragX > step / 2, at < session.photos.count - 1 {
                        session.movePhoto(from: at, to: at + 1)
                    } else if dragX < -step / 2, at > 0 {
                        session.movePhoto(from: at, to: at - 1)
                    }
                }
                .onEnded { _ in
                    dragging = nil
                    dragX = 0
                }
        )
    }
}

extension LyricVideoSession {
    /// The photos chosen in the picker, read and added after the ones already there.
    func addPhotos(_ items: [PhotosPickerItem]) async {
        var loaded: [(id: String, data: Data)] = []
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) {
                loaded.append((item.itemIdentifier ?? UUID().uuidString, data))
            }
        }
        await addPhotos(loaded)
    }
}
