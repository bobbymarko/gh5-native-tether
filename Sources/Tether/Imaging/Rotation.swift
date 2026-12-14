import CoreGraphics
import CoreImage
import ImageIO

/// How far to turn live view clockwise, for shooting with the camera on its side or upside down. The camera sends
/// live view the way the sensor sees it; photos already carry their orientation, so this only turns live view.
enum Rotation: Int, CaseIterable {
    case none = 0, right = 90, upsideDown = 180, left = 270

    var next: Rotation { Rotation(rawValue: (rawValue + 90) % 360)! }
    var previous: Rotation { Rotation(rawValue: (rawValue + 270) % 360)! }
    var sideways: Bool { self == .right || self == .left }
    var label: String { self == .none ? "" : "\(rawValue)°" }

    /// Turns an image clockwise by this much, with its extent back at the origin.
    func apply(to image: CIImage) -> CIImage {
        let orientation: CGImagePropertyOrientation
        switch self {
        case .none: return image
        case .right: orientation = .right
        case .upsideDown: orientation = .down
        case .left: orientation = .left
        }
        let turned = image.oriented(orientation)
        return turned.transformed(by: CGAffineTransform(translationX: -turned.extent.minX, y: -turned.extent.minY))
    }

    /// The size of a frame once turned.
    func apply(to size: CGSize) -> CGSize { sideways ? CGSize(width: size.height, height: size.width) : size }

    /// Maps a point in the turned picture (0–1 from the top left) to the same spot in the camera's own frame.
    func toCamera(_ p: CGPoint) -> CGPoint {
        switch self {
        case .none: return p
        case .right: return CGPoint(x: p.y, y: 1 - p.x)
        case .upsideDown: return CGPoint(x: 1 - p.x, y: 1 - p.y)
        case .left: return CGPoint(x: 1 - p.y, y: p.x)
        }
    }
}
