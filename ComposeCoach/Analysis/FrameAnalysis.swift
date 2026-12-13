import CoreGraphics
import ImageIO

/// Body joints the rules care about. "left/right" are the person's own left and right.
enum Joint: String, CaseIterable, Hashable {
    case nose, neck
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
    case leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle
}

struct FaceInfo {
    /// Upright, normalized, top-left origin.
    var box: CGRect
    /// Radians; nil when Vision gives none.
    var yaw: Double?
    /// Mean luma 0...1 of the inner face.
    var meanLuma: Double
    /// Mean luma of the face's half on the left / right of the frame.
    var leftLuma: Double
    var rightLuma: Double

    var area: CGFloat { box.width * box.height }
    var center: CGPoint { CGPoint(x: box.midX, y: box.midY) }
}

struct BodyInfo {
    /// Upright, normalized, top-left origin; only joints Vision is reasonably sure about.
    var joints: [Joint: CGPoint]

    func points(_ names: [Joint]) -> [CGPoint] { names.compactMap { joints[$0] } }

    /// Smallest box around the detected joints.
    var extent: CGRect? {
        let all = Array(joints.values)
        guard let first = all.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in all {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

/// A cat or dog found by Vision.
struct AnimalInfo {
    /// Upright, normalized, top-left origin.
    var box: CGRect
    /// "Cat" or "Dog".
    var label: String
    var confidence: Float

    var area: CGFloat { box.width * box.height }
}

/// Everything the rules need to know about one frame.
struct FrameAnalysis {
    var orientation: PhysicalOrientation
    /// How upright coordinates relate to the camera buffer (for drawing on the preview and metering).
    var imageOrientation: CGImagePropertyOrientation
    var cameraPosition: CameraPosition = .back
    /// Positive: the phone is turned clockwise from level. Nil when unknown (pointing straight up/down).
    var tiltDegrees: Double?
    /// Where the camera in use points: +90 up, 0 level, -90 down. Nil for still photos.
    var pitchDegrees: Double?
    /// How long the phone has been held still (0 while moving).
    var steadySeconds: Double = 0
    var faces: [FaceInfo]
    var bodies: [BodyInfo]
    var animals: [AnimalInfo] = []
    /// Scene labels from Vision's image classifier (identifier → confidence), refreshed a few times a second.
    var labels: [String: Float] = [:]
    /// Whole-frame luma statistics (0...1, fractions of sampled pixels).
    var meanLuma: Double
    var highlightFraction: Double
    var shadowFraction: Double
    /// Coarse brightness layout (8×6 cells, mean removed): used to tell when the framing has changed.
    var signature: [Float] = []

    var largestFace: FaceInfo? { faces.max(by: { $0.area < $1.area }) }
    var mainBody: BodyInfo? { bodies.filter { $0.joints.count >= 4 }.max(by: { $0.joints.count < $1.joints.count }) }
    var mainAnimal: AnimalInfo? { animals.max(by: { $0.area < $1.area }) }

    /// Mean absolute difference between two framings' signatures (0 = identical).
    static func signatureDistance(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return .infinity }
        var sum: Float = 0
        for i in 0..<a.count { sum += abs(a[i] - b[i]) }
        return sum / Float(a.count)
    }
}
