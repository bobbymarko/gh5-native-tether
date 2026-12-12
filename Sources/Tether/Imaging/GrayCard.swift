import CoreImage
import Foundation

/// Average color of a small patch of a live view frame, as the camera encoded it (no color management).
struct PatchColor {
    var r: Double, g: Double, b: Double

    /// > 0 when the patch is warmer (redder) than neutral.
    var warmth: Double { log(r / b) }
    /// > 0 when the patch is greener than neutral.
    var greenness: Double { log(g / (r * b).squareRoot()) }
    var isClipped: Bool { max(r, g, b) > 250 }
    var isTooDark: Bool { min(r, g, b) < 12 }
}

enum PatchSampler {
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Samples a square around `point` (0–1, top-left origin) covering `size` of the frame's width.
    static func sample(_ jpeg: Data, at point: CGPoint, size: CGFloat = 0.03) -> PatchColor? {
        guard let image = CIImage(data: jpeg) else { return nil }
        let e = image.extent
        let side = max(4, e.width * size)
        let rect = CGRect(x: e.minX + point.x * e.width - side / 2,
                          y: e.minY + (1 - point.y) * e.height - side / 2,
                          width: side, height: side).intersection(e)
        guard !rect.isEmpty, let filter = CIFilter(name: "CIAreaAverage") else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: rect), forKey: "inputExtent")
        guard let output = filter.outputImage else { return nil }
        var px = [Float](repeating: 0, count: 4)
        context.render(output, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                       format: .RGBAf, colorSpace: nil)
        let c = PatchColor(r: Double(px[0]) * 255, g: Double(px[1]) * 255, b: Double(px[2]) * 255)
        return c.r > 0 && c.g > 0 && c.b > 0 ? c : nil
    }
}

/// Steps the camera's Kelvin and green–magenta fine-tune until a gray patch in live view reads neutral.
/// Works in whatever picture profile the camera uses (V-Log or not), because it only compares channels
/// against each other and measures the result after each change.
@MainActor
struct GrayCardBalancer {
    let camera: CameraController
    let sample: () -> PatchColor?

    struct Result { var kelvin: Int; var gm: Int; var neutral: Bool }

    enum Failure: LocalizedError {
        case noSample, clipped, tooDark
        var errorDescription: String? {
            switch self {
            case .noSample: return "Couldn't read the live view there."
            case .clipped: return "The gray card is too bright to measure. Lower the exposure and try again."
            case .tooDark: return "The gray card is too dark to measure. Raise the exposure and try again."
            }
        }
    }

    func run() async throws -> Result {
        guard let first = sample() else { throw Failure.noSample }
        if first.isClipped { throw Failure.clipped }
        if first.isTooDark { throw Failure.tooDark }

        let current = camera.settings[.whiteBalance]?.current ?? 0
        var kelvin = current & WhiteBalance.kelvinFlag != 0 ? Int(current & 0xFFFF) : 5500
        var gm = camera.fineTune.gm
        // Kelvin covers the amber–blue axis, so clear that fine-tune.
        var slopeWarmth = -0.002      // change in warmth per mired; refined from measurements
        var slopeGreen = 0.006        // change in greenness per fine-tune step
        var previous: (mired: Double, gm: Int, color: PatchColor)?
        var neutral = false

        for _ in 0..<8 {
            try await camera.apply(.whiteBalance, UInt32(kelvin) | WhiteBalance.kelvinFlag)
            try await camera.applyFineTune(FineTune(ab: 0, gm: gm))
            try await Task.sleep(nanoseconds: 900_000_000)
            guard let color = await averaged() else { throw Failure.noSample }

            let mired = 1_000_000 / Double(kelvin)
            if let p = previous {
                if abs(mired - p.mired) > 1 {
                    let s = (color.warmth - p.color.warmth) / (mired - p.mired)
                    if s < -0.0002 { slopeWarmth = s }
                }
                if gm != p.gm {
                    let s = (color.greenness - p.color.greenness) / Double(gm - p.gm)
                    if s > 0.0005 { slopeGreen = s }
                }
            }
            previous = (mired, gm, color)

            if abs(color.warmth) < 0.012 && abs(color.greenness) < 0.012 { neutral = true; break }

            let miredStep = max(-80, min(80, -color.warmth / slopeWarmth))
            let nextKelvin = Int((1_000_000 / (mired + miredStep) / 100).rounded()) * 100
            let gmStep = max(-4, min(4, Int((-color.greenness / slopeGreen).rounded())))
            let next = (min(max(nextKelvin, 2500), 10000), min(max(gm + gmStep, -9), 9))
            if next.0 == kelvin && next.1 == gm { neutral = true; break }   // as close as the camera's steps allow
            (kelvin, gm) = next
        }
        return Result(kelvin: kelvin, gm: gm, neutral: neutral)
    }

    /// Averages a few frames to smooth out noise.
    private func averaged() async -> PatchColor? {
        var colors: [PatchColor] = []
        for _ in 0..<3 {
            if let c = sample() { colors.append(c) }
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        guard !colors.isEmpty else { return nil }
        let n = Double(colors.count)
        return PatchColor(r: colors.map(\.r).reduce(0, +) / n, g: colors.map(\.g).reduce(0, +) / n,
                          b: colors.map(\.b).reduce(0, +) / n)
    }
}
