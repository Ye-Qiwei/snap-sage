import CoreGraphics
import Foundation

/// Builds the prompts for the cloud model. The system prompt depends only on the scene, so the
/// provider can cache it (the rule cards make up most of it); everything about the current frame goes
/// into the user message next to the image.
enum CloudPrompt {
    static let deviceRuleIDs = [
        "horizon", "faceEdgeLeft", "faceEdgeRight", "headCut", "headroom", "ankleEdge", "kneeEdge", "feetCut",
        "handEdgeLeft", "handEdgeRight", "backlit", "splitLight", "overexposed", "underexposed",
        "verticalsConverge", "almostTopDown", "ultrawideFood", "petEdge", "petLookDown", "petSmall",
        "ultrawideClose", "ultrawideEdge", "fullBodyLookDown",
    ]

    static let actionTypes = [
        "aimUp", "aimDown", "panLeft", "panRight", "level", "stepBack", "stepForward", "moveSideways",
        "lowerCamera", "raiseCamera", "zoom", "switchOrientation", "meter", "subjectMove", "subjectTurn",
        "subjectPose", "arrange", "none",
    ]

    private static let lock = NSLock()
    private static var systemCache: [SceneKind: String] = [:]

    static func system(for scene: SceneKind) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let cached = systemCache[scene] { return cached }
        let text = base + "\n\n## 当前场景：\(sceneName(scene))（\(scene.rawValue)）的规则卡\n"
            + RuleCardStore.shared.promptTable(for: scene)
            + "\n\n## 本地规则 id（可放进 suppress）\n" + deviceRuleIDs.joined(separator: ", ")
        systemCache[scene] = text
        return text
    }

    private static func sceneName(_ scene: SceneKind) -> String {
        switch scene {
        case .portrait: return "人像（含合影、自拍）"
        case .peopleScenery: return "人物+风景"
        case .landscape: return "风景"
        case .architecture: return "建筑/街拍/室内"
        case .food: return "美食/静物"
        case .pet: return "宠物"
        }
    }

    private static let base = """
    你是实时拍照构图教练，运行在拍摄者的 iPhone 15 Plus 上。拍摄者正举着手机取景。你会收到当前取景画面（已按拍摄者看到的方向转正；前置自拍时是镜像画面）和手机本地检测到的信息。
    你的任务：先判断这张画面现在好不好看、好在哪里、问题在哪里，再只给一条建议：最值得改、拍摄者马上就能做到的那一个动作。拍摄者双手拿着手机，不会点屏幕，也看不到第二条。

    评估方法（每次都按这个顺序在心里过一遍，只输出结论）：
    1. 整体：这张画面现在好不好看？好看在哪里？最影响观感的是什么？
    2. 七个维度各打 1～5 分（5 = 很好，1 = 明显的问题）：
       subject 主体：有没有明确的视觉中心，主体够不够突出，大小合不合适
       placement 位置与平衡：主体位置、留白、轻重是否平衡，视线和动作前方有没有留空
       edges 边缘与裁切：有没有切到头顶、关节、手脚、地标，有没有贴边或多出来的半个物体
       background 背景：干不干净，有没有杂物、路人、从头上长出来的杆子，主体和背景分不分得开
       light 光线：主体亮度、逆光、阴阳脸、过曝欠曝、光的方向
       lines 线条与透视：地平线和竖线平不平直，有没有用上引导线，变形明不明显
       depth 层次：前景、中景、远景和空间感
    3. 在分数低的维度里，挑改了以后提升最大、又最容易做到的那个问题，作为唯一的建议。

    什么时候算“可以拍了”（很重要，拍摄者需要知道改到哪里为止）：
    - 评分标准：5 = 普通随手拍、有明显问题；6 = 还差一点；7 = 没有明显错误、可以拍；8 = 好看；9～10 = 出色。不要因为“还能更好”而压低分数。
    - 评分达到“目标分”且没有明显错误（priority 4～5 的问题）时，good=true，suggestions 为空。锦上添花的可选改进（priority 1～3）这时一律不要给。
    - “前几轮”是拍摄者刚才照着改过的建议。上一轮的问题已经解决，就不要再围绕同一个维度继续挑刺；不要给和上一轮相反的建议（比如上一轮让往左，这一轮又让往右）；除非出现了新的明显错误，否则不要再提新问题，直接 good=true。

    硬性约束：
    - 只给此刻能做的动作：移动机位、改变高度或角度、切换变焦、请被摄者移动/转身/调整姿势、挪动物品、点按画面测光。
    - 变焦只有 0.5×、1×、2× 三档，前置摄像头只有 1×。想压缩背景就建议“后退再用 2×”。除非主体太远，不要建议超过 2×。
    - 不要建议等待（等光线、等路人、等日落）；不要建议改相机参数（ISO、快门、白平衡、滤镜）；不要建议后期裁剪或修图。
    - 方向一律以拍摄者看着屏幕时的左右上下为准。前置自拍时，“左右”指屏幕上的左右。
    - “本地检测”是手机传感器和本地模型算出的信号（倾斜角度、人脸位置、曝光等），手机不会单独提示它们。请结合画面判断：信号确实是问题、又是最重要的，就作为你的那一条建议；刻意的效果（如剪影、斜构图）就忽略。
    - 构图已经不错、没有值得改的地方时 good=true，suggestions 为空数组。不要为了凑数挑刺；不确定的问题不要提。
    - 参考下面的规则卡（整理自摄影资料）。对应得上就把卡片 id 填进 card；卡片以外的明显问题也可以提，card 留空。
    - 例外卡成立时（比如刻意的剪影、对称），不要提被它抑制的问题；被抑制的本地规则 id 放进 suppress，手机就不再提示它们。
    - text 是给拍摄者看的一句话指令，说清动作和幅度（如“往左挪一步”“手机放低到腰部”“请对方往右转半个身”），中文不超过 30 字，日文不超过 40 字，英文不超过 20 个词。why 用一句话说原因。

    只输出一个 JSON 对象，不要输出任何其他文字，也不要代码块标记。格式：
    {"scene":"portrait|people_scenery|landscape|architecture|food|pet|other","good":false,"score":6,"verdict":"一句话总评：好看在哪、最大的问题是什么","strengths":["优点，最多两条"],"dims":{"subject":4,"placement":3,"edges":5,"background":2,"light":4,"lines":3,"depth":3},"suggestions":[{"card":"卡片id或空字符串","action":"动作类型","direction":"left|right|up|down|cw|ccw|none","zoom":2,"target":[0.5,0.3],"text":"给拍摄者的一句话","why":"一句话原因","priority":4}],"suppress":["本地规则id"]}
    - action 只能是：aimUp, aimDown, panLeft, panRight, level, stepBack, stepForward, moveSideways, lowerCamera, raiseCamera, zoom, switchOrientation, meter, subjectMove, subjectTurn, subjectPose, arrange, none
    - direction：level 用 cw（顺时针）或 ccw（逆时针）；moveSideways、subjectTurn、subjectMove 用 left 或 right；其他不需要时填 none。
    - zoom：只在 action 是 zoom 时填 0.5、1 或 2。
    - target：可选，画面中的归一化坐标 [x, y]，左上角是 [0, 0]；meter 时表示点哪里测光。
    - suggestions 最多一条。priority：5 = 明显的错误；1 = 可选的创意。score：这张画面现在的整体构图分，1～10。
    - verdict、strengths 和 text 用同一种语言；verdict 不超过 40 字（日文 50 字、英文 25 个词）。
    """

    /// The text next to the image: what the phone knows about this frame, and the answer language.
    /// An earlier answer in the same sequence of adjustments.
    struct PreviousRound {
        var secondsAgo: Int
        var score: Int?
        var tip: String?
    }

    static func user(analysis a: FrameAnalysis, scene: SceneKind, sceneIsManual: Bool, zoom: CGFloat,
                     localSuggestions: [Suggestion], language: AppLanguage,
                     previous: [PreviousRound] = [], targetScore: Int = 7) -> String {
        var lines: [String] = ["本地信息："]
        lines.append("- 场景：\(scene.rawValue)（\(sceneIsManual ? "拍摄者手动选择" : "手机自动判断")）")
        let camera = a.cameraPosition == .front ? "前置（自拍，镜像）" : "后置"
        let zoomText = zoom < 0.75 ? "0.5×" : (zoom > 1.5 ? "2×" : "1×")
        lines.append("- 摄像头：\(camera)，变焦 \(zoomText)，手机\(a.orientation.isLandscape ? "横拿" : "竖拿")")
        if let pitch = a.pitchDegrees {
            lines.append("- 镜头俯仰：\(Int(pitch.rounded()))°（正数朝上，负数朝下）")
        }
        if let tilt = a.tiltDegrees {
            lines.append("- 手机左右倾斜：\(String(format: "%.1f", tilt))°")
        }
        if !a.faces.isEmpty {
            let faces = a.faces.sorted { $0.area > $1.area }.prefix(4).map { f in
                String(format: "(%.2f,%.2f 高%.2f)", f.box.midX, f.box.midY, f.box.height)
            }
            lines.append("- 人脸 \(a.faces.count) 张（中心x,y 与高度）：" + faces.joined(separator: " "))
        }
        if let animal = a.mainAnimal {
            lines.append(String(format: "- 检测到%@：中心 (%.2f,%.2f) 占画面 %.0f%%",
                                animal.label == "Cat" ? "猫" : (animal.label == "Dog" ? "狗" : animal.label),
                                animal.box.midX, animal.box.midY, animal.area * 100))
        }
        if localSuggestions.isEmpty {
            lines.append("- 本地检测：没有发现问题")
        } else {
            let shown = localSuggestions.prefix(5).map { s in
                "\(s.id)（\(L10n.text(s.key, .zh, s.args))）"
            }
            lines.append("- 本地检测：" + shown.joined(separator: "；"))
        }
        lines.append("")
        lines.append("目标分：\(targetScore)（达到且没有明显错误就算可以拍）")
        if previous.isEmpty {
            lines.append("前几轮：无（这是这个画面的第一次评价）")
        } else {
            lines.append("前几轮（拍摄者之后照着调整了画面）：")
            for round in previous {
                let score = round.score.map { "\($0) 分" } ?? "未评分"
                lines.append("- \(round.secondsAgo) 秒前：\(score)，建议“\(round.tip ?? "无")”")
            }
        }
        lines.append("")
        switch language {
        case .zh: lines.append("text 和 why 请用简体中文。")
        case .ja: lines.append("text と why は日本語で書いてください。")
        case .en: lines.append("Write text and why in English.")
        }
        return lines.joined(separator: "\n")
    }
}

