import AVFoundation
import SwiftUI
import UIKit

/// UIView backed by the capture preview layer; tapping it meters at that spot.
final class PreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        // layerClass guarantees the type.
        return layer as! AVCaptureVideoPreviewLayer
    }

    var onTapDevicePoint: ((CGPoint) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .black
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        let point = previewLayer.captureDevicePointConverted(fromLayerPoint: recognizer.location(in: self))
        onTapDevicePoint?(point)
    }

    /// Keep the preview portrait; the UI never rotates.
    func lockPortrait() {
        if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(90),
           connection.videoRotationAngle != 90 {
            connection.videoRotationAngle = 90
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        lockPortrait()
    }
}

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    var onTap: (CGPoint) -> Void

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.onTapDevicePoint = onTap
        view.lockPortrait()
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.onTapDevicePoint = onTap
        uiView.lockPortrait()
    }
}
