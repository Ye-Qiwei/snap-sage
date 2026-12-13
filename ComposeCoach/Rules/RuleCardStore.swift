import Foundation

/// One rule card (see docs/rule-cards.md). Only the fields the app uses are decoded.
struct RuleCard: Decodable {
    struct Trigger: Decodable {
        var when: String
        var detect: String
        var deviceRule: String?
    }

    struct Action: Decodable {
        var type: String
        var text: String
    }

    var id: String
    var category: String
    var title: String
    var trigger: Trigger
    var action: Action
    var why: String
    var priority: Int
    var suppresses: [String]?
}

private struct RuleCardFile: Decodable {
    var scene: String
    var cards: [RuleCard]
}

/// Loads the bundled rule cards, one file per scene, and turns a scene's cards into the reference
/// text the cloud model reads.
final class RuleCardStore {
    static let shared = RuleCardStore()

    private let lock = NSLock()
    private var cache: [SceneKind: [RuleCard]] = [:]

    func cards(for scene: SceneKind) -> [RuleCard] {
        lock.lock()
        defer { lock.unlock() }
        if let cards = cache[scene] { return cards }
        var cards: [RuleCard] = []
        if let url = Bundle.main.url(forResource: scene.rawValue, withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let file = try? JSONDecoder().decode(RuleCardFile.self, from: data) {
            cards = file.cards
        }
        cache[scene] = cards
        return cards
    }

    var totalCount: Int {
        SceneKind.allCases.reduce(0) { $0 + cards(for: $1).count }
    }

    /// Compact table for the system prompt: one card per line.
    func promptTable(for scene: SceneKind) -> String {
        var lines = ["id｜什么时候｜怎么做｜为什么｜优先级｜本地规则｜抑制"]
        for card in cards(for: scene) {
            let suppress = (card.suppresses ?? []).joined(separator: ",")
            let device = card.trigger.deviceRule ?? ""
            lines.append([card.id, card.trigger.when, card.action.text, card.why,
                          String(card.priority), device, suppress].joined(separator: "｜"))
        }
        return lines.joined(separator: "\n")
    }

    /// Card ids of a scene, for validating what the model returns.
    func ids(for scene: SceneKind) -> Set<String> {
        Set(cards(for: scene).map { $0.id })
    }

    func card(id: String) -> RuleCard? {
        guard let sceneName = id.split(separator: ".").first,
              let scene = SceneKind(rawValue: String(sceneName)) else { return nil }
        return cards(for: scene).first { $0.id == id }
    }
}
