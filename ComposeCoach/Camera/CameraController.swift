import AVFoundation
import Combine
import CoreImage
import Foundation
import QuartzCore
import UIKit

/// Owns the capture session: preview, front/back camera, 0.5/1/2× zoom, metering, photo capture, the
/// frame stream that feeds the analyser, and JPEG snapshots for the cloud model.
final class CameraController: NSObject, ObservableObject {
    enum Status { case idle, running, denied, failed }

    @Published private(set) var status: Status = .idle
    /// Zoom steps as shown to the person (0.5 = ultra wide).
    @Published private(set) var zoomLevels: [CGFloat] = [1, 2]
    @Published private(set) var currentZoom: CGFloat = 1
    @Published private(set) var isCapturing = false
    @Published private(set) var position: CameraPosition = .back

    let session = AVCaptureSession()
    let motion = MotionMonitor()

    /// Called on the main queue for every analysed frame.
    var onAnalysis: ((FrameAnalysis) -> Void)?

    private let sessionQueue = DispatchQueue(label: "camera.session")
    private let analysisQueue = DispatchQueue(label: "camera.analysis", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    // Session queue only.
    private var device: AVCaptureDevice?
    private var input: AVCaptureDeviceInput?
    private var sessionPosition: CameraPosition = .back
    /// Device zoom factor that corresponds to "1×" (2 on the dual-wide virtual camera).
    private var baseZoom: CGFloat = 1
    private var configured = false
    private var captureDelegates: [Int64: PhotoCaptureDelegate] = [:]

    // Analysis queue only.
    private let analyzer = FrameAnalyzer()
    private var lastAnalysisTime: CFTimeInterval = 0
    private let analysisInterval: CFTimeInterval = 0.08
    private var analysisPosition: CameraPosition = .back
    private var snapshotRequests: [(Data?) -> Void] = []
    private lazy var ciContext = CIContext(options: [.cacheIntermediates: false])

    // MARK: Lifecycle

    func start() {
        motion.start()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { self.startSession() } else { self.status = .denied }
                }
            }
        default:
            status = .denied
        }
    }

    func stop() {
        motion.stop()
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func startSession() {
        sessionQueue.async {
            if !self.configured { self.configure() }
            if self.configured && !self.session.isRunning { self.session.startRunning() }
            let ok = self.configured
            DispatchQueue.main.async { self.status = ok ? .running : .failed }
        }
    }

    private static func camera(for position: CameraPosition) -> AVCaptureDevice? {
        switch position {
        case .back:
            return AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        case .front:
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
    }

    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = .photo
        guard let camera = Self.camera(for: .back),
              let newInput = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(newInput) else {
            session.commitConfiguration()
            return
        }
        session.addInput(newInput)
        input = newInput
        device = camera
        sessionPosition = .back

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: analysisQueue)
        guard session.canAddOutput(videoOutput) else {
            session.commitConfiguration()
            return
        }
        session.addOutput(videoOutput)

        guard session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            return
        }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .quality
        session.commitConfiguration()

        applyDeviceSettings(camera, position: .back)
        configured = true
    }

    /// Photo size and zoom steps for the camera now in use. Session queue.
    private func applyDeviceSettings(_ camera: AVCaptureDevice, position: CameraPosition) {
        if let dimensions = Self.preferredPhotoDimensions(for: camera) {
            photoOutput.maxPhotoDimensions = dimensions
        }
        let switchOver = camera.virtualDeviceSwitchOverVideoZoomFactors.first.map { CGFloat(truncating: $0) } ?? 1
        baseZoom = switchOver
        let levels: [CGFloat]
        switch position {
        case .back: levels = switchOver > 1 ? [0.5, 1, 2] : [1, 2]
        case .front: levels = [1]
        }
        do {
            try camera.lockForConfiguration()
            camera.videoZoomFactor = clampedZoomFactor(baseZoom, for: camera)
            camera.unlockForConfiguration()
        } catch {}

        DispatchQueue.main.async {
            self.zoomLevels = levels
            self.currentZoom = 1
            self.position = position
        }
    }

    /// The largest supported size up to about 24 MP (what the system camera saves by default).
    private static func preferredPhotoDimensions(for camera: AVCaptureDevice) -> CMVideoDimensions? {
        let all = camera.activeFormat.supportedMaxPhotoDimensions
        let pixels: (CMVideoDimensions) -> Int = { Int($0.width) * Int($0.height) }
        let upTo24 = all.filter { pixels($0) <= 24_500_000 }
        return upTo24.max(by: { pixels($0) < pixels($1) }) ?? all.min(by: { pixels($0) < pixels($1) })
    }

    // MARK: Front / back

    func switchCamera(completion: @escaping () -> Void = {}) {
        sessionQueue.async {
            guard self.configured else { return }
            let target: CameraPosition = self.sessionPosition == .back ? .front : .back
            guard let camera = Self.camera(for: target),
                  let newInput = try? AVCaptureDeviceInput(device: camera) else { return }
            self.session.beginConfiguration()
            if let old = self.input { self.session.removeInput(old) }
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.input = newInput
                self.device = camera
                self.sessionPosition = target
            } else if let old = self.input, self.session.canAddInput(old) {
                self.session.addInput(old)
            }
            self.session.commitConfiguration()
            guard self.sessionPosition == target else { return }
            self.applyDeviceSettings(camera, position: target)
            self.analysisQueue.async {
                self.analysisPosition = target
            }
            DispatchQueue.main.async(execute: completion)
        }
    }

    // MARK: Zoom

    func setZoom(_ level: CGFloat) {
        sessionQueue.async {
            guard let camera = self.device else { return }
            do {
                try camera.lockForConfiguration()
                camera.ramp(toVideoZoomFactor: self.clampedZoomFactor(level * self.baseZoom, for: camera), withRate: 8)
                camera.unlockForConfiguration()
            } catch {
                return
            }
            DispatchQueue.main.async { self.currentZoom = level }
        }
    }

    private func clampedZoomFactor(_ factor: CGFloat, for camera: AVCaptureDevice) -> CGFloat {
        let upper = min(camera.maxAvailableVideoZoomFactor, baseZoom * 10)
        return min(max(factor, camera.minAvailableVideoZoomFactor), upper)
    }

    // MARK: Metering

    /// `point` in the device's point-of-interest space (native buffer, top-left origin).
    func meter(atDevicePoint point: CGPoint) {
        sessionQueue.async {
            guard let camera = self.device else { return }
            do {
                try camera.lockForConfiguration()
                if camera.isFocusPointOfInterestSupported && camera.isFocusModeSupported(.autoFocus) {
                    camera.focusPointOfInterest = point
                    camera.focusMode = .autoFocus
                }
                if camera.isExposurePointOfInterestSupported && camera.isExposureModeSupported(.continuousAutoExposure) {
                    camera.exposurePointOfInterest = point
                    camera.exposureMode = .continuousAutoExposure
                }
                camera.unlockForConfiguration()
            } catch {}
        }
        DispatchQueue.main.async { Haptics.tap() }
    }

    /// `point` in upright coordinates, as produced by the analyser for this frame orientation.
    func meter(atUprightPoint point: CGPoint, imageOrientation: CGImagePropertyOrientation) {
        meter(atDevicePoint: NormalizedGeometry.storedFromUpright(point, imageOrientation))
    }

    // MARK: Snapshot for the cloud model

    /// JPEG of the next frame, upright as the person sees it, long edge at most `maxLongEdge`.
    /// The completion runs on the analysis queue.
    func requestSnapshot(completion: @escaping (Data?) -> Void) {
        analysisQueue.async {
            self.snapshotRequests.append(completion)
        }
    }

    private func makeJPEG(_ pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation,
                          maxLongEdge: CGFloat = 1024) -> Data? {
        var image = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        let longEdge = max(image.extent.width, image.extent.height)
        if longEdge > maxLongEdge {
            let scale = maxLongEdge / longEdge
            image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let options = [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.72]
        return ciContext.jpegRepresentation(of: image, colorSpace: colorSpace, options: options)
    }

    // MARK: Capture

    /// Takes a photo at the highest quality setting and saves it as HEIC to the photo library.
    /// `note` (score and advice) is written into the photo's description metadata.
    func capturePhoto(orientation: PhysicalOrientation, note: String? = nil,
                      completion: @escaping (_ saved: Bool, _ assetID: String?) -> Void) {
        isCapturing = true
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.configured else {
                DispatchQueue.main.async { self.isCapturing = false; completion(false, nil) }
                return
            }
            if let connection = self.photoOutput.connection(with: .video) {
                if connection.isVideoRotationAngleSupported(orientation.captureRotationAngle) {
                    connection.videoRotationAngle = orientation.captureRotationAngle
                }
                // Selfies are saved the way they looked on screen, like the system camera does.
                if connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = self.sessionPosition == .front
                }
            }
            let settings: AVCapturePhotoSettings
            if self.photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings()
            }
            settings.photoQualityPrioritization = .quality
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions

            let id = settings.uniqueID
            let delegate = PhotoCaptureDelegate(note: note) { [weak self] data in
                guard let self = self else { return }
                self.sessionQueue.async { self.captureDelegates[id] = nil }
                guard let data = data else {
                    DispatchQueue.main.async { self.isCapturing = false; completion(false, nil) }
                    return
                }
                PhotoSaver.save(data) { saved, assetID in
                    DispatchQueue.main.async { self.isCapturing = false; completion(saved, assetID) }
                }
            }
            self.captureDelegates[id] = delegate
            self.photoOutput.capturePhoto(with: settings, delegate: delegate)
        }
    }
}

// MARK: - Frame stream

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let motionState = motion.state

        if !snapshotRequests.isEmpty {
            let requests = snapshotRequests
            snapshotRequests = []
            let jpeg = makeJPEG(pixelBuffer, orientation: motionState.orientation.imageOrientation(for: analysisPosition))
            for request in requests { request(jpeg) }
        }

        let now = CACurrentMediaTime()
        guard now - lastAnalysisTime >= analysisInterval else { return }
        lastAnalysisTime = now
        guard let analysis = analyzer.analyze(pixelBuffer: pixelBuffer, motion: motionState, position: analysisPosition) else { return }
        DispatchQueue.main.async {
            self.onAnalysis?(analysis)
        }
    }
}
