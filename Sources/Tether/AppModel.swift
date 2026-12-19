import AppKit
import Combine
import SwiftUI

/// Wires the camera, renderer, LUTs and session together, and owns UI state.
@MainActor
final class AppModel: ObservableObject {
    let camera = CameraController()
    let session = SessionStore()
    let naming = Naming()
    let handoff = Handoff()
    let client = ClientDisplay()
    let stack = FocusStack()
    let luts = LUTStore()
    let renderer = FrameRenderer()

    let updater = Updater()
    let liveCanvas = CanvasHandle()
    let reviewCanvas = CanvasHandle()

    @Published var showGrid = UserDefaults.standard.bool(forKey: "showGrid") {
        didSet { UserDefaults.standard.set(showGrid, forKey: "showGrid") }
    }
    @Published private(set) var zoom: CGFloat = 1
    /// The camera setting whose scrubber is open, if any.
    @Published var activeSetting: SettingKind?
    /// Waiting for a click on a gray card in live view.
    @Published private(set) var pickingGrayCard = false
    /// Adjusting white balance from a gray card.
    @Published private(set) var balancing = false
    /// Focusing from a click, or nudging focus.
    @Published private(set) var focusing = false
    /// Show each new photo as soon as it downloads: the strobe loop of shoot, look, adjust, shoot again.
    @Published var reviewAfterShot = UserDefaults.standard.bool(forKey: "reviewAfterShot") {
        didSet { UserDefaults.standard.set(reviewAfterShot, forKey: "reviewAfterShot") }
    }

    // Exposure checks
    @Published var showHistogram = UserDefaults.standard.bool(forKey: "showHistogram") {
        didSet { UserDefaults.standard.set(showHistogram, forKey: "showHistogram"); renderer.setHistogram(showHistogram); refreshReview() }
    }
    @Published var showClipping = UserDefaults.standard.bool(forKey: "showClipping") {
        didSet { UserDefaults.standard.set(showClipping, forKey: "showClipping"); renderer.setClipping(showClipping); refreshReview() }
    }
    /// Live view turned clockwise, for shooting with the camera on its side.
    @Published var rotation = Rotation(rawValue: UserDefaults.standard.integer(forKey: "rotation")) ?? .none {
        didSet {
            UserDefaults.standard.set(rotation.rawValue, forKey: "rotation")
            renderer.setRotation(rotation)
        updater.onMessage = { [weak self] in self?.show($0) }
        updater.isBusy = { [weak self] in
            guard let self else { return false }
            return self.stack.isRunning || self.session.shots.contains { $0.downloading }
        }
            liveCanvas.view?.showMarker(at: nil, color: nil)
        }
    }
    @Published var showReadout = UserDefaults.standard.bool(forKey: "showReadout") {
        didSet { UserDefaults.standard.set(showReadout, forKey: "showReadout"); if !showReadout { readout = nil } }
    }
    @Published private(set) var liveHistogram: Histogram?
    @Published private(set) var reviewHistogram: Histogram?
    /// The color under the pointer, and where to draw it (in the picture area's coordinates).
    @Published private(set) var readout: (rgb: (Int, Int, Int), at: CGPoint)?
    private var hoverPoint: CGPoint?
    private var reviewImageBase: CGImage?
    /// The size of the photo under review, for fitting guides to it.
    var reviewSize: CGSize? { reviewImageBase.map { CGSize(width: $0.width, height: $0.height) } }

    var histogram: Histogram? { session.selectedID == nil ? liveHistogram : reviewHistogram }

