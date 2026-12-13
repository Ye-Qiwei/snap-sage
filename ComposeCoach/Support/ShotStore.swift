import Foundation
import UIKit

/// What the model said about the frame when a photo was taken.
struct ShotOpinion: Codable, Equatable {
    var model: String
    var modelName: String
    var score: Int?
    var good: Bool
    var verdict: String?
    var strengths: [String]
    var dims: [String: Int]
    var suggestion: String?
    var why: String?
    var card: String?
    var latency: Double

    init(_ advice: CloudAdvice, modelName: String) {
        model = advice.model
        self.modelName = modelName
        score = advice.score
        good = advice.good
        verdict = advice.verdict
        strengths = advice.strengths
        dims = advice.dims
        let tip = advice.suggestions.first
        suggestion = tip?.rawText
        why = tip?.detail
        card = tip?.id
        latency = advice.latency
    }
}

/// One photo taken in the app, with the advice it was taken under.
struct ShotRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var assetID: String?
    var scene: String
    /// False when the framing had moved after the advice was given (it describes the earlier framing).
    var matchesFrame: Bool
    /// The chosen model first, then the compare model.
    var opinions: [ShotOpinion]
    /// On-device findings at the moment of the shot (rule ids).
    var localRules: [String]
    /// File name of the frame the model looked at.
    var snapshot: String?
    /// The app showed "good to shoot" when the shutter was pressed.
    var ready: Bool?
}

/// Everything known at the moment the shutter is pressed; turned into a record once the photo is saved.
struct ShotDraft {
    var record: ShotRecord
    var jpeg: Data?
    /// Text written into the photo's description metadata.
    var note: String?
}

/// Local-only list of shots with their scores and advice (Application Support/shots). Never uploaded.
final class ShotStore: ObservableObject {
    static let shared = ShotStore()

    @Published private(set) var records: [ShotRecord] = []

    private let dir: URL
    private let index: URL
    private let maxRecords = 500

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dir = base.appendingPathComponent("shots", isDirectory: true)
        index = dir.appendingPathComponent("shots.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: index),
           let saved = try? JSONDecoder().decode([ShotRecord].self, from: data) {
            records = saved
        }
    }

    /// Main thread.
    func add(_ draft: ShotDraft, saved: Bool, assetID: String?) {
        var record = draft.record
        record.assetID = saved ? assetID : nil
        if let jpeg = draft.jpeg {
            let name = record.id.uuidString + ".jpg"
            if (try? jpeg.write(to: dir.appendingPathComponent(name))) != nil {
                record.snapshot = name
            }
        }
        records.insert(record, at: 0)
        if records.count > maxRecords {
            for old in records[maxRecords...] {
                if let name = old.snapshot { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
            }
            records = Array(records.prefix(maxRecords))
        }
        save()
    }

    func image(for record: ShotRecord) -> UIImage? {
        guard let name = record.snapshot else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent(name).path)
    }

    func clear() {
        records = []
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: index, options: .atomic)
        }
    }
}
