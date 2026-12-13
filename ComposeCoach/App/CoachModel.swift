import Combine
import CoreGraphics
import Foundation
import QuartzCore

/// Turns each analysed frame into what the screen shows: the scene, one suggestion at a time (from the
/// on-device rules or the cloud model), or "good to shoot" (green frame plus a haptic tap).
final class CoachModel: ObservableObject {
    @Published private(set) var current: Suggestion?
    @Published private(set) var readyToShoot = false
    @Published private(set) var analysis: FrameAnalysis?
    @Published private(set) var orientation: PhysicalOrientation = .portrait
    /// Scene in effect: the manual choice if there is one, otherwise the detected scene.
    @Published private(set) var scene: SceneKind = .portrait
    @Published private(set) var autoScene: SceneKind = .portrait
    /// Nil = automatic.
    @Published var sceneOverride: SceneKind? {
        didSet {
            if sceneOverride != oldValue {
                log.record("scene_override", ["scene": sceneOverride?.rawValue ?? "auto"])
            }
        }
    }

    let cloud = CloudCoach()

    private let stabilizer = SuggestionStabilizer()
    private let classifier = SceneClassifier()
    private let log = SuggestionLog.shared
    private var lastHaptic: TimeInterval = 0
    private var lastLoggedScene: SceneKind?
    private var cloudChange: AnyCancellable?
    private var lastLocal: [Suggestion] = []

    init() {
        // Re-publish when the cloud coach changes, so views observing only this model refresh.
        cloudChange = cloud.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    /// Main queue.
    func ingest(analysis a: FrameAnalysis, zoom: CGFloat) {
        let now = CACurrentMediaTime()

        let detected = classifier.update(a, now: now)
        if autoScene != detected { autoScene = detected }
        let effective = sceneOverride ?? detected
        if scene != effective { scene = effective }
        if lastLoggedScene != effective {
            log.record("scene", ["scene": effective.rawValue, "manual": sceneOverride != nil])
            lastLoggedScene = effective
        }

        let context = RuleContext(scene: effective, zoom: zoom)
        let suppressed = cloud.suppressed
        let candidates = RuleEngine.evaluate(a, context: context).filter { !suppressed.contains($0.id) }
        let output = stabilizer.update(candidates, now: now)

        for s in output.activated {
            log.record("shown", ["rule": s.id, "scene": effective.rawValue])
        }
        for (s, duration) in output.resolved {
            log.record("resolved", ["rule": s.id, "seconds": (duration * 10).rounded() / 10])
        }
        cloud.frame(a, scene: effective, sceneIsManual: sceneOverride != nil, zoom: zoom, local: candidates)
        lastLocal = candidates

        // One suggestion per framing. While the cloud model is in charge, the on-device findings only go
        // to the model (so the two never disagree on screen); without it, the on-device rules speak.
        let next: Suggestion?
        let ready: Bool
        if cloud.isActive {
            next = cloud.currentSuggestion
            ready = cloud.saysGood
        } else {
            next = output.current
            ready = output.allClear
        }
        if ready != readyToShoot {
            readyToShoot = ready
            if ready && now - lastHaptic > 3 {
                Haptics.success()
                lastHaptic = now
            }
        }
        if current != next {
            if let tip = next, tip.isCloud, current?.id != tip.id {
                log.record("cloud_shown", ["card": tip.id, "scene": effective.rawValue])
            }
            current = next
        }
        if orientation != a.orientation {
            orientation = a.orientation
        }
        analysis = a
    }

    func reset() {
        stabilizer.reset()
        cloud.reset()
        current = nil
        readyToShoot = false
    }

    func cameraSwitched() {
        stabilizer.reset()
        classifier.reset(to: .portrait)
        cloud.reset()
        current = nil
    }

    /// Called when the shutter is pressed: what the model said about this framing, for the photo's
    /// metadata and the shot log.
    func makeShotDraft(settings: AppSettings) -> ShotDraft {
        var opinions: [ShotOpinion] = []
        if let advice = cloud.advice {
            opinions.append(ShotOpinion(advice, modelName: ModelCatalog.shared.model(id: advice.model)?.displayName ?? advice.model))
        }
        for entry in cloud.compare.values where entry.model.id != cloud.advice?.model {
            if let a = entry.advice {
                opinions.append(ShotOpinion(a, modelName: entry.model.displayName))
            }
        }
        var record = ShotRecord(scene: scene.rawValue,
                                matchesFrame: !cloud.isStale,
                                opinions: opinions,
                                localRules: lastLocal.map { $0.id })
        record.ready = readyToShoot
        let ready = readyToShoot
        let note = opinions.first.map { Self.note(for: $0, stale: cloud.isStale, ready: ready, settings: settings) }
        return ShotDraft(record: record, jpeg: opinions.isEmpty ? nil : cloud.adviceJPEG, note: note)
    }

    /// Text written into the photo: model, score, verdict, the suggestion and the dimension scores.
    static func note(for o: ShotOpinion, stale: Bool, ready: Bool, settings: AppSettings) -> String {
        var lines: [String] = []
        var head = "构图助手 ComposeCoach · \(o.modelName)"
        if let score = o.score { head += " · " + settings.t(.scoreLabel, ["\(score)"]) }
        lines.append(head)
        if let verdict = o.verdict { lines.append(settings.t(.verdictLabel) + "：" + verdict) }
        if o.good || ready {
            lines.append(settings.t(.readyToShoot))
        }
        if !o.good, let tip = o.suggestion {
            lines.append(settings.t(.problemsLabel) + "：" + tip + (o.why.map { "（\($0)）" } ?? ""))
        }
        let dims = CloudAdvice.dimensionKeys.compactMap { key in
            o.dims[key].map { settings.t(CloudAdvice.dimensionName(key)) + "\($0)" }
        }
        if !dims.isEmpty { lines.append(dims.joined(separator: " ")) }
        if stale { lines.append(settings.t(.adviceStale)) }
        return lines.joined(separator: "\n")
    }

    func photoTaken(saved: Bool, assetID: String?, draft: ShotDraft) {
        ShotStore.shared.add(draft, saved: saved, assetID: assetID)
        var fields: [String: Any] = ["saved": saved, "ready": readyToShoot, "scene": scene.rawValue,
                                     "cloud": cloud.isActive]
        if let id = current?.id { fields["openRule"] = id }
        if let o = draft.record.opinions.first {
            fields["cloudScore"] = o.score ?? -1
            fields["cloudTip"] = o.card ?? ""
        }
        if let assetID = assetID { fields["asset"] = assetID }
        log.record("captured", fields)
    }
}
