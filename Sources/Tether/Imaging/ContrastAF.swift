import CoreImage
import Foundation

enum Sharpness {
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Mean edge strength in a square around `point` (0–1, top-left origin) covering `size` of the frame's width.
    static func measure(_ jpeg: Data, at point: CGPoint, size: CGFloat = 0.05) -> Double? {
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

    // Measured on a GH5 with the Olympus 12-40: a fast jog of even 0.03 s is a large step (one or two take a
    // subject from sharp to soft), while a slow 0.25 s jog is a small one.
    private let coarse = (drive: true, seconds: 0.04)
    private let fine = (drive: false, seconds: 0.25)

    func run() async throws {
        guard let start = await sample() else { throw Failure.noDetail }
        if start < 0.001 { throw Failure.noDetail }

        // Coarse sweep with fast jogs: go one way until sharpness has clearly peaked and fallen,
        // turning around once if it only gets worse or stays flat.
        var near = true
        var best = start
        var turned = false
        var sinceBest = 0
        var steps = 0
        while steps < 60 {
            try await jog(near: near, coarse.drive, coarse.seconds)
            steps += 1
            guard let s = await sample() else { break }
            if s > best * 1.05 { best = s; sinceBest = 0 } else { sinceBest += 1 }
            let peaked = best > start * 1.3 && s < best * 0.6
            if peaked { break }
            let wrongWay = best <= start * 1.05 && (s < start * 0.8 || sinceBest >= 12)
            if wrongWay && !turned {
                // Go back past the start and keep sweeping the other way.
                turned = true
                near.toggle()
                for _ in 0..<steps { try await jog(near: near, coarse.drive, coarse.seconds) }
                steps = 0
                sinceBest = 0
                best = await sample() ?? start
                continue
            }
            if sinceBest >= 12 && turned { break }
        }

        // Fine: slow jogs back toward the peak, stopping once sharpness turns down again.
        near.toggle()
        var prev = await sample() ?? 0
        var peak = prev
        for _ in 0..<40 {
            try await jog(near: near, fine.drive, fine.seconds)
            guard let s = await sample() else { break }
            if s > peak { peak = s }
            if s < prev * 0.95 && prev >= peak * 0.95 {
                try await jog(near: !near, fine.drive, fine.seconds)   // step back onto the peak
                break
            }
            if s < peak * 0.7 {
                // Overshot by more than one step: walk back while it improves.
                near.toggle()
                var last = s
                for _ in 0..<20 {
                    try await jog(near: near, fine.drive, fine.seconds)
                    guard let t = await sample() else { break }
                    if t < last * 0.97 { try await jog(near: !near, fine.drive, fine.seconds); break }
                    last = t
                }
                break
            }
            prev = s
        }
    }

    private func jog(near: Bool, _ fast: Bool, _ seconds: Double) async throws {
        try await camera.driveFocus(.toward(near: near, fast: fast), seconds: seconds)
    }

    /// Waits for the lens to settle and averages two frames.
    private func sample() async -> Double? {
        try? await Task.sleep(nanoseconds: 140_000_000)
        guard let a = measure() else { return nil }
        try? await Task.sleep(nanoseconds: 40_000_000)
        return (a + (measure() ?? a)) / 2
    }
}
