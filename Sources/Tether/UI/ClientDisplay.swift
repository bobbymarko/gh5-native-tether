import AppKit
import SwiftUI

/// A clean picture for a client's monitor: live view or the photo under review, graded, with no controls,
/// peaking or clipping marks. Full screen on a second display if there is one, otherwise a window to drag there.
@MainActor
final class ClientDisplay: ObservableObject {
    @Published private(set) var isOpen = false
    private var window: NSWindow?
    private let view = ClientImageView()
    private var observer: Any?

    var image: CGImage? {
        get { view.image }
        set { if isOpen { view.image = newValue } }
    }

    func toggle(mainWindow: NSWindow?) { isOpen ? close() : open(avoiding: mainWindow?.screen) }

    private func open(avoiding mainScreen: NSScreen?) {
        let external = NSScreen.screens.first { $0 != (mainScreen ?? NSScreen.main) }
        let window: NSWindow
        if let external {
            window = NSWindow(contentRect: external.frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: external)
            window.setFrame(external.frame, display: true)
            window.level = .normal
            window.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
        } else {
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 720),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.collectionBehavior = [.fullScreenPrimary]
            window.center()
        }
        window.title = "Client Display"
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFront(nil)
        observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didClose() }
        }
        self.window = window
        isOpen = true
    }

    func close() {
        window?.close()
    }

    private func didClose() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        window = nil
        isOpen = false
        view.image = nil
    }
}

/// Black, with the picture fitted in the middle. Frames bypass SwiftUI.
final class ClientImageView: NSView {
    private let imageLayer = CALayer()

    var image: CGImage? {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            imageLayer.contents = image
            CATransaction.commit()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        imageLayer.contentsGravity = .resizeAspect
        imageLayer.minificationFilter = .trilinear
        layer?.addSublayer(imageLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.frame = bounds
        CATransaction.commit()
    }

    // Esc in the client window closes it.
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { window?.close() } else { super.keyDown(with: event) }
    }
}
