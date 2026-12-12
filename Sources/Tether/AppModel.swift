import AppKit
import Combine
import SwiftUI

/// Wires the camera, renderer, LUTs and session together, and owns UI state.
@MainActor
final class AppModel: ObservableObject {
    let camera = CameraController()
    let session = SessionStore()
    let luts = LUTStore()
    let renderer = FrameRenderer()

    let liveCanvas = CanvasHandle()
    let reviewCanvas = CanvasHandle()

    @Published var showGrid = UserDefaults.standard.bool(forKey: "showGrid") {
        didSet { UserDefaults.standard.set(showGrid, forKey: "showGrid") }
    }
    @Published private(set) var zoom: CGFloat = 1
    /// The camera setting whose scrubber is open, if any.
    @Published var activeSetting: SettingKind?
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

        camera.destinationFolder = { [session] in session.folder }
        camera.onFrame = { [weak self] jpeg in
            guard let self else { return }
            self.renderer.renderLive(jpeg) { image in
                self.liveCanvas.view?.image = image
                self.frameCount += 1
                if self.frameCount % 6 == 0 { self.liveThumb = image }
            }
        }
        camera.onDownloadBegan = { [session] in session.downloadBegan($0) }
        camera.onDownloaded = { [session] in session.downloaded($0) }
        camera.onDownloadFailed = { [session] in session.downloadFailed($0) }
        camera.onError = { [weak self] in self?.show($0) }

        luts.onError = { [weak self] in self?.show($0) }
        luts.onChange = { [weak self] cube in
            guard let self else { return }
            self.renderer.setLUT(cube)
            self.session.regradeThumbnails()
            self.loadReview()
        }

        // When the camera goes away, don't leave a frozen frame on screen or in the strip.
        camera.$state
            .removeDuplicates()
            .sink { [weak self] state in
                guard let self, case .live = state else {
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
    }

    // MARK: Actions

    func capture() {
        guard camera.isLive else { return }
        if session.selectedID != nil {
            withAnimation(.smooth(duration: 0.25)) { session.selectedID = nil }
        }
        camera.capture()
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
        DispatchQueue.global(qos: .userInitiated).async {
            let image = StillLoader.image(at: file, maxPixel: 4096).map { renderer.grade($0) }
            DispatchQueue.main.async {
                guard token == self.reviewToken else { return }
                self.reviewCanvas.view?.image = image
                self.reviewCanvas.view?.setZoom(1, animated: false)
                self.zoom = 1
            }
        }
    }

    // MARK: Keyboard

    private func installKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control])
            guard mods.isEmpty, !(NSApp.keyWindow?.firstResponder is NSTextView) else { return event }
            switch event.keyCode {
            case 49: self.capture(); return nil                                   // space
            case 123: withAnimation(.smooth(duration: 0.25)) { self.session.step(-1) }; return nil
            case 124: withAnimation(.smooth(duration: 0.25)) { self.session.step(1) }; return nil
            case 126 where self.activeSetting != nil: self.stepSetting(1); return nil            // up
            case 125 where self.activeSetting != nil: self.stepSetting(-1); return nil           // down
            case 53 where self.activeSetting != nil: self.activeSetting = nil; return nil         // esc closes the scrubber first
            case 53: withAnimation(.smooth(duration: 0.25)) { self.session.selectedID = nil }; return nil
            default: break
            }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "g": self.showGrid.toggle(); return nil
            case "z": self.cycleZoom(); return nil
            default: return event
            }
        }
    }
}

/// A weak reference from the model to an on-screen canvas, so frames bypass SwiftUI.
final class CanvasHandle {
    weak var view: ZoomCanvasView?
}
