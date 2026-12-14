import CoreImage
import Foundation
import ImageIO
import Metal

/// Decodes live view JPEGs and applies the current LUT on the GPU.
final class FrameRenderer: @unchecked Sendable {
    private let context: CIContext
    private let queue = DispatchQueue(label: "tether.frames", qos: .userInteractive)
    private let lock = NSLock()
    private var cube: LUTCube?
    private var peaking: CIColor?
    private var clipping = false
    private var wantsHistogram = false
    private var wantsClean = false
    private var rotation = Rotation.none
    /// Reads histograms and pixels as plain numbers, with no color management.
    private let measureContext = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    private var busy = false
    private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    init() {
        if let device = MTLCreateSystemDefaultDevice() {
            context = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        } else {
            context = CIContext()
        }
    }

    func setLUT(_ cube: LUTCube?) {
        lock.lock(); self.cube = cube; lock.unlock()
    }

    /// Focus peaking color for live view, or nil for off. Drawn after the LUT, never baked into photos.
    func setPeaking(_ color: CIColor?) {
        lock.lock(); peaking = color; lock.unlock()
    }

    /// Clipping warnings, drawn on live view and review only.
    func setClipping(_ on: Bool) {
        lock.lock(); clipping = on; lock.unlock()
    }

    /// Also render live frames without peaking or clipping marks (for the client display).
    func setClean(_ on: Bool) {
        lock.lock(); wantsClean = on; lock.unlock()
    }

    /// Turns live frames (not photos, which carry their own orientation).
    func setRotation(_ rotation: Rotation) {
        lock.lock(); self.rotation = rotation; lock.unlock()
    }

    func setHistogram(_ on: Bool) {
        lock.lock(); wantsHistogram = on; lock.unlock()
    }

    /// Renders a live frame off the main thread. Frames that arrive while one is still rendering are dropped.
    /// The histogram is of the graded picture, before peaking and clipping marks, and nil when it's off.
    func renderLive(_ jpeg: Data, completion: @escaping @MainActor (CGImage, Histogram?, CGImage?) -> Void) {
        lock.lock()
        if busy { lock.unlock(); return }
        busy = true
        lock.unlock()
        queue.async { [self] in
            defer { lock.lock(); busy = false; lock.unlock() }
            lock.lock(); let wants = wantsHistogram; let clean = wantsClean; let rotation = self.rotation; lock.unlock()
            guard let frame = CIImage(data: jpeg) else { return }
            let image = rotation.apply(to: frame)
            guard let output = render(image, peaking: true, marks: true) else { return }
            let histogram = wants ? self.histogram(of: graded(image)) : nil
            let plain = clean ? render(image) : nil
            DispatchQueue.main.async { completion(output, histogram, plain) }
        }
    }

    /// Applies the current LUT to a still image (thumbnails and review). Safe on any thread.
    func grade(_ image: CGImage) -> CGImage {
        render(CIImage(cgImage: image)) ?? image
    }

    /// A still for review: graded, with clipping marks when they're on, plus its histogram.
    func review(_ image: CGImage) -> (CGImage, Histogram?) {
        let input = CIImage(cgImage: image)
        lock.lock(); let wants = wantsHistogram; lock.unlock()
        return (render(input, marks: true) ?? image, wants ? histogram(of: graded(input)) : nil)
    }

