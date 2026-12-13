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

/// The lyric video screen's state: the step it is on, what the person has chosen (with
/// Undo), the looks' stills and the videos being made.
@MainActor
final class LyricVideoSession: ObservableObject {
    enum Step: Equatable {
        case loading, noTiming, pick, making(String), done(URL, CGFloat), failed
    }

    /// One state to go back to.
    struct Snap {
        let text: TextLook
        let edits: ClipEdits
        let photos: PhotoSet
        let simple: LyricTextStyle
        let photoPlace: TextPlace
    }

    let request: LyricVideoRequest
    @Published var step: Step = .loading
    @Published var data: LyricVideoData?
    @Published var look: LyricVideoLook = .cover { didSet { if look != oldValue { lookChanged() } } }
    /// The tool open over the bar at the foot; none open gives the preview all the room.
    @Published var tool: LyricTool? = .look
    @Published private(set) var text = TextLook()
    @Published private(set) var edits = ClipEdits()
    @Published private(set) var photos: PhotoSet = .none
    /// The text animation for Photos.
    @Published private(set) var simple: LyricTextStyle = .karaoke
    /// Where Photos' words sit and how big, moved and sized on the preview.
    @Published private(set) var photoPlace = TextPlace.photoStart
    /// Photos picked with none yet: the photo picker opens straight away.
    @Published var pickPhotos = false
    @Published private(set) var history: [Snap] = []
    @Published var addingPhotos = false
    @Published var withSound = true
    /// True once the song's sound is in and its beats found: previews then change on the beat.
    @Published var beatsReady = false
    /// Colours that suit the photos (or the cover), for the Colour tool.
    @Published var colours: [UInt32] = []
    // Keyed by the video's id, so each look and choice has its own still and file.
    @Published var previews: [String: UIImage] = [:]
    @Published var made: Set<String> = []
    @Published private(set) var renders: [String: LyricRender] = [:]
    private var ahead: Task<Void, Never>?
    private var reloading: Task<Void, Never>?
    private var stillTask: Task<Void, Never>?
    private var lastChange = Date.distantPast
    /// The saved style is read once, before anything is kept over it.
    private var restored = false
    private var keeping: Task<Void, Never>?

    init(request: LyricVideoRequest) {
        self.request = request
        // Opened straight from the lyrics screen: start on choosing the part of the song.
        if request.direct,
           let c = LyricClip.of(request.lines, selected: request.selected, duration: request.duration) {
            edits = ClipEdits(length: .custom, from: c.start, to: c.end)
            tool = .length
        }
    }

    func specOf(_ l: LyricVideoLook) -> LyricSpec {
        switch l {
        case .custom: return LyricSpec(look: l, text: text, photos: photos)
        case .photos: return LyricSpec(look: l, text: TextLook.photo(simple, text, place: photoPlace), photos: photos)
        default: return LyricSpec(look: l)
        }
    }

    var spec: LyricSpec { specOf(look) }

    // MARK: Choices, with Undo

    /// Each change keeps the one before, except changes that come quickly one after another
    /// (a drag, a pinch) count as one.
    func change(text: TextLook? = nil, edits: ClipEdits? = nil, photos: PhotoSet? = nil,
                simple: LyricTextStyle? = nil, photoPlace: TextPlace? = nil) {
        let t = text ?? self.text, e = edits ?? self.edits, p = photos ?? self.photos, s = simple ?? self.simple
        let pp = photoPlace ?? self.photoPlace
        if t == self.text, e == self.edits, p === self.photos, s == self.simple, pp == self.photoPlace { return }
        let now = Date()
        if now.timeIntervalSince(lastChange) > 0.7 {
            history.append(Snap(text: self.text, edits: self.edits, photos: self.photos, simple: self.simple,
                                photoPlace: self.photoPlace))
            if history.count > 40 { history.removeFirst() }
        }
        lastChange = now
        apply(Snap(text: t, edits: e, photos: p, simple: s, photoPlace: pp))
    }

    func undo() {
        guard let s = history.popLast() else { return }
        lastChange = .distantPast
        apply(s)
    }

    private func apply(_ s: Snap) {
        let editsChanged = s.edits != edits
        let photosChanged = s.photos !== photos
        text = s.text
        edits = s.edits
        photos = s.photos
        simple = s.simple
        photoPlace = s.photoPlace
        keepStyle()
        if editsChanged { reload() }
        if photosChanged { refreshColours() }
        customChanged()
    }

