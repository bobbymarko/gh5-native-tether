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

    /// Renders a live frame off the main thread. Frames that arrive while one is still rendering are dropped.
    func renderLive(_ jpeg: Data, completion: @escaping @MainActor (CGImage) -> Void) {
        lock.lock()
        if busy { lock.unlock(); return }
        busy = true
        lock.unlock()
        queue.async { [self] in
            defer { lock.lock(); busy = false; lock.unlock() }
            guard let image = CIImage(data: jpeg), let output = render(image) else { return }
            DispatchQueue.main.async { completion(output) }
        }
    }

    /// Applies the current LUT to a still image (thumbnails and review). Safe on any thread.
    func grade(_ image: CGImage) -> CGImage {
        render(CIImage(cgImage: image)) ?? image
    }

    private func render(_ input: CIImage) -> CGImage? {
        lock.lock(); let cube = self.cube; lock.unlock()
        var image = input
        if let cube, let filter = CIFilter(name: "CIColorCubeWithColorSpace") {
            filter.setValue(cube.size, forKey: "inputCubeDimension")
            filter.setValue(cube.data, forKey: "inputCubeData")
            filter.setValue(sRGB, forKey: "inputColorSpace")
            filter.setValue(input, forKey: kCIInputImageKey)
            image = filter.outputImage ?? input
        }
        return context.createCGImage(image, from: input.extent, format: .RGBA8, colorSpace: sRGB)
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
