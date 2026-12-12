import CoreImage
import Foundation

enum Sharpness {
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Mean edge strength in a square around `point` (0–1, top-left origin) covering `size` of the frame's width.
    static func measure(_ jpeg: Data, at point: CGPoint, size: CGFloat = 0.08) -> Double? {
        guard let image = CIImage(data: jpeg) else { return nil }
        let e = image.extent
        let side = max(16, e.width * size)
        let rect = CGRect(x: e.minX + point.x * e.width - side / 2,
                          y: e.minY + (1 - point.y) * e.height - side / 2,
                          width: side, height: side).intersection(e)
        guard !rect.isEmpty,
              let gray = CIFilter(name: "CIColorControls", parameters: [kCIInputImageKey: image.cropped(to: rect),
                                                                        kCIInputSaturationKey: 0])?.outputImage,
              let edges = CIFilter(name: "CIEdges", parameters: [kCIInputImageKey: gray, kCIInputIntensityKey: 4])?.outputImage,
              let avg = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: edges,
                                                                    kCIInputExtentKey: CIVector(cgRect: rect.insetBy(dx: 2, dy: 2))])?.outputImage
        else { return nil }
        var px = [Float](repeating: 0, count: 4)
        context.render(avg, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
        return Double(px[0])
    }
}

/// Focuses on a point by moving the lens and watching live view sharpness there (contrast detection).
/// Used in MF, where the camera's own AF area can't be moved over USB.
@MainActor
struct ContrastAF {
    let camera: CameraController
    /// Sharpness of the newest live view frame at the target point.
    let measure: () -> Double?

    enum Failure: LocalizedError {
        case noDetail
        var errorDescription: String? {
            switch self {
            case .noDetail: return "There's too little detail there to focus on. Try an edge or texture."
            }
        }
    }

    func run() async throws {
        guard var best = await sample() else { throw Failure.noDetail }
        if best < 0.002 { throw Failure.noDetail }

        // Coarse: fast jogs toward the sharper side until sharpness falls past the peak.
        var near = true
        var reversed = false
        var steps = 0
        var falling = 0
        while steps < 40 {
            try await camera.driveFocus(.toward(near: near, fast: true), seconds: 0.06)
            steps += 1
            guard let s = await sample() else { break }
            if s > best * 1.02 {
                best = s; falling = 0
            } else if s < best * 0.9 {
                falling += 1
                if steps <= 2 && !reversed {
                    // Started the wrong way: turn around.
                    near.toggle(); reversed = true; steps = 0
                    try await camera.driveFocus(.toward(near: near, fast: true), seconds: 0.06 * 2)
                    best = await sample() ?? best
                    continue
                }
                if falling >= 2 { break }
            } else {
                falling = 0
            }
        }

        // Fine: slow jogs back across the peak, stopping just after it.
        near.toggle()
        best = await sample() ?? best
        var prev = best
        for _ in 0..<40 {
            try await camera.driveFocus(.toward(near: near, fast: false), seconds: 0.05)
            guard let s = await sample() else { break }
            if s < prev * 0.97 && prev >= best * 0.97 {
                // Just passed the peak; step back once.
                try await camera.driveFocus(.toward(near: !near, fast: false), seconds: 0.05)
                break
            }
            best = max(best, s)
            prev = s
        }
    }

    /// Waits for the lens to settle and averages two frames.
    private func sample() async -> Double? {
        try? await Task.sleep(nanoseconds: 140_000_000)
        guard let a = measure() else { return nil }
        try? await Task.sleep(nanoseconds: 40_000_000)
        return (a + (measure() ?? a)) / 2
    }
}
