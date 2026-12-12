import AppKit
import QuartzCore
import SwiftUI

/// Shows an image aspect-fit on black, with zoom and pan for checking focus.
/// Pinch or scroll with ⌥ to zoom, drag or scroll to pan, double-click to punch in.
final class ZoomCanvasView: NSView {
    private let imageLayer = CALayer()
    private(set) var zoom: CGFloat = 1
    private var pan: CGPoint = .zero   // offset of the image center from the view center, in points
    var onZoomChange: ((CGFloat) -> Void)?
    /// When set, a click picks a point in the image (0–1, top-left origin) instead of panning.
    var onPick: ((CGPoint) -> Void)? {
        didSet { window?.invalidateCursorRects(for: self) }
    }

    var image: CGImage? {
        didSet {
            let sizeChanged = oldValue?.width != image?.width || oldValue?.height != image?.height
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            imageLayer.contents = image
            CATransaction.commit()
            if sizeChanged { layoutImage(animated: false) }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        imageLayer.contentsGravity = .resize
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        layer?.addSublayer(imageLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func layout() {
        super.layout()
        layoutImage(animated: false)
    }

    private var fitRect: CGRect {
        guard let image, image.width > 0, image.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
        return CGRect(x: 0, y: 0, width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
    }

    private func clampPan() {
        let fit = fitRect
        let maxX = max(0, (fit.width * zoom - bounds.width) / 2)
        let maxY = max(0, (fit.height * zoom - bounds.height) / 2)
        pan.x = min(max(pan.x, -maxX), maxX)
        pan.y = min(max(pan.y, -maxY), maxY)
    }

    private func layoutImage(animated: Bool) {
        clampPan()
        let fit = fitRect
        let size = CGSize(width: fit.width * zoom, height: fit.height * zoom)
        let frame = CGRect(x: bounds.midX - size.width / 2 + pan.x,
                           y: bounds.midY - size.height / 2 + pan.y,
                           width: size.width, height: size.height)
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.25)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        imageLayer.frame = frame
        imageLayer.magnificationFilter = zoom > 1.01 ? .nearest : .linear
        CATransaction.commit()
    }

    /// Sets the zoom, keeping the point under `anchor` (view coordinates) fixed. Defaults to the center.
    func setZoom(_ value: CGFloat, anchor: CGPoint? = nil, animated: Bool) {
        let newZoom = min(max(value, 1), 8)
        let a = anchor ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let center = CGPoint(x: bounds.midX + pan.x, y: bounds.midY + pan.y)
        let ratio = newZoom / zoom
        pan.x = a.x - bounds.midX - (a.x - center.x) * ratio
        pan.y = a.y - bounds.midY - (a.y - center.y) * ratio
        zoom = newZoom
        if zoom == 1 { pan = .zero }
        layoutImage(animated: animated)
        onZoomChange?(zoom)
    }

    override func magnify(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        setZoom(zoom * (1 + event.magnification), anchor: p, animated: false)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.option) || event.modifierFlags.contains(.command) {
            let p = convert(event.locationInWindow, from: nil)
            setZoom(zoom * (1 + event.scrollingDeltaY * 0.01), anchor: p, animated: false)
        } else if zoom > 1 {
            pan.x += event.scrollingDeltaX
            pan.y += event.scrollingDeltaY
            layoutImage(animated: false)
        }
    }

    /// Converts a point in the view to a position in the image, 0–1 from the top left.
    func imagePoint(_ p: CGPoint) -> CGPoint? {
        let f = imageLayer.frame
        guard f.width > 0, f.height > 0, f.contains(p) else { return nil }
        return CGPoint(x: (p.x - f.minX) / f.width, y: (p.y - f.minY) / f.height)
    }

    override func mouseDown(with event: NSEvent) {
        if let onPick {
            if let point = imagePoint(convert(event.locationInWindow, from: nil)) { onPick(point) }
            return
        }
        guard event.clickCount == 2 else { return }
        let p = convert(event.locationInWindow, from: nil)
        setZoom(zoom > 1 ? 1 : 3, anchor: p, animated: true)
    }

    override func mouseDragged(with event: NSEvent) {
        guard zoom > 1, onPick == nil else { return }
        pan.x += event.deltaX
        pan.y += event.deltaY
        layoutImage(animated: false)
    }

    override func resetCursorRects() {
        if onPick != nil { addCursorRect(bounds, cursor: .crosshair) }
        else if zoom > 1 { addCursorRect(bounds, cursor: .openHand) }
    }
}

struct ZoomCanvas: NSViewRepresentable {
    let handle: CanvasHandle
    var onZoomChange: (CGFloat) -> Void

    func makeNSView(context: Context) -> ZoomCanvasView {
        let view = ZoomCanvasView()
        handle.view = view
        view.onZoomChange = { value in
            onZoomChange(value)
            view.window?.invalidateCursorRects(for: view)
        }
        return view
    }

    func updateNSView(_ view: ZoomCanvasView, context: Context) {
        handle.view = view
    }
}