    private func graded(_ input: CIImage) -> CIImage {
        lock.lock(); let cube = self.cube; lock.unlock()
        guard let cube, let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return input }
        filter.setValue(cube.size, forKey: "inputCubeDimension")
        filter.setValue(cube.data, forKey: "inputCubeData")
        filter.setValue(sRGB, forKey: "inputColorSpace")
        filter.setValue(input, forKey: kCIInputImageKey)
        return filter.outputImage ?? input
    }

    private func render(_ input: CIImage, peaking usePeaking: Bool = false, marks: Bool = false) -> CGImage? {
        lock.lock(); let peaking = usePeaking ? self.peaking : nil; let clipping = marks && self.clipping; lock.unlock()
        var image = graded(input)
        if clipping { image = addClipping(to: image) }
        if let peaking { image = addPeaking(to: image, source: input, color: peaking) }
        return context.createCGImage(image, from: input.extent, format: .RGBA8, colorSpace: sRGB)
    }

    // MARK: Exposure checks

    /// The graded color of a 5×5 patch at a point (0–1 from the top left), as 0–255 display values.
    func sample(_ input: CIImage, at point: CGPoint) -> (Int, Int, Int)? {
        let e = input.extent
        let cx = e.minX + point.x * e.width, cy = e.maxY - point.y * e.height
        let rect = CGRect(x: floor(cx) - 2, y: floor(cy) - 2, width: 5, height: 5).intersection(e)
        guard !rect.isEmpty else { return nil }
        guard let average = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: graded(input), kCIInputExtentKey: CIVector(cgRect: rect),
        ])?.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        context.render(average, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBA8, colorSpace: sRGB)
        return (Int(px[0]), Int(px[1]), Int(px[2]))
    }

    static let highlightColor = CIColor(red: 1, green: 0.15, blue: 0.15)
    static let shadowColor = CIColor(red: 0.2, green: 0.45, blue: 1)

    /// Paints blown highlights (any channel at 250+ of 255) red and crushed shadows (every channel at 5 or less) blue.
    private func addClipping(to graded: CIImage) -> CIImage {
        // Thresholds are in display (sRGB-encoded) values, so they match the numbers in the RGB readout.
        let display = graded.applyingFilter("CILinearToSRGBToneCurve")
        let k: CGFloat = 200
        let high = display.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0),
            "inputBiasVector": CIVector(x: -k * 0.978, y: -k * 0.978, z: -k * 0.978, w: 1),
        ]).applyingFilter("CIColorClamp").applyingFilter("CIColorMatrix", parameters: [
            // Any channel over: sum the channels into all three.
            "inputRVector": CIVector(x: 1, y: 1, z: 1, w: 0),
            "inputGVector": CIVector(x: 1, y: 1, z: 1, w: 0),
            "inputBVector": CIVector(x: 1, y: 1, z: 1, w: 0),
        ]).applyingFilter("CIColorClamp")
        let low = display.applyingFilter("CIColorMatrix", parameters: [
            // All channels under: 1 - k * (the brightest-ish, approximated by the sum).
            "inputRVector": CIVector(x: -k / 3, y: -k / 3, z: -k / 3, w: 0),
            "inputGVector": CIVector(x: -k / 3, y: -k / 3, z: -k / 3, w: 0),
            "inputBVector": CIVector(x: -k / 3, y: -k / 3, z: -k / 3, w: 0),
            "inputBiasVector": CIVector(x: 1 + k * 0.016, y: 1 + k * 0.016, z: 1 + k * 0.016, w: 1),
        ]).applyingFilter("CIColorClamp")
        let extent = graded.extent
        let withHigh = CIImage(color: Self.highlightColor).cropped(to: extent)
            .applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: graded, kCIInputMaskImageKey: high])
        return CIImage(color: Self.shadowColor).cropped(to: extent)
            .applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: withHigh, kCIInputMaskImageKey: low])
    }

    /// 64-bin red, green and blue histograms of display values.
    private func histogram(of graded: CIImage) -> Histogram? {
        let bins = 64
        let display = graded.applyingFilter("CILinearToSRGBToneCurve")
        guard let output = CIFilter(name: "CIAreaHistogram", parameters: [
            kCIInputImageKey: display,
            kCIInputExtentKey: CIVector(cgRect: graded.extent),
            "inputCount": bins,
            "inputScale": 1,
        ])?.outputImage else { return nil }
        var data = [Float](repeating: 0, count: bins * 4)
        measureContext.render(output, toBitmap: &data, rowBytes: bins * 16,
                              bounds: CGRect(x: 0, y: 0, width: bins, height: 1), format: .RGBAf, colorSpace: nil)
        return Histogram(
            red: (0..<bins).map { data[$0 * 4] },
            green: (0..<bins).map { data[$0 * 4 + 1] },
            blue: (0..<bins).map { data[$0 * 4 + 2] }
        )
    }

    /// Colors strong edges of the source (before the LUT, so the look doesn't change what counts as sharp).
    private func addPeaking(to graded: CIImage, source: CIImage, color: CIColor) -> CIImage {
        guard let gray = CIFilter(name: "CIColorControls", parameters: [kCIInputImageKey: source, kCIInputSaturationKey: 0])?.outputImage,
              let edges = CIFilter(name: "CIEdges", parameters: [kCIInputImageKey: gray, kCIInputIntensityKey: 6])?.outputImage,
              // Threshold: only the strongest edges, which are the in-focus ones.
              let mask = CIFilter(name: "CIColorMatrix", parameters: [
                  kCIInputImageKey: edges,
                  "inputRVector": CIVector(x: 6, y: 0, z: 0, w: 0),
                  "inputGVector": CIVector(x: 6, y: 0, z: 0, w: 0),
                  "inputBVector": CIVector(x: 6, y: 0, z: 0, w: 0),
                  "inputBiasVector": CIVector(x: -1.6, y: -1.6, z: -1.6, w: 1),
              ])?.outputImage?.applyingFilter("CIColorClamp"),
              let blended = CIFilter(name: "CIBlendWithMask", parameters: [
                  kCIInputImageKey: CIImage(color: color).cropped(to: source.extent),
                  kCIInputBackgroundImageKey: graded,
                  kCIInputMaskImageKey: mask,
              ])?.outputImage
        else { return graded }
        return blended
    }
}

struct Histogram: Equatable {
    var red: [Float]
    var green: [Float]
    var blue: [Float]
}

enum StillLoader {
    /// Loads a downscaled image from a photo file. For RAW files this uses the embedded preview, which is fast.
    static func image(at url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