    /// The words' style, place and size are kept as they change, a moment after the last change.
    private func keepStyle() {
        guard restored else { return }
        keeping?.cancel()
        keeping = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard let self, !Task.isCancelled else { return }
            TextLook.keepStyle(self.text, simple: self.simple, photoPlace: self.photoPlace)
        }
    }

    private func lookChanged() {
        // A tool the new look does not have closes.
        if let t = tool, !LyricTool.of(look).contains(t) { tool = nil }
        scheduleAhead()
    }

    /// A look card tapped. Photos with none yet goes straight to choosing them.
    func choose(_ l: LyricVideoLook) {
        look = l
        if l == .photos, photos.images.isEmpty, !addingPhotos { pickPhotos = true }
    }

    // MARK: Loading

    func start() async {
        guard data == nil, step == .loading else { return }
        // The style kept from last time.
        if let kept = TextLook.kept { text = kept }
        if let s = TextLook.keptSimple { simple = s }
        if let p = TextLook.keptPhotoPlace { photoPlace = p }
        restored = true
        if let l = TextLook.keptLook { look = l }
        reload()
    }

    /// The video's data, again whenever its length, timing or words change. The sound and its
    /// beats are fetched only when the stretch of the song changes.
    private func reload() {
        reloading?.cancel()
        let e = edits
        reloading = Task {
            let old = data
            if old != nil { try? await Task.sleep(nanoseconds: 350_000_000) }
            guard !Task.isCancelled else { return }
            guard let d = await LyricVideoMaker.load(request, edits: e), !Task.isCancelled else {
                if old == nil, !Task.isCancelled { step = LyricClip.synced(request.lines) ? .failed : .noTiming }
                return
            }
            let moved = old == nil || old!.songStart != d.songStart || old!.songEnd != d.songEnd
            for r in renders.values { r.task?.cancel() }
            renders = [:]
            made = []
            previews = [:]
            if moved { beatsReady = false }
            data = d
            if step == .loading { step = .pick }
            // Each still is a real frame, partway through the first line.
            let specs = LyricVideoLook.allCases.map { specOf($0) }
            previews.merge(await LyricVideoSession.stills(d, specs)) { _, new in new }
            for sp in specs where LyricVideoMaker.ready(d, spec: sp) != nil { made.insert(sp.id) }
            refreshColours()
            scheduleAhead()
            if moved {
                // The song is fetched while the person chooses, so the preview changes on the beat.
                _ = try? await LyricVideoMaker.prepare(d)
                guard !Task.isCancelled else { return }
                for k in previews.keys where k.hasPrefix("custom") || k.hasPrefix("photos") { previews[k] = nil }
                beatsReady = true
                customChanged()
            }
        }
    }

    nonisolated static func stills(_ d: LyricVideoData, _ specs: [LyricSpec]) async -> [String: UIImage] {
        let t = d.stillTime
        return await Task.detached(priority: .userInitiated) { () -> [String: UIImage] in
            var out: [String: UIImage] = [:]
            for sp in specs { out[sp.id] = LyricScenes.still(LyricVideoMaker.scene(d, sp), t, height: 432) }
            return out
        }.value
    }

    /// Your style's and Photos' stills follow every choice.
    private func customChanged() {
        guard let d = data else { return }
        let specs = [specOf(.custom), specOf(.photos)].filter { previews[$0.id] == nil }
        if look == .custom || look == .photos { scheduleAhead() }
        guard !specs.isEmpty else { return }
        stillTask?.cancel()
        stillTask = Task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            let still = await LyricVideoSession.stills(d, specs)
            previews.merge(still) { _, new in new }
            for sp in specs where LyricVideoMaker.ready(d, spec: sp) != nil { made.insert(sp.id) }
        }
    }

    private func refreshColours() {
        guard let d = data else { return }
        let p = photos
        Task { colours = await LyricVideoMaker.colours(d, p) }
    }

    // MARK: Photos

    /// The photos picked, added after the ones already there.
    func addPhotos(_ picked: [(id: String, data: Data)]) async {
        guard !picked.isEmpty else { return }
        addingPhotos = true
        let set = await LyricVideoMaker.photos(picked, adding: photos)
        addingPhotos = false
        change(photos: set)
        if look != .photos { look = .custom }
        tool = .photos
    }

    func removePhoto(at i: Int) {
        guard photos.images.indices.contains(i) else { return }
        change(photos: photos.removing(at: i))
    }

    func movePhoto(from: Int, to: Int) {
        guard photos.images.indices.contains(from), photos.images.indices.contains(to), from != to else { return }
        var ids = photos.ids, images = photos.images
        ids.insert(ids.remove(at: from), at: to)
        images.insert(images.remove(at: from), at: to)
        change(photos: PhotoSet(ids: ids, images: images))
    }

    // MARK: Making

    /// The video picked starts being made a moment after it is picked, so Make usually finds
    /// it done. One left behind is stopped unless it is nearly done.
    private func scheduleAhead() {
        ahead?.cancel()
        let want = spec
        guard let d = data, step == .pick else { return }
        ahead = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let self, !Task.isCancelled else { return }
            // Also when the look picked is already made, so one left behind never holds the work.
            for (id, r) in self.renders where id != want.id && r.isActive && r.progress < 0.6 {
                r.task?.cancel()
                self.renders[id] = nil
            }
            if self.made.contains(want.id) { return }
            _ = self.render(d, want)
        }
    }

    func render(_ d: LyricVideoData, _ sp: LyricSpec) -> LyricRender {
        // A finished one is kept only while its file is: tidying after a newer video may have
        // deleted it.
        if let r = renders[sp.id], !r.failed, r.task != nil,
           r.file.map({ FileManager.default.fileExists(atPath: $0.path) }) ?? true { return r }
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
        // The last style is kept for the next video.
        TextLook.keep(look, text, simple: simple)
        UIApplication.shared.isIdleTimerDisabled = true
        let r = render(d, sp)
        step = .making(sp.id)
        Task {
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            do {
                let file = try await r.task!.value
                made.insert(sp.id)
                step = .done(withSound ? file : try await LyricVideoMaker.withoutSound(file), sp.frameH)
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
        reloading?.cancel()
        for r in renders.values where r.isActive { r.task?.cancel() }
        UIApplication.shared.isIdleTimerDisabled = false
    }
}
