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

    /// Mean difference (0–1) between two frames in the same square as `measure`. A still scene barely changes;
    /// the camera's zebra stripes crawl from frame to frame.
    static func change(from a: Data, to b: Data, at point: CGPoint, size: CGFloat = 0.05) -> Double? {
        guard let first = CIImage(data: a), let second = CIImage(data: b), first.extent == second.extent else { return nil }
        let e = first.extent
        let side = max(16, e.width * size)
        let rect = CGRect(x: e.minX + point.x * e.width - side / 2,
                          y: e.minY + (1 - point.y) * e.height - side / 2,
                          width: side, height: side).intersection(e)
        guard !rect.isEmpty,
              let diff = CIFilter(name: "CIDifferenceBlendMode", parameters: [kCIInputImageKey: second.cropped(to: rect),
                                                                              kCIInputBackgroundImageKey: first.cropped(to: rect)])?.outputImage,
              let avg = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: diff,
                                                                    kCIInputExtentKey: CIVector(cgRect: rect)])?.outputImage
        else { return nil }
        var px = [Float](repeating: 0, count: 4)
        context.render(avg, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
        return Double(px[0] + px[1] + px[2]) / 3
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

    /// Below this the spot is a blur with no edges at all.
    private let floor = 0.0008

    func run() async throws {
        guard let start = await sample() else { throw Failure.noDetail }

        // Coarse sweep with fast jogs. While the picture is still a flat blur, jump two steps per look. Go one way
        // until sharpness has clearly peaked and fallen; turn around once if that way only gets worse or stays flat.
        var near = true
        var best = start
        var position = 0          // in coarse jogs from the start, + toward near
        var bestPosition = 0
        var turned = false
        var sinceBest = 0         // jogs since the best
        var jogs = 0
        while jogs < 90 {
            let plateau = best < max(start, floor) * 1.15
            let jumps = plateau ? 2 : 1
            for _ in 0..<jumps { try await jog(near: near, coarse.drive, coarse.seconds) }
            position += near ? jumps : -jumps
            jogs += jumps
            guard let s = await sample() else { break }
            if s > best * 1.05 { best = s; bestPosition = position; sinceBest = 0 } else { sinceBest += jumps }
            if best > max(start, floor) * 1.3 && s < best * 0.6 { break }     // past the peak
            let wrongWay = best <= max(start, floor) * 1.05 && (s < start * 0.8 || sinceBest >= 20)
            if wrongWay && !turned {
                // Back past the start in one go and keep sweeping the other way.
                turned = true
                near.toggle()
                let back = abs(position)
                for _ in 0..<back { try await jog(near: near, coarse.drive, coarse.seconds) }
                position = 0
                sinceBest = 0
                continue
            }
            // Worse both ways from the start: it was already in focus.
            if turned && best <= max(start, floor) * 1.05 && s < start * 0.5 { break }
            if sinceBest >= 20 && turned { break }
        }
        guard best >= floor else { throw Failure.noDetail }

        // Back to the sharpest coarse position, then climb with slow jogs in whichever direction improves.
        let back = position - bestPosition
        for _ in 0..<abs(back) { try await jog(near: back < 0, coarse.drive, coarse.seconds) }
        var here = await sample() ?? best
        for direction in [back < 0, back >= 0] {   // first keep going the way we came back, then the other way
            var climbed = false
            for _ in 0..<12 {
                try await jog(near: direction, fine.drive, fine.seconds)
                guard let s = await sample() else { return }
                if s > here * 1.02 { here = s; climbed = true; continue }
                try await jog(near: !direction, fine.drive, fine.seconds)   // step back onto the peak
                break
            }
            if climbed { return }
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