    // Overlays
    @Published var showGhost = false { didSet { updateGhost() } }
    @Published var ghostOpacity = UserDefaults.standard.object(forKey: "ghostOpacity") as? Double ?? 0.4 {
        didSet { UserDefaults.standard.set(ghostOpacity, forKey: "ghostOpacity"); liveCanvas.view?.ghostOpacity = Float(ghostOpacity) }
    }
    /// The shot the ghost shows; nil means the latest shot.
    @Published private(set) var pinnedShotID: String? { didSet { updateGhost() } }
    @Published var cropRatio = CropRatio(rawValue: UserDefaults.standard.string(forKey: "cropRatio") ?? "") ?? .none {
        didSet { UserDefaults.standard.set(cropRatio.rawValue, forKey: "cropRatio") }
    }
    @Published var marginGuide = UserDefaults.standard.integer(forKey: "marginGuide") {
        didSet { UserDefaults.standard.set(marginGuide, forKey: "marginGuide") }
    }
    @Published var showTemplate = false { didSet { updateTemplate() } }
    @Published private(set) var hasTemplate = OverlayTemplate.load() != nil
    private var ghostShownFor: String?

    var anyOverlay: Bool { showGrid || showGhost || cropRatio != .none || marginGuide > 0 || showTemplate }

    /// The focus stack panel is open.
    @Published var showStackPanel = false

