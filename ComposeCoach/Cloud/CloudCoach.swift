import Combine
import CoreGraphics
import Foundation
import Network
import QuartzCore

/// Decides when to ask the cloud model about the current framing, keeps its answer until the framing
/// changes, and reports what it is doing. One request per framing: it waits until the phone has been
/// held still for a moment, and asks again only when the picture changes or the person taps "Look again".
/// Main thread only.
final class CloudCoach: ObservableObject {
    enum Status: Equatable {
        case off
        case noKey(LLMProviderID)
        case offline
        case overBudget
        case waiting
        case thinking(String)
        case ready(latency: Double)
        case failed(String)
    }

    /// Why the frame counts as ready to shoot.
    enum ReadyReason: Equatable {
        case modelGood          // the model found nothing worth changing
        case scoreReached       // score at or above the target, no clear mistake left
        case diminishingReturns // several rounds, the score stopped rising and is close to the target
    }

    /// One answer in the current sequence of adjustments (same scene, close together in time).
    struct Round {
        var time: CFTimeInterval
        var scene: SceneKind
        var score: Int?
        var tip: String?
        /// Model priority 1–5 of the tip (4–5 = clear mistake).
        var tipPriority: Int
    }

    struct CompareEntry: Equatable {
        var model: LLMModel
        var advice: CloudAdvice?
        var error: String?
        var pending: Bool
    }

    @Published private(set) var status: Status = .waiting
    /// The active provider's advice for the latest framing.
    @Published private(set) var advice: CloudAdvice?
    /// The framing moved since `advice` was given; it stays on screen, dimmed, until a new one arrives.
    @Published private(set) var isStale = false
    @Published private(set) var index = 0
    /// Compare mode: both models' answers for the same frame, keyed by model id.
    @Published private(set) var compare: [String: CompareEntry] = [:]
    /// The frame the current advice is about (what the model saw), kept to save with the photo.
    private(set) var adviceJPEG: Data?

    weak var settings: AppSettings?
    /// Supplies a JPEG of the current frame (upright, as the person sees it).
    var snapshot: ((@escaping (Data?) -> Void) -> Void)?

    // Tuning.
    var steadySeconds: Double = 1.0
    var changeThreshold: Float = 0.06
    var changeHold: CFTimeInterval = 0.5
    var minInterval: CFTimeInterval = 2
    var staleTimeout: CFTimeInterval = 12

    private let keys = APIKeys.shared
    private let usage = UsageStore.shared
    private let log = SuggestionLog.shared

