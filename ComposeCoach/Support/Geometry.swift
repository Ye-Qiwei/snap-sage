import CoreGraphics
import ImageIO
import UIKit

/// Which camera is in use. The front camera's picture is shown and analysed mirrored, like a mirror.
enum CameraPosition: String {
    case back, front
}

/// How the phone is physically held, worked out from gravity (the UI itself stays portrait).
enum PhysicalOrientation: String {
    case portrait, landscapeLeft, landscapeRight, portraitUpsideDown

    /// EXIF orientation of the back camera's native buffer when the phone is held this way.
    var backCameraImageOrientation: CGImagePropertyOrientation {
        imageOrientation(for: .back)
    }

    /// EXIF orientation that turns the camera's native buffer into the picture as the person sees it on
    /// screen (mirrored for the front camera).
    func imageOrientation(for position: CameraPosition) -> CGImagePropertyOrientation {
        switch (position, self) {
        case (.back, .portrait): return .right
        case (.back, .landscapeLeft): return .up
        case (.back, .landscapeRight): return .down
        case (.back, .portraitUpsideDown): return .left
        case (.front, .portrait): return .leftMirrored
        case (.front, .landscapeLeft): return .downMirrored
        case (.front, .landscapeRight): return .upMirrored
        case (.front, .portraitUpsideDown): return .rightMirrored
        }
    }

    /// Clockwise rotation for UI elements so that they read upright for the person holding the phone.
    var uiRotationDegrees: Double {
        switch self {
        case .portrait: return 0
        case .landscapeLeft: return 90
        case .landscapeRight: return -90
        case .portraitUpsideDown: return 180
        }
    }

    /// videoRotationAngle for the photo connection, so saved photos come out upright.
    var captureRotationAngle: CGFloat {
        switch self {
        case .portrait: return 90
        case .landscapeLeft: return 0
        case .landscapeRight: return 180
        case .portraitUpsideDown: return 270
        }
    }

    var isLandscape: Bool { self == .landscapeLeft || self == .landscapeRight }
}

/// Coordinate helpers. All analysis coordinates are normalized (0...1) with a top-left origin, in the
/// "upright" image: the picture as the person holding the phone sees it.
enum NormalizedGeometry {
    /// Upright image → native camera buffer (also the device's point-of-interest space).
    /// Follows the EXIF definitions: which stored row/column ends up at the upright top/left.
    static func storedFromUpright(_ p: CGPoint, _ orientation: CGImagePropertyOrientation) -> CGPoint {
        switch orientation {
        case .up: return p
        case .upMirrored: return CGPoint(x: 1 - p.x, y: p.y)
        case .down: return CGPoint(x: 1 - p.x, y: 1 - p.y)
        case .downMirrored: return CGPoint(x: p.x, y: 1 - p.y)
        case .right: return CGPoint(x: p.y, y: 1 - p.x)
        case .rightMirrored: return CGPoint(x: 1 - p.y, y: 1 - p.x)
        case .left: return CGPoint(x: 1 - p.y, y: p.x)
        case .leftMirrored: return CGPoint(x: p.y, y: p.x)
        @unknown default: return p
        }
    }

    /// Native camera buffer → the portrait preview on screen (back camera; the preview is rotated 90°).
    static func displayFromStored(_ s: CGPoint) -> CGPoint {
        CGPoint(x: 1 - s.y, y: s.x)
    }

    /// Upright picture → the portrait preview on screen. The two differ only by how the phone is turned,
    /// so this depends on the hand-held orientation and not on which camera is used.
    static func displayFromUpright(_ p: CGPoint, _ orientation: CGImagePropertyOrientation) -> CGPoint {
        switch orientation {
        case .right, .leftMirrored: return p
        case .up, .downMirrored: return CGPoint(x: 1 - p.y, y: p.x)
        case .down, .upMirrored: return CGPoint(x: p.y, y: 1 - p.x)
        case .left, .rightMirrored: return CGPoint(x: 1 - p.x, y: 1 - p.y)
        @unknown default: return p
        }
    }

    /// Maps a rect through a point transform made of 90° rotations and flips.
    static func mapRect(_ r: CGRect, _ transform: (CGPoint) -> CGPoint) -> CGRect {
        let a = transform(CGPoint(x: r.minX, y: r.minY))
        let b = transform(CGPoint(x: r.maxX, y: r.maxY))
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// Vision uses a bottom-left origin.
    static func topLeftRect(fromVision r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height)
    }

    static func topLeftPoint(fromVision p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: 1 - p.y)
    }

    static func scaled(_ r: CGRect, to size: CGSize) -> CGRect {
        CGRect(x: r.minX * size.width, y: r.minY * size.height, width: r.width * size.width, height: r.height * size.height)
    }

    static func scaled(_ p: CGPoint, to size: CGSize) -> CGPoint {
        CGPoint(x: p.x * size.width, y: p.y * size.height)
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