    /// The control column at the left and the film strip at the right can each be hidden, like an app's sidebars.
    @Published var showControls = UserDefaults.standard.object(forKey: "showControls") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showControls, forKey: "showControls") }
    }
    @Published var showStrip = UserDefaults.standard.object(forKey: "showStrip") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showStrip, forKey: "showStrip") }
    }
    private var downloadWaiter: CheckedContinuation<Void, Never>?
    @Published var peaking = UserDefaults.standard.bool(forKey: "peaking") {
        didSet { UserDefaults.standard.set(peaking, forKey: "peaking"); applyPeaking() }
    }
    @Published var peakingColor = PeakingColor(rawValue: UserDefaults.standard.string(forKey: "peakingColor") ?? "") ?? .green {
        didSet { UserDefaults.standard.set(peakingColor.rawValue, forKey: "peakingColor"); applyPeaking() }
    }
    private var latestJPEG: Data?
    @Published private(set) var liveThumb: CGImage?
    @Published private(set) var flash = false
    @Published private(set) var toast: String?

    private var frameCount = 0
    private var toastTask: Task<Void, Never>?
    private var reviewToken = 0
    private var bag = Set<AnyCancellable>()
    private var keyMonitor: Any?

    init() {
        session.grader = { [renderer] in renderer.grade($0) }
        renderer.setRotation(rotation)

        camera.destinationFolder = { [weak self, session] in
            MainActor.assumeIsolated { self?.stack.folder ?? self?.shootFolder ?? session.folder }
        }
        camera.fileName = { [weak self] name, folder in
            MainActor.assumeIsolated { self?.naming.fileName(for: name, in: folder) ?? name }
        }
        camera.onFrame = { [weak self] jpeg in
            guard let self else { return }
            self.latestJPEG = jpeg
            self.renderer.renderLive(jpeg) { image, histogram, clean in
                self.liveCanvas.view?.image = image
                if let clean, self.session.selectedID == nil { self.client.image = clean }
                if let histogram, self.frameCount % 2 == 0 { self.liveHistogram = histogram }
                if self.frameCount % 5 == 0, self.session.selectedID == nil { self.updateReadout() }
                self.frameCount += 1
                if self.frameCount % 6 == 0 { self.liveThumb = image }
            }
        }
        camera.onDownloadBegan = { [session] in session.downloadBegan($0) }
        camera.onDownloaded = { [weak self, session] url in
            session.downloaded(url)
            do { try self?.handoff.copyToDrop(url) } catch {
                self?.show("Couldn't copy \(url.lastPathComponent) to the drop folder: \(error.localizedDescription)")
            }
            if let self, self.reviewAfterShot, !self.stack.isRunning {
                let id = (url.lastPathComponent as NSString).deletingPathExtension
                withAnimation(.smooth(duration: 0.25)) { session.selectedID = id }
            }
            self?.downloadWaiter?.resume()
            self?.downloadWaiter = nil
        }
        camera.onDownloadFailed = { [session] in session.downloadFailed($0) }
        camera.onError = { [weak self] in self?.show($0) }
        camera.onLowBattery = { [weak self] percent in
            self?.show("Camera battery at \(percent)%. Swap or charge it soon.")
        }

        liveCanvas.onClick = { [weak self] point in self?.focus(at: point) }
        // The ghost follows the latest shot unless one is pinned.
        session.$shots
            .map { $0.last(where: { !$0.files.isEmpty })?.id }
            .removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateGhost() } }
            .store(in: &bag)
        applyPeaking()
        renderer.setHistogram(showHistogram)
        renderer.setClipping(showClipping)

        luts.onError = { [weak self] in self?.show($0) }
        luts.onChange = { [weak self] cube in
            guard let self else { return }
            self.renderer.setLUT(cube)
            self.session.regradeThumbnails()
            self.ghostShownFor = nil
            self.updateGhost()
            self.loadReview()
        }

        // When the camera goes away, don't leave a frozen frame on screen or in the strip.
        camera.$state
            .removeDuplicates()
            .sink { [weak self] state in
                guard let self, case .live = state else {
                    self?.stack.stop()
                    self?.stack.reset()   // focus marks mean nothing after a reconnect
                    self?.cancelGrayCard()
                    self?.latestJPEG = nil
                    self?.liveThumb = nil
                    self?.liveCanvas.view?.image = nil
                    return
                }
            }
            .store(in: &bag)

        session.$selectedID
            .removeDuplicates()
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.loadReview() }
            }
            .store(in: &bag)

        // Forward nested changes so views observing the model refresh.
        camera.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        stack.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        naming.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        handoff.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        client.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        client.$isOpen.sink { [weak self] open in
            self?.renderer.setClean(open)
            if open { DispatchQueue.main.async { self?.loadReview() } }
        }.store(in: &bag)
        session.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        luts.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
    }

    func start() {
        luts.activate()
        #if DEBUG
        // Debug builds only: TETHER_DEBUG_LOAD=<folder> fills the strip with existing photos, for UI work without a camera.
        if let path = ProcessInfo.processInfo.environment["TETHER_DEBUG_LOAD"] {
            let files = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)) ?? []
            files.filter { !$0.lastPathComponent.hasPrefix(".") }.sorted { $0.path < $1.path }.forEach(session.downloaded)
        }
        #endif
        camera.start()
        installKeys()
        updater.checkAtLaunch()
    }

    // MARK: Actions

    func capture() {
        guard camera.isLive else { return }
        if session.selectedID != nil {
            withAnimation(.smooth(duration: 0.25)) { session.selectedID = nil }
        }
        camera.capture()
        withAnimation(.smooth(duration: 0.25)) { session.expectShot() }
        flash = true
        withAnimation(.easeOut(duration: 0.25)) { flash = false }
    }

    /// Moves the open setting one step (↑ = up the list, ↓ = down).
    func stepSetting(_ delta: Int) {
        guard let kind = activeSetting, let state = camera.settings[kind], !state.options.isEmpty else { return }
        let index = state.options.firstIndex(of: state.current)
            ?? state.options.indices.min { abs(Int64(state.options[$0]) - Int64(state.current)) < abs(Int64(state.options[$1]) - Int64(state.current)) }
            ?? 0
        let next = min(max(index + delta, 0), state.options.count - 1)
        camera.set(kind, to: state.options[next])
    }

    /// Nudges white balance fine-tune: x is amber (+) / blue (−), y is green (+) / magenta (−), as on the pad.
    func nudgeFineTune(x: Int, y: Int) {
        let ft = camera.fineTune
        let clamp = { (v: Int) in min(max(v, FineTune.range.lowerBound), FineTune.range.upperBound) }
        camera.setFineTune(FineTune(ab: clamp(ft.ab - x), gm: clamp(ft.gm + y)))
    }

    func toggleLock() {
        camera.setLocked(!camera.isLocked)
        if camera.isLocked { activeSetting = nil }
    }

    // MARK: Focus

    private func applyPeaking() {
        renderer.setPeaking(peaking ? peakingColor.ciColor : nil)
    }

    /// Click in live view: in MF the app focuses on that point itself; in AF modes the camera runs one-shot AF.
    func focus(at point: CGPoint) {
        guard camera.isLive, !focusing, !balancing, session.selectedID == nil else { return }
        if camera.focusLocked { show("Focus is locked (AF-L). Press F to unlock it."); return }
        focusing = true
        let view = liveCanvas.view
        view?.showMarker(at: point, color: NSColor(Theme.text).cgColor)
        let point = rotation.toCamera(point)
        Task { @MainActor in
            defer { self.focusing = false }
            do {
                if self.camera.isManualFocus {
                    if await self.zebras(at: point) {
                        self.show("The camera's zebra stripes cover that spot, so GH5 Tether can't measure focus there. Click somewhere else, or turn Zebra Pattern off on the camera.")
                        view?.showMarker(at: nil, color: nil)
                        return
                    }
                    try await self.camera.withoutFocusAssist {
                        try await ContrastAF(camera: self.camera) { [weak self] in
                            self?.latestJPEG.flatMap { Sharpness.measure($0, at: point) }
                        }.run()
                    }
                } else {
                    try await self.camera.autofocusOnce()
                    self.show("The camera focused on its own AF area. Set the focus lever to MF to focus where you click.")
                }
                view?.showMarker(at: nil, color: NSColor(Theme.accent).cgColor)
                try? await Task.sleep(nanoseconds: 900_000_000)
            } catch {
                self.show(error.localizedDescription)
            }
            view?.showMarker(at: nil, color: nil)
        }
    }

    /// The camera draws its zebras into live view, sharp whatever the focus, so they'd fool the focus search. They
    /// crawl from frame to frame while a subject on a table doesn't, so look for change at the point over 0.2 s
    /// (a quarter and a half of the stripes' cycle).
    private func zebras(at point: CGPoint) async -> Bool {
        guard let first = latestJPEG else { return false }
        var most = 0.0
        for _ in 0..<2 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            if let next = latestJPEG, let change = Sharpness.change(from: first, to: next, at: point) { most = max(most, change) }
        }
        return most > Self.zebraChange
    }

    /// Measured on a GH5: a still scene changes by 0.001 at most, a spot covered in stripes by 0.12–0.15.
    private static let zebraChange = 0.02

    /// Moves focus a little: fine by default, coarse with ⇧.
    func nudgeFocus(near: Bool, coarse: Bool) {
        guard camera.isLive, !focusing else { return }
        guard camera.isManualFocus else { show("Set the camera's focus lever to MF to move focus from here."); return }
        focusing = true
        Task { @MainActor in
            defer { self.focusing = false }
            do { try await self.camera.driveFocus(.toward(near: near, fast: coarse), seconds: coarse ? Focus.coarseSeconds : Focus.fineSeconds) }
            catch { self.show(error.localizedDescription) }
        }
    }

    func toggleExposureLock() {
        guard camera.isLive else { return }
        Task { @MainActor in
            do { try await self.camera.setExposureLock(!self.camera.exposureLocked) } catch { self.show(error.localizedDescription) }
        }
    }

    func toggleFocusLock() {
        guard camera.isLive else { return }
        Task { @MainActor in
            do { try await self.camera.setFocusLock(!self.camera.focusLocked) } catch { self.show(error.localizedDescription) }
        }
    }

    // MARK: Naming and culling

    /// Where new photos go: the day's folder, or the subject's folder inside it.
    var shootFolder: URL { naming.folder(in: session.folder) }

    /// Rates the photo under review, or the latest one in live view. 0 clears, -1 rejects; the same rating again clears it.
    func rate(_ rating: Int) {
        guard let shot = session.selectedShot ?? session.shots.last(where: { !$0.files.isEmpty }) else { return }
        let value = shot.rating == rating ? 0 : rating
        do {
            try session.setRating(value, for: shot.id)
        } catch {
            show("Couldn't save the rating: \(error.localizedDescription)")
        }
    }

    /// Opens the photo under review in the editor; in live view, the folder photos are going to.
    func openInEditor() {
        let target = session.selectedShot?.bestFile ?? shootFolder
        handoff.open([target]) { [weak self] in self?.show($0) }
    }

    // MARK: Overlays

    func togglePin() {
        if pinnedShotID != nil { pinnedShotID = nil; return }
        guard let id = session.selectedID ?? session.shots.last(where: { !$0.files.isEmpty })?.id else { return }
        pinnedShotID = id
        showGhost = true
        show("Pinned \(session.shots.first { $0.id == id }?.displayName ?? id) as the reference.")
    }

    private func updateGhost() {
        guard showGhost else {
            ghostShownFor = nil
            liveCanvas.view?.ghost = nil
            return
        }
        let shot = pinnedShotID.flatMap { id in session.shots.first { $0.id == id } }
            ?? session.shots.last { !$0.files.isEmpty }
        guard let shot, let file = shot.bestFile else {
            liveCanvas.view?.ghost = nil
            show("Take a photo first; the ghost shows the latest shot, or one you pin (R).")
            return
        }
        guard ghostShownFor != shot.id else { return }
        ghostShownFor = shot.id
        let renderer = self.renderer
        DispatchQueue.global(qos: .userInitiated).async {
            let image = StillLoader.image(at: file, maxPixel: 1920).map { renderer.grade($0) }
            DispatchQueue.main.async {
                guard self.showGhost, self.ghostShownFor == shot.id else { return }
                self.liveCanvas.view?.ghostOpacity = Float(self.ghostOpacity)
                self.liveCanvas.view?.ghost = image
            }
        }
    }

    private func updateTemplate() {
        liveCanvas.view?.template = showTemplate ? OverlayTemplate.load() : nil
    }

    func chooseTemplate() {
        if OverlayTemplate.choose() {
            hasTemplate = true
            showTemplate = true
            updateTemplate()
        } else if !hasTemplate {
            show("Couldn't use that file. Choose a PNG.")
        }
    }

    // MARK: Focus stack

    func markStackNear() {
        guard camera.isLive else { return }
        stack.markNear(camera.focusPosition)
        showStackPanel = true
    }

    func markStackFar() {
        guard camera.isLive else { return }
        stack.markFar(camera.focusPosition)
        showStackPanel = true
    }

    func toggleStack() {
        if stack.isRunning { stack.stop(); return }
        guard camera.isLive else { return }
        stack.run(camera: camera, sessionFolder: shootFolder, capture: { [weak self] in
            await self?.captureAndWait()
        }, onError: { [weak self] in self?.show($0) }, onDone: { [weak self] count, folder in
            self?.show("Focus stack done: \(count) photos in “\(folder.lastPathComponent)”.")
        })
    }

    /// Takes a photo and returns when its first file has downloaded (or after 30 seconds).
    private func captureAndWait() async {
        downloadWaiter?.resume()
        downloadWaiter = nil
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            downloadWaiter = c
            capture()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                self.downloadWaiter?.resume()
                self.downloadWaiter = nil
            }
        }
    }

    // MARK: Gray card

    func startGrayCard() {
        guard camera.isLive, !balancing else { return }
        if camera.isLocked { show("Settings are locked. Unlock with ⌘L to set white balance from a gray card."); return }
        if pickingGrayCard { cancelGrayCard(); return }
        if session.selectedID != nil {
            withAnimation(.smooth(duration: 0.25)) { session.selectedID = nil }
        }
        activeSetting = nil
        pickingGrayCard = true
        show("Click the gray card in the picture.")
        liveCanvas.view?.onPick = { [weak self] point in self?.balance(at: point) }
    }

    func cancelGrayCard() {
        guard pickingGrayCard else { return }
        pickingGrayCard = false
        liveCanvas.view?.onPick = nil
    }

    private func balance(at point: CGPoint) {
        let point = rotation.toCamera(point)
        cancelGrayCard()
        balancing = true
        show("Setting white balance from the gray card…")
        Task { @MainActor in
            defer { self.balancing = false }
            let balancer = GrayCardBalancer(camera: self.camera) { [weak self] in
                self?.latestJPEG.flatMap { PatchSampler.sample($0, at: point) }
            }
            do {
                let result = try await balancer.run()
                await self.camera.refreshSettings()
                let tint = FineTune(ab: 0, gm: result.gm).label
                self.show("White balance set to \(result.kelvin)K\(tint.isEmpty ? "" : " " + tint)"
                          + (result.neutral ? "." : ". The card isn't fully neutral; check that it's evenly lit."))
            } catch {
                self.show(error.localizedDescription)
            }
        }
    }

    func cycleZoom() {
        let next: CGFloat = zoom < 1.5 ? 2 : (zoom < 3 ? 4 : 1)
        activeCanvas.view?.setZoom(next, animated: true)
    }

    func zoomChanged(_ value: CGFloat, fromLive: Bool) {
        if fromLive == (session.selectedID == nil) { zoom = value }
    }

    var activeCanvas: CanvasHandle { session.selectedID == nil ? liveCanvas : reviewCanvas }

    func show(_ message: String) {
        toastTask?.cancel()
        withAnimation(.smooth(duration: 0.25)) { toast = message }
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.25)) { self.toast = nil }
        }
    }

    private func loadReview() {
        reviewToken += 1
        let token = reviewToken
        guard let file = session.selectedShot?.bestFile else {
            zoom = liveCanvas.view?.zoom ?? 1
            return
        }
        let renderer = self.renderer
        let forClient = client.isOpen
        DispatchQueue.global(qos: .userInitiated).async {
            let base = StillLoader.image(at: file, maxPixel: 4096)
            let result = base.map { renderer.review($0) }
            let clean = forClient ? base.map { renderer.grade($0) } : nil
            DispatchQueue.main.async {
                guard token == self.reviewToken else { return }
                if let clean { self.client.image = clean }
                self.reviewImageBase = base
                self.reviewCanvas.view?.image = result?.0
                self.reviewHistogram = result?.1
                self.reviewCanvas.view?.setZoom(1, animated: false)
                self.zoom = 1
            }
        }
    }

    /// Re-renders the photo under review after a change to the clipping marks or histogram, keeping the zoom.
    private func refreshReview() {
        guard session.selectedID != nil, let base = reviewImageBase else { return }
        reviewToken += 1
        let token = reviewToken
        let renderer = self.renderer
        DispatchQueue.global(qos: .userInitiated).async {
            let (image, histogram) = renderer.review(base)
            DispatchQueue.main.async {
                guard token == self.reviewToken else { return }
                self.reviewCanvas.view?.image = image
                self.reviewHistogram = histogram
            }
        }
    }

    // MARK: RGB readout

    /// The pointer moved over the picture area (nil when it left).
    func hover(at location: CGPoint?) {
        // SwiftUI resets the pointer as it moves over the picture's layers, so set the eyedropper here too.
        if pickingGrayCard, location != nil { ZoomCanvasView.eyedropper.set() }
        guard showReadout else { return }
        // Not over the stack panel at the bottom or a scrubber at the left.
        let overPanel = { (p: CGPoint, h: CGFloat) in (self.showStackPanel && p.y > h - 80) || (self.activeSetting != nil && p.x < 130) }
        guard let location, let height = liveCanvas.view?.bounds.height, !overPanel(location, height) else {
            hoverPoint = nil; readout = nil; return
        }
        hoverPoint = location
        updateReadout()
    }

    private func updateReadout() {
        guard showReadout, let location = hoverPoint else { return }
        let reviewing = session.selectedID != nil
        let canvas = reviewing ? reviewCanvas.view : liveCanvas.view
        // Read the graded picture without the peaking and clipping marks, which would color the reading.
        let source: CIImage? = reviewing ? reviewImageBase.map { CIImage(cgImage: $0) } : latestJPEG.flatMap { CIImage(data: $0) }
        guard let canvas, let shown = canvas.imagePoint(location), let source,
              case let point = reviewing ? shown : rotation.toCamera(shown),
              let rgb = renderer.sample(source, at: point) else { readout = nil; return }
        readout = (rgb, location)
    }

    // MARK: Keyboard

    private func installKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control])
            guard mods.isEmpty, NSApp.modalWindow == nil, !(NSApp.keyWindow?.firstResponder is NSTextView) else { return event }
            switch event.keyCode {
            case 49: self.capture(); return nil                                   // space
            case 123...126 where self.activeSetting == .whiteBalance && event.modifierFlags.contains(.shift):
                // ⇧ + arrows move the fine-tune point, as on the pad
                let x = event.keyCode == 124 ? 1 : (event.keyCode == 123 ? -1 : 0)
                let y = event.keyCode == 126 ? 1 : (event.keyCode == 125 ? -1 : 0)
                self.nudgeFineTune(x: x, y: y); return nil
            case 123: withAnimation(.smooth(duration: 0.25)) { self.session.step(-1) }; return nil
            case 124: withAnimation(.smooth(duration: 0.25)) { self.session.step(1) }; return nil
            case 126 where self.activeSetting != nil: self.stepSetting(1); return nil            // up
            case 125 where self.activeSetting != nil: self.stepSetting(-1); return nil           // down
            case 53 where self.pickingGrayCard: self.cancelGrayCard(); return nil
            case 53 where self.activeSetting != nil: self.activeSetting = nil; return nil         // esc closes the scrubber first
            case 53: withAnimation(.smooth(duration: 0.25)) { self.session.selectedID = nil }; return nil
            default: break
            }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "g": self.showGrid.toggle(); return nil
            case "z": self.cycleZoom(); return nil
            case "w": self.startGrayCard(); return nil
            case "p": self.peaking.toggle(); return nil
            case "o": self.showGhost.toggle(); return nil
            case "h": self.showHistogram.toggle(); return nil
            case "c": self.showClipping.toggle(); return nil
            case "i": self.showReadout.toggle(); return nil
            case "r": self.togglePin(); return nil
            case "1", "2", "3", "4", "5": self.rate(Int(event.charactersIgnoringModifiers!)!); return nil
            case "0": self.rate(0); return nil
            case "x": self.rate(Sidecar.reject); return nil
            case "v": self.reviewAfterShot.toggle(); self.show(self.reviewAfterShot ? "Each new photo will show as soon as it downloads." : "New photos stay in the strip; live view stays up."); return nil
            case "e": self.toggleExposureLock(); return nil
            case "f": self.toggleFocusLock(); return nil
            case "[": self.nudgeFocus(near: true, coarse: false); return nil
            case "]": self.nudgeFocus(near: false, coarse: false); return nil
            case "{": self.nudgeFocus(near: true, coarse: true); return nil
            case "}": self.nudgeFocus(near: false, coarse: true); return nil
            default: return event
            }
        }
    }
}

/// A weak reference from the model to an on-screen canvas, so frames bypass SwiftUI.
final class CanvasHandle {
    weak var view: ZoomCanvasView? { didSet { view?.onClick = onClick } }
    var onClick: ((CGPoint) -> Void)? { didSet { view?.onClick = onClick } }
}

/// Focus peaking colors.
enum PeakingColor: String, CaseIterable, Identifiable {
    case green, red, yellow, white
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var ciColor: CIColor {
        switch self {
        case .green: return CIColor(red: 0x39 / 255, green: 1, blue: 0x14 / 255)
        case .red: return CIColor(red: 1, green: 0.15, blue: 0.15)
        case .yellow: return CIColor(red: 1, green: 0.9, blue: 0)
        case .white: return CIColor(red: 1, green: 1, blue: 1)
        }
    }
}
