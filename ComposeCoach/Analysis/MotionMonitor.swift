import CoreMotion
import Foundation
import QuartzCore

struct MotionState {
    var orientation: PhysicalOrientation = .portrait
    /// Positive: phone turned clockwise from level. Nil when pointing straight up or down.
    var tiltDegrees: Double?
    /// Where the back camera points: +90 straight up, 0 at the horizon, -90 straight down.
    var backCameraPitchDegrees: Double = 0
    /// The phone is being held still.
    var isSteady: Bool = false
    /// CACurrentMediaTime() when the phone last became still; nil while it moves.
    var steadySince: CFTimeInterval?

    /// Pitch of the camera in use (the front camera looks the other way).
    func pitchDegrees(for position: CameraPosition) -> Double {
        position == .back ? backCameraPitchDegrees : -backCameraPitchDegrees
    }

    func steadyDuration(now: CFTimeInterval = CACurrentMediaTime()) -> CFTimeInterval {
        guard isSteady, let since = steadySince else { return 0 }
        return now - since
    }
}

/// Reads gravity to tell how the phone is held, how far it is from level and where the camera points.
final class MotionMonitor {
    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "motion"
        q.maxConcurrentOperationCount = 1
        return q
    }()
    private let lock = NSLock()
    private var current = MotionState()
    private var smoothedRate: Double = 0

    var state: MotionState {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self = self, let motion = motion else { return }
            self.process(motion)
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }

    private func process(_ motion: CMDeviceMotion) {
        let g = motion.gravity
        let r = motion.rotationRate
        let rate = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()

        lock.lock()
        defer { lock.unlock() }
        smoothedRate = smoothedRate * 0.8 + rate * 0.2
        let steady = smoothedRate < 0.15
        if steady && !current.isSteady {
            current.steadySince = CACurrentMediaTime()
        } else if !steady {
            current.steadySince = nil
        }
        current.isSteady = steady

        // The back camera looks along -z: gravity z = -1 when it points straight down.
        current.backCameraPitchDegrees = asin(max(-1, min(1, g.z))) * 180 / .pi

        // Camera pointing almost straight down (food from above) or up: no meaningful horizon.
        if abs(g.z) > 0.85 {
            current.tiltDegrees = nil
            return
        }
        // Rotation of the phone in the screen plane, clockwise positive, 0 = upright portrait.
        let phi = atan2(g.x, -g.y) * 180 / .pi
        let nearest = (phi / 90).rounded() * 90
        if abs(phi - nearest) < 30 {
            switch Int(nearest) {
            case 0: current.orientation = .portrait
            case -90: current.orientation = .landscapeLeft
            case 90: current.orientation = .landscapeRight
            default: current.orientation = .portraitUpsideDown
            }
        }
        let reference: Double
        switch current.orientation {
        case .portrait: reference = 0
        case .landscapeLeft: reference = -90
        case .landscapeRight: reference = 90
        case .portraitUpsideDown: reference = phi >= 0 ? 180 : -180
        }
        current.tiltDegrees = phi - reference
    }
}
