import CoreVideo
import ImageIO
import QuartzCore
import UIKit
import Vision

/// Runs the on-device detectors (faces, body pose, animals, scene labels, horizon) and brightness
/// sampling for one image. Not thread-safe: use one instance per queue.
final class FrameAnalyzer {
    private let faceRequest: VNDetectFaceRectanglesRequest = {
        let request = VNDetectFaceRectanglesRequest()
        request.revision = VNDetectFaceRectanglesRequestRevision3
        return request
    }()
    private let bodyRequest = VNDetectHumanBodyPoseRequest()
    private let horizonRequest = VNDetectHorizonRequest()
    private let animalRequest = VNRecognizeAnimalsRequest()
    private let classifyRequest = VNClassifyImageRequest()

    // Slower detectors run a few times a second; their latest results are reused in between.
    private var lastAnimalTime: CFTimeInterval = 0
    private var lastClassifyTime: CFTimeInterval = 0
    private var animals: [AnimalInfo] = []
    private var labels: [String: Float] = [:]
    private let animalInterval: CFTimeInterval = 0.25
    private let classifyInterval: CFTimeInterval = 0.6

    /// Live camera frame. Tilt and pitch come from the motion sensors.
    func analyze(pixelBuffer: CVPixelBuffer, motion: MotionState, position: CameraPosition) -> FrameAnalysis? {
        let imageOrientation = motion.orientation.imageOrientation(for: position)
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: imageOrientation, options: [:])
        let now = CACurrentMediaTime()
        var requests: [VNRequest] = [faceRequest, bodyRequest]
        let runAnimals = now - lastAnimalTime >= animalInterval
        let runClassify = now - lastClassifyTime >= classifyInterval
        if runAnimals { requests.append(animalRequest) }
        if runClassify { requests.append(classifyRequest) }
        do {
            try handler.perform(requests)
        } catch {
            return nil
        }
        if runAnimals {
            lastAnimalTime = now
            animals = Self.animals(from: animalRequest)
        }
        if runClassify {
            lastClassifyTime = now
            labels = Self.labels(from: classifyRequest)
        }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let sampler = PixelBufferLumaSampler(pixelBuffer: pixelBuffer, orientation: imageOrientation) else { return nil }
        var analysis = build(orientation: motion.orientation, imageOrientation: imageOrientation,
                             tilt: motion.tiltDegrees, sampler: sampler)
        analysis.cameraPosition = position
        analysis.pitchDegrees = motion.pitchDegrees(for: position)
        analysis.steadySeconds = motion.steadyDuration(now: now)
        analysis.animals = animals
        analysis.labels = labels
        return analysis
    }

    /// Still photo (checking a photo from the library). Tilt comes from horizon detection.
    func analyze(image: UIImage) -> FrameAnalysis? {
        guard let cgImage = image.cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: CGImagePropertyOrientation(image.imageOrientation), options: [:])
        do {
            try handler.perform([faceRequest, bodyRequest, horizonRequest, animalRequest, classifyRequest])
        } catch {
            return nil
        }
        guard let sampler = GrayImageLumaSampler(image: image) else { return nil }
        var tilt: Double?
        if let horizon = horizonRequest.results?.first {
            tilt = Double(horizon.angle) * 180 / .pi
        }
        // The photo is shown upright, so upright coordinates are display coordinates (.up).
        var analysis = build(orientation: .portrait, imageOrientation: .up, tilt: tilt, sampler: sampler)
        analysis.animals = Self.animals(from: animalRequest)
        analysis.labels = Self.labels(from: classifyRequest)
        return analysis
    }

    private func build(orientation: PhysicalOrientation, imageOrientation: CGImagePropertyOrientation,
                       tilt: Double?, sampler: LumaSampler) -> FrameAnalysis {
        let faces: [FaceInfo] = (faceRequest.results ?? []).map { observation in
            let box = NormalizedGeometry.topLeftRect(fromVision: observation.boundingBox)
            let inner = box.insetBy(dx: box.width * 0.18, dy: box.height * 0.15)
            let left = CGRect(x: box.minX + box.width * 0.08, y: box.minY + box.height * 0.25,
                              width: box.width * 0.38, height: box.height * 0.55)
            let right = CGRect(x: box.midX + box.width * 0.04, y: box.minY + box.height * 0.25,
                               width: box.width * 0.38, height: box.height * 0.55)
            return FaceInfo(box: box,
                            yaw: observation.yaw?.doubleValue,
                            meanLuma: sampler.meanLuma(inUpright: inner),
                            leftLuma: sampler.meanLuma(inUpright: left),
                            rightLuma: sampler.meanLuma(inUpright: right))
        }

        let bodies: [BodyInfo] = (bodyRequest.results ?? []).map { observation in
            var joints: [Joint: CGPoint] = [:]
            if let points = try? observation.recognizedPoints(.all) {
                for (name, point) in points where point.confidence > 0.3 {
                    if let joint = Joint(visionName: name) {
                        joints[joint] = NormalizedGeometry.topLeftPoint(fromVision: point.location)
                    }
                }
            }
            return BodyInfo(joints: joints)
        }

        let stats = sampler.globalStats()
        var analysis = FrameAnalysis(orientation: orientation,
                                     imageOrientation: imageOrientation,
                                     tiltDegrees: tilt,
                                     faces: faces,
                                     bodies: bodies,
                                     meanLuma: stats.mean,
                                     highlightFraction: stats.high,
                                     shadowFraction: stats.low)
        analysis.signature = Self.signature(sampler)
        return analysis
    }

    private static func animals(from request: VNRecognizeAnimalsRequest) -> [AnimalInfo] {
        (request.results ?? []).compactMap { observation in
            guard let best = observation.labels.first, best.confidence >= 0.4 else { return nil }
            return AnimalInfo(box: NormalizedGeometry.topLeftRect(fromVision: observation.boundingBox),
                              label: best.identifier,
                              confidence: best.confidence)
        }
    }

    private static func labels(from request: VNClassifyImageRequest) -> [String: Float] {
        let top = (request.results ?? [])
            .filter { $0.confidence >= 0.1 }
            .sorted { $0.confidence > $1.confidence }
            .prefix(25)
        var out: [String: Float] = [:]
        for observation in top { out[observation.identifier] = observation.confidence }
        return out
    }

    /// 8×6 grid of mean brightness in upright coordinates, with the overall mean removed so that a
    /// small exposure change does not count as a new framing.
    private static func signature(_ sampler: LumaSampler) -> [Float] {
        let columns = 6, rows = 8
        var cells: [Float] = []
        cells.reserveCapacity(columns * rows)
        for r in 0..<rows {
            for c in 0..<columns {
                let rect = CGRect(x: CGFloat(c) / CGFloat(columns), y: CGFloat(r) / CGFloat(rows),
                                  width: 1 / CGFloat(columns), height: 1 / CGFloat(rows))
                cells.append(Float(sampler.meanLuma(inUpright: rect)))
            }
        }
        let mean = cells.reduce(0, +) / Float(cells.count)
        return cells.map { $0 - mean }
    }
}

extension Joint {
    init?(visionName name: VNHumanBodyPoseObservation.JointName) {
        switch name {
        case .nose: self = .nose
        case .neck: self = .neck
        case .leftShoulder: self = .leftShoulder
        case .rightShoulder: self = .rightShoulder
        case .leftElbow: self = .leftElbow
        case .rightElbow: self = .rightElbow
        case .leftWrist: self = .leftWrist
        case .rightWrist: self = .rightWrist
        case .leftHip: self = .leftHip
        case .rightHip: self = .rightHip
        case .leftKnee: self = .leftKnee
        case .rightKnee: self = .rightKnee
        case .leftAnkle: self = .leftAnkle
        case .rightAnkle: self = .rightAnkle
        default: return nil
        }
    }
}
