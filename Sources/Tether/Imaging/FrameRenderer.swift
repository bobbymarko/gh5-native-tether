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

    /// Renders a live frame off the main thread. Frames that arrive while one is still rendering are dropped.
    func renderLive(_ jpeg: Data, completion: @escaping @MainActor (CGImage) -> Void) {
        lock.lock()
        if busy { lock.unlock(); return }
        busy = true
        lock.unlock()
        queue.async { [self] in
            defer { lock.lock(); busy = false; lock.unlock() }
            guard let image = CIImage(data: jpeg), let output = render(image, peaking: true) else { return }
            DispatchQueue.main.async { completion(output) }
        }
    }

    /// Applies the current LUT to a still image (thumbnails and review). Safe on any thread.
    func grade(_ image: CGImage) -> CGImage {
        render(CIImage(cgImage: image)) ?? image
    }

    private func render(_ input: CIImage, peaking usePeaking: Bool = false) -> CGImage? {
        lock.lock(); let cube = self.cube; let peaking = usePeaking ? self.peaking : nil; lock.unlock()
        var image = input
        if let cube, let filter = CIFilter(name: "CIColorCubeWithColorSpace") {
            filter.setValue(cube.size, forKey: "inputCubeDimension")
            filter.setValue(cube.data, forKey: "inputCubeData")
            filter.setValue(sRGB, forKey: "inputColorSpace")
            filter.setValue(input, forKey: kCIInputImageKey)
            image = filter.outputImage ?? input
        }
        if let peaking { image = addPeaking(to: image, source: input, color: peaking) }
        return context.createCGImage(image, from: input.extent, format: .RGBA8, colorSpace: sRGB)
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