    private var generation = 0
    private var requestedGeneration = -1
    private var requestedSignature: [Float] = []
    private var requestedScene: SceneKind?
    private var requestedZoom: CGFloat = 1
    private var requestedPosition: CameraPosition = .back
    private var requestedOrientation: PhysicalOrientation = .portrait
    private var changeSince: CFTimeInterval?
    private var staleSince: CFTimeInterval = 0
    private var lastRequest: CFTimeInterval = -100
    private var retryAt: CFTimeInterval = 0
    private var force = false
    private var pending = 0
    private var online = true
    private var blockedProvider: LLMProviderID?
    /// Answers in the current sequence of adjustments, oldest first.
    private(set) var rounds: [Round] = []
    /// Set with each new advice.
    @Published private(set) var readyReason: ReadyReason?
    /// A new sequence starts after this long without an answer, or when the scene changes.
    var sessionGap: CFTimeInterval = 30
    var maxRounds = 4
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            DispatchQueue.main.async { self?.online = ok }
        }
        monitor.start(queue: DispatchQueue(label: "cloud.network"))
    }

    deinit {
        monitor.cancel()
    }

    /// The one suggestion for this framing (none once the frame counts as ready).
    var currentSuggestion: Suggestion? {
        guard let advice = advice, readyReason == nil else { return nil }
        return advice.suggestions.first
    }

    /// Cloud advice is in charge: on-device rules stay quiet and only feed the model.
    /// Falls back to the on-device rules when the cloud is off, has no key, is offline, over budget or failing.
    var isActive: Bool {
        switch status {
        case .off, .noKey, .offline, .overBudget, .failed: return false
        case .waiting, .thinking, .ready: return true
        }
    }

    var suggestionCount: Int { advice?.suggestions.count ?? 0 }

    /// On-device rules the model judged deliberate for this framing.
    var suppressed: Set<String> { isStale ? [] : (advice?.suppress ?? []) }

    /// Good enough to shoot: the model is satisfied, the target score is reached, or further changes
    /// stopped helping.
    var saysGood: Bool { !isStale && readyReason != nil }

    var targetScore: Int { settings?.goodScore ?? 7 }

    // MARK: Per frame

    func frame(_ a: FrameAnalysis, scene: SceneKind, sceneIsManual: Bool, zoom: CGFloat, local: [Suggestion]) {
        guard let settings = settings else { return }
        let now = CACurrentMediaTime()

        if !settings.cloudEnabled {
            if advice != nil || !compare.isEmpty { clearAdvice() }
            setStatus(.off)
            return
        }
        let provider = settings.primaryModel.provider
        guard keys.has(provider) else {
            setStatus(.noKey(provider))
            return
        }

        detectFramingChange(a, scene: scene, zoom: zoom, now: now)
        if isStale && now - staleSince > staleTimeout {
            advice = nil
            isStale = false
            index = 0
        }

        let needsRequest = requestedGeneration != generation
        guard needsRequest else { return }
        if !online {
            setStatus(.offline)
            return
        }
        if usage.current.costUSD >= settings.monthlyBudgetUSD {
            setStatus(.overBudget)
            return
        }
        if blockedProvider == provider {
            return  // the key was rejected; wait for a new key
        }
        guard pending == 0 else { return }
        let ready = force || (a.steadySeconds >= steadySeconds && now - lastRequest >= minInterval && now >= retryAt)
        guard ready else {
            if advice == nil || isStale { setStatus(.waiting) }
            return
        }
        send(a, scene: scene, sceneIsManual: sceneIsManual, zoom: zoom, local: local, now: now)
    }

    /// "Look again": ask about the current frame now, even if it has not changed.
    func askAgain() {
        force = true
        blockedProvider = nil
        retryAt = 0
        generation += 1
        if advice != nil {
            isStale = true
            staleSince = CACurrentMediaTime()
        }
    }

    func nextSuggestion() {
        guard suggestionCount > 1 else { return }
        index = (index + 1) % suggestionCount
    }

    /// A new key was saved or the provider changed.
    func keysChanged() {
        blockedProvider = nil
        retryAt = 0
        generation += 1
    }

    /// App went to the background or the camera switched: forget the framing.
    func reset() {
        clearAdvice()
        rounds = []
        generation += 1
        requestedSignature = []
        changeSince = nil
        force = false
        setStatus(.waiting)
    }

    /// Compare mode: the person preferred one model's answer.
    func recordPreference(_ modelID: String) {
        var fields: [String: Any] = ["preferred": modelID]
        var models: [[String: Any]] = []
        for (id, entry) in compare {
            guard let a = entry.advice else { continue }
            models.append(["model": id, "cards": a.suggestions.map { $0.id }, "score": a.score ?? -1,
                           "latency": (a.latency * 100).rounded() / 100])
        }
        fields["answers"] = models
        log.record("cloud_compare_pick", fields)
    }

    // MARK: Internals

    private func detectFramingChange(_ a: FrameAnalysis, scene: SceneKind, zoom: CGFloat, now: CFTimeInterval) {
        guard requestedGeneration == generation, !requestedSignature.isEmpty else { return }
        let hardChange = requestedScene != scene || abs(requestedZoom - zoom) > 0.01
            || requestedPosition != a.cameraPosition || requestedOrientation != a.orientation
        let moved = FrameAnalysis.signatureDistance(a.signature, requestedSignature) > changeThreshold
        if hardChange || moved {
            if changeSince == nil { changeSince = now }
        } else {
            changeSince = nil
        }
        guard let since = changeSince, hardChange || now - since >= changeHold else { return }
        changeSince = nil
        generation += 1
        if advice != nil && !isStale {
            isStale = true
            staleSince = now
        }
        log.record("cloud_framing_changed", ["hard": hardChange])
    }

    private func send(_ a: FrameAnalysis, scene: SceneKind, sceneIsManual: Bool, zoom: CGFloat,
                      local: [Suggestion], now: CFTimeInterval) {
        guard let settings = settings, let snapshot = snapshot else { return }
        let gen = generation
        requestedGeneration = gen
        requestedSignature = a.signature
        requestedScene = scene
        requestedZoom = zoom
        requestedPosition = a.cameraPosition
        requestedOrientation = a.orientation
        lastRequest = now
        force = false

        var models = [settings.primaryModel]
        if let second = settings.compareModel, keys.has(second.provider) {
            models.append(second)
        }
        let system = CloudPrompt.system(for: scene)
        let previous = currentRounds(scene: scene, now: now).suffix(2).map { round in
            CloudPrompt.PreviousRound(secondsAgo: Int((now - round.time).rounded()), score: round.score, tip: round.tip)
        }
        let user = CloudPrompt.user(analysis: a, scene: scene, sceneIsManual: sceneIsManual, zoom: zoom,
                                    localSuggestions: local, language: settings.language,
                                    previous: Array(previous), targetScore: settings.goodScore)

        pending += 1
        setStatus(.thinking(settings.primaryModel.displayName))
        if models.count > 1 {
            var entries: [String: CompareEntry] = [:]
            for m in models { entries[m.id] = CompareEntry(model: m, advice: nil, error: nil, pending: true) }
            compare = entries
        } else if !compare.isEmpty {
            compare = [:]
        }

        snapshot { [weak self] jpeg in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.pending -= 1
                guard let jpeg = jpeg else {
                    self.requestedGeneration = -1
                    self.setStatus(.failed("snapshot"))
                    return
                }
                for model in models {
                    self.pending += 1
                    let request = LLMRequest(model: model, system: system, imageJPEG: jpeg, userText: user)
                    Task { @MainActor in
                        await self.run(request, generation: gen, scene: scene, zoom: zoom)
                    }
                }
            }
        }
    }

    @MainActor
    private func run(_ request: LLMRequest, generation gen: Int, scene: SceneKind, zoom: CGFloat) async {
        let provider = request.model.provider
        defer { pending -= 1 }
        guard let key = keys.key(for: provider) else { return }
        let modelID = request.model.id
        let isActive = modelID == settings?.primaryModelID
        do {
            let response = try await LLMClient.shared.send(request, apiKey: key)
            usage.record(provider: provider, usage: response.usage, cost: response.costUSD,
                         latency: response.latency, ok: true)
            let parsed = CloudAdvice.parse(response.text, provider: provider, model: request.model.id, zoom: zoom,
                                           latency: response.latency, cost: response.costUSD)
            log.record("cloud_request", [
                "provider": provider.rawValue, "model": request.model.id, "scene": scene.rawValue,
                "latency": (response.latency * 100).rounded() / 100,
                "costUSD": response.costUSD,
                "inputTokens": response.usage.input, "outputTokens": response.usage.output,
                "cacheRead": response.usage.cacheRead,
                "parsed": parsed != nil, "good": parsed?.good ?? false, "score": parsed?.score ?? -1,
                "cards": parsed?.suggestions.map { $0.id } ?? [],
                "current": gen == generation,
            ])
            if compare[modelID] != nil {
                compare[modelID] = CompareEntry(model: request.model, advice: parsed,
                                                error: parsed == nil ? "format" : nil, pending: false)
            }
            guard isActive, gen == generation else { return }
            if let parsed = parsed {
                let now = CACurrentMediaTime()
                let history = currentRounds(scene: scene, now: now)
                readyReason = Self.readiness(parsed, previous: history, target: settings?.goodScore ?? 7,
                                             maxRounds: maxRounds)
                let tip = parsed.suggestions.first
                rounds = history + [Round(time: now, scene: scene, score: parsed.score, tip: tip?.rawText,
                                          tipPriority: tip.map { Self.modelPriority($0) } ?? 0)]
                log.record("cloud_round", ["round": rounds.count, "score": parsed.score ?? -1,
                                           "ready": readyReason.map { "\($0)" } ?? "no"])
                advice = parsed
                adviceJPEG = request.imageJPEG
                isStale = false
                index = 0
                setStatus(.ready(latency: response.latency))
            } else {
                setStatus(.failed("format"))
                retryAt = CACurrentMediaTime() + 5
                requestedGeneration = -1
            }
        } catch {
            usage.record(provider: provider, usage: LLMUsage(), cost: 0, latency: 0, ok: false)
            let reason = Self.describe(error)
            log.record("cloud_error", ["provider": provider.rawValue, "error": reason])
            if compare[modelID] != nil {
                compare[modelID] = CompareEntry(model: request.model, advice: nil, error: reason, pending: false)
            }
            guard isActive, gen == generation else { return }
            if let e = error as? LLMError, e == .unauthorized {
                blockedProvider = provider
                setStatus(.failed("key"))
            } else {
                setStatus(.failed(reason))
                retryAt = CACurrentMediaTime() + 15
                requestedGeneration = -1
            }
        }
    }

    private func clearAdvice() {
        advice = nil
        readyReason = nil
        adviceJPEG = nil
        isStale = false
        index = 0
        compare = [:]
    }

    private func setStatus(_ s: Status) {
        if status != s { status = s }
    }

    /// The rounds that belong to the current sequence (same scene, no long pause).
    private func currentRounds(scene: SceneKind, now: CFTimeInterval) -> [Round] {
        guard let last = rounds.last, last.scene == scene, now - last.time <= sessionGap else { return [] }
        return rounds
    }

    /// Model priority 1–5 back from the display priority (50 + 4 × p).
    static func modelPriority(_ s: Suggestion) -> Int { max(1, min(5, (s.priority - 50) / 4)) }

    /// When to stop suggesting. A clear mistake (priority 4–5) always gets shown, except after
    /// `maxRounds` rounds at or above the target.
    static func readiness(_ advice: CloudAdvice, previous: [Round], target: Int, maxRounds: Int) -> ReadyReason? {
        if advice.good || advice.suggestions.isEmpty { return .modelGood }
        let score = advice.score ?? 0
        let tipPriority = advice.suggestions.first.map { modelPriority($0) } ?? 0
        let clearMistake = tipPriority >= 4
        if score >= target && !clearMistake { return .scoreReached }
        if previous.count + 1 >= maxRounds && score >= target { return .scoreReached }
        if let last = previous.last?.score, previous.count >= 1, score <= last, score >= target - 1, !clearMistake {
            return .diminishingReturns
        }
        return nil
    }

    static func describe(_ error: Error) -> String {
        guard let e = error as? LLMError else { return error.localizedDescription }
        switch e {
        case .noKey: return "no key"
        case .unauthorized: return "key"
        case .rateLimited: return "429"
        case .http(let code, let message): return "HTTP \(code) \(message)"
        case .network(let message): return message
        case .badResponse: return "bad response"
        }
    }
}
