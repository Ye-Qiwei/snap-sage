import AVFoundation
import ImageIO
import Photos

/// Collects the encoded photo for one capture and reports once the capture has finished.
/// When a note is given it is written into the photo's description fields (TIFF ImageDescription,
/// EXIF UserComment, IPTC Caption), so the score and advice travel with the photo.
final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let completion: (Data?) -> Void
    private let note: String?
    private var data: Data?

    init(note: String? = nil, completion: @escaping (Data?) -> Void) {
        self.note = note
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil else { return }
        if let note = note {
            data = photo.fileDataRepresentation(with: MetadataNote(note))
        }
        if data == nil {
            data = photo.fileDataRepresentation()
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        completion(error == nil ? data : nil)
    }
}

/// Adds a text note to the photo's metadata without re-encoding the picture.
private final class MetadataNote: NSObject, AVCapturePhotoFileDataRepresentationCustomizer {
    private let note: String

    init(_ note: String) {
        self.note = note
    }

    func replacementMetadata(for photo: AVCapturePhoto) -> [String: Any]? {
        var metadata = photo.metadata
        var tiff = metadata[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        tiff[kCGImagePropertyTIFFImageDescription as String] = note
        metadata[kCGImagePropertyTIFFDictionary as String] = tiff
        var exif = metadata[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        exif[kCGImagePropertyExifUserComment as String] = note
        metadata[kCGImagePropertyExifDictionary as String] = exif
        var iptc = metadata[kCGImagePropertyIPTCDictionary as String] as? [String: Any] ?? [:]
        iptc[kCGImagePropertyIPTCCaptionAbstract as String] = note
        metadata[kCGImagePropertyIPTCDictionary as String] = iptc
        return metadata
    }
}

enum PhotoSaver {
    /// Saves encoded photo data (HEIC) to the library with add-only access.
    static func save(_ data: Data, completion: @escaping (_ saved: Bool, _ assetID: String?) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                completion(false, nil)
                return
            }
            var assetID: String?
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
                assetID = request.placeholderForCreatedAsset?.localIdentifier
            }, completionHandler: { success, _ in
                completion(success, success ? assetID : nil)
            })
        }
    }
}
