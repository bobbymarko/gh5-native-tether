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
    /// A single click (not a drag or double-click) at a point in the image, 0–1 from the top left.
    var onClick: ((CGPoint) -> Void)?
    private var pendingClick: DispatchWorkItem?
    private var dragged = false
    private let marker = CALayer()
    private let ghostLayer = CALayer()
    private let templateLayer = CALayer()

    /// A reference photo drawn semi-transparently over the image, for matching the framing of earlier shots.
    var ghost: CGImage? { didSet { setContents(ghostLayer, ghost) } }
    var ghostOpacity: Float = 0.4 { didSet { ghostLayer.opacity = ghostOpacity } }
    /// A PNG template (with transparency) drawn over the image, fitted to it.
    var template: CGImage? { didSet { setContents(templateLayer, template) } }

    private func setContents(_ layer: CALayer, _ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        layer.isHidden = image == nil
        CATransaction.commit()
    }
    private var markerPoint: CGPoint?

    /// When set, a click picks a point in the image (0–1, top-left origin) instead of panning.
    var onPick: ((CGPoint) -> Void)? {
        didSet {
            window?.invalidateCursorRects(for: self)
            if onPick == nil, oldValue != nil { NSCursor.arrow.set() }
        }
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
        // Cursor rects alone lose to SwiftUI's own pointer handling, so also set the pointer as it moves.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        imageLayer.contentsGravity = .resize
        imageLayer.minificationFilter = .trilinear
        imageLayer.magnificationFilter = .linear
        layer?.addSublayer(imageLayer)
        for layer in [ghostLayer, templateLayer] {
            layer.contentsGravity = .resize
            layer.isHidden = true
            imageLayer.addSublayer(layer)
        }
        templateLayer.contentsGravity = .resizeAspect
        ghostLayer.opacity = ghostOpacity
        marker.bounds = CGRect(x: 0, y: 0, width: 56, height: 56)
        marker.borderWidth = 1.5
        marker.cornerRadius = 3
        marker.opacity = 0
        imageLayer.addSublayer(marker)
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
        ghostLayer.frame = imageLayer.bounds
        templateLayer.frame = imageLayer.bounds
        positionMarker()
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

    /// Shows a focus box at a point in the image (0–1). `color` nil hides it.
    func showMarker(at point: CGPoint?, color: CGColor?) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        if let point { markerPoint = point; positionMarker() }
        if let color { marker.borderColor = color }
        marker.opacity = color == nil ? 0 : 1
        CATransaction.commit()
    }

    private func positionMarker() {
        guard let p = markerPoint else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let b = imageLayer.bounds
        // The image layer isn't flipped, so y runs bottom-up inside it.
        marker.position = CGPoint(x: p.x * b.width, y: imageLayer.contentsAreFlipped() ? p.y * b.height : (1 - p.y) * b.height)
        CATransaction.commit()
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
        dragged = false
        guard event.clickCount == 2 else { return }
        pendingClick?.cancel()
        pendingClick = nil
        let p = convert(event.locationInWindow, from: nil)
        setZoom(zoom > 1 ? 1 : 3, anchor: p, animated: true)
    }

    override func mouseUp(with event: NSEvent) {
        guard onPick == nil, !dragged, event.clickCount == 1, let onClick,
              let point = imagePoint(convert(event.locationInWindow, from: nil)) else { return }
        // Wait to see whether this becomes a double-click (punch in) before acting on it.
        let work = DispatchWorkItem { onClick(point) }
        pendingClick = work
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
    }

    override func mouseDragged(with event: NSEvent) {
        dragged = true
        guard zoom > 1, onPick == nil else { return }
        pan.x += event.deltaX
        pan.y += event.deltaY
        layoutImage(animated: false)
    }

    /// An eyedropper pointer for picking a gray card: the SF Symbol in white with a dark outline, the tip as hot spot.
    static let eyedropper: NSCursor = {
        let size: CGFloat = 26
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        guard let symbol = NSImage(systemSymbolName: "eyedropper", accessibilityDescription: nil)?.withSymbolConfiguration(config)
        else { return .crosshair }
        func tinted(_ color: NSColor) -> NSImage {
            let image = NSImage(size: symbol.size)
            image.lockFocus()
            symbol.draw(in: NSRect(origin: .zero, size: symbol.size))
            color.set()
            NSRect(origin: .zero, size: symbol.size).fill(using: .sourceAtop)
            image.unlockFocus()
            return image
        }
        let outline = tinted(.black), fill = tinted(.white)
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        let origin = NSPoint(x: 2, y: 2)
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)] {
            outline.draw(at: NSPoint(x: origin.x + CGFloat(dx), y: origin.y + CGFloat(dy)), from: .zero, operation: .sourceOver, fraction: 0.8)
        }
        fill.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
        image.unlockFocus()
        // The symbol's tip is its bottom-left corner; hot spots are measured from the top left.
        return NSCursor(image: image, hotSpot: NSPoint(x: origin.x + 1, y: size - origin.y - 1))
    }()

    override func cursorUpdate(with event: NSEvent) {
        if onPick != nil { Self.eyedropper.set() } else { super.cursorUpdate(with: event) }
    }

    override func mouseMoved(with event: NSEvent) {
        if onPick != nil { Self.eyedropper.set() }
        super.mouseMoved(with: event)
    }

    override func resetCursorRects() {
        if onPick != nil { addCursorRect(bounds, cursor: Self.eyedropper) }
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