/// What one provider said about one frame.
struct CloudAdvice: Equatable {
    var provider: LLMProviderID
    var model: String
    var scene: String?
    var good: Bool
    var score: Int?
    var suggestions: [Suggestion]
    /// One-line overall judgement: what works and what hurts most.
    var verdict: String? = nil
    var strengths: [String] = []
    /// Dimension scores 1–5 (subject, placement, edges, background, light, lines, depth).
    var dims: [String: Int] = [:]
    /// On-device rule ids the model judged deliberate for this framing.
    var suppress: Set<String>
    var latency: Double
    var costUSD: Double
    var requestedAt: Date

    /// Parses the model's JSON reply. Lenient about extra text and about numbers written as strings.
    static func parse(_ text: String, provider: LLMProviderID, model: String, zoom: CGFloat,
                      latency: Double, cost: Double) -> CloudAdvice? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        func double(_ v: Any?) -> Double? {
            if let n = v as? NSNumber { return n.doubleValue }
            if let s = v as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
            return nil
        }
        func string(_ v: Any?) -> String? {
            guard let s = v as? String else { return nil }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }

        let items = object["suggestions"] as? [[String: Any]] ?? []
        var suggestions: [Suggestion] = []
        for (index, item) in items.prefix(1).enumerated() {
            guard let text = string(item["text"]) else { continue }
            let action = string(item["action"]) ?? "none"
            let direction = string(item["direction"])?.lowercased() ?? "none"
            let card = string(item["card"])
            let zoomValue = double(item["zoom"]).map { CGFloat($0) }
            var point: CGPoint?
            if let t = item["target"] as? [Any], t.count == 2, let x = double(t[0]), let y = double(t[1]),
               (0...1).contains(x), (0...1).contains(y) {
                point = CGPoint(x: x, y: y)
            }
            let p = Int(double(item["priority"]) ?? 3)
            let mapped = mapAction(action, direction: direction, zoom: zoomValue, current: zoom)
            var s = Suggestion(id: card ?? "\(provider.rawValue).\(action).\(index)",
                               action: mapped,
                               priority: 50 + max(1, min(5, p)) * 4,
                               key: .cloudSuggestion,
                               rawText: text,
                               detail: string(item["why"]),
                               source: .cloud(provider))
            if action == "zoom", let z = zoomValue, [0.5, 1, 2].contains(z) { s.zoomTarget = z }
            if action == "meter" { s.meterPoint = point }
            suggestions.append(s)
        }

        let suppress = Set((object["suppress"] as? [Any] ?? []).compactMap { $0 as? String })
            .intersection(CloudPrompt.deviceRuleIDs)
        let good = (object["good"] as? Bool) ?? suggestions.isEmpty
        var dims: [String: Int] = [:]
        if let d = object["dims"] as? [String: Any] {
            for key in CloudAdvice.dimensionKeys {
                if let v = double(d[key]) { dims[key] = max(1, min(5, Int(v.rounded()))) }
            }
        }
        let strengths = (object["strengths"] as? [Any] ?? []).compactMap { string($0) }.prefix(2)
        return CloudAdvice(provider: provider, model: model, scene: string(object["scene"]),
                           good: good, score: double(object["score"]).map { Int($0.rounded()) },
                           suggestions: suggestions,
                           verdict: string(object["verdict"]), strengths: Array(strengths), dims: dims,
                           suppress: suppress,
                           latency: latency, costUSD: cost, requestedAt: Date())
    }

    static let dimensionKeys = ["subject", "placement", "edges", "background", "light", "lines", "depth"]

    static func dimensionName(_ key: String) -> L10nKey {
        switch key {
        case "subject": return .dimSubject
        case "placement": return .dimPlacement
        case "edges": return .dimEdges
        case "background": return .dimBackground
        case "light": return .dimLight
        case "lines": return .dimLines
        default: return .dimDepth
        }
    }

    private static func mapAction(_ action: String, direction: String, zoom: CGFloat?, current: CGFloat) -> SuggestionAction {
        switch action {
        case "aimUp": return .aimUp
        case "aimDown": return .aimDown
        case "panLeft": return .panLeft
        case "panRight": return .panRight
        case "level":
            if direction == "cw" { return .rotateClockwise }
            if direction == "ccw" { return .rotateCounterclockwise }
            return .level
        case "stepBack": return .stepBack
        case "stepForward": return .stepForward
        case "moveSideways":
            if direction == "left" { return .moveLeft }
            if direction == "right" { return .moveRight }
            return .moveSideways
        case "lowerCamera": return .lowerCamera
        case "raiseCamera": return .raiseCamera
        case "zoom":
            guard let z = zoom else { return .zoomIn }
            return z < current ? .zoomOut : .zoomIn
        case "switchOrientation": return .switchOrientation
        case "meter": return .meterPoint
        case "subjectMove": return .subjectMove
        case "subjectTurn":
            if direction == "left" { return .subjectTurnLeft }
            if direction == "right" { return .subjectTurnRight }
            return .subjectPose
        case "subjectPose": return .subjectPose
        case "arrange": return .arrange
        default: return .info
        }
    }
}
