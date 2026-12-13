import Foundation

/// The two cloud model providers. Both are called through the Anthropic Messages format
/// (DeepSeek offers a compatible endpoint), so one client serves both.
enum LLMProviderID: String, CaseIterable, Identifiable, Codable {
    case claude, deepseek

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .deepseek: return "DeepSeek"
        }
    }

    var endpoint: URL {
        switch self {
        case .claude: return URL(string: "https://api.anthropic.com/v1/messages")!
        case .deepseek: return URL(string: "https://api.deepseek.com/anthropic/v1/messages")!
        }
    }

    /// Model list endpoint (Anthropic Models API / DeepSeek list models).
    var modelsEndpoint: URL {
        switch self {
        case .claude: return URL(string: "https://api.anthropic.com/v1/models?limit=100")!
        case .deepseek: return URL(string: "https://api.deepseek.com/models")!
        }
    }

    /// Keychain account name for this provider's API key.
    var keychainAccount: String { "apikey.\(rawValue)" }

    /// Where to get a key (shown in Settings).
    var consoleURL: URL {
        switch self {
        case .claude: return URL(string: "https://platform.claude.com/")!
        case .deepseek: return URL(string: "https://platform.deepseek.com/api_keys")!
        }
    }
}

/// Token counts reported by the API.
struct LLMUsage: Codable, Equatable {
    var input = 0
    var output = 0
    var cacheRead = 0
    var cacheWrite = 0

    static func + (a: LLMUsage, b: LLMUsage) -> LLMUsage {
        LLMUsage(input: a.input + b.input, output: a.output + b.output,
                 cacheRead: a.cacheRead + b.cacheRead, cacheWrite: a.cacheWrite + b.cacheWrite)
    }
}

/// List prices in USD per million tokens.
struct LLMPrice: Codable, Hashable {
    var input: Double
    var output: Double
    var cacheRead: Double
    var cacheWrite: Double

    /// Anthropic's usual ratios: cache read 0.1×, 5-minute cache write 1.25× the input price.
    static func anthropic(_ input: Double, _ output: Double) -> LLMPrice {
        LLMPrice(input: input, output: output, cacheRead: input * 0.1, cacheWrite: input * 1.25)
    }
}

/// A model the app can call. Built-in entries are known; the rest come from the providers' model lists,
/// with capabilities read from the list (Claude reports them; DeepSeek reports input modalities).
struct LLMModel: Identifiable, Hashable, Codable {
    var id: String
    var provider: LLMProviderID
    var displayName: String
    /// Model family: haiku, sonnet, opus, fable, mythos (Claude) or flash, pro (DeepSeek).
    var line: String?
    /// Accepts images. Nil when the list does not say.
    var imageInput: Bool?
    var thinkingDisabled: Bool?
    var thinkingBetweenTools: Bool?
    var effortLow: Bool?
    var builtIn = false

    static let claudeHaiku = LLMModel(id: "claude-haiku-5-5", provider: .claude, displayName: "Claude Haiku 5.5",
                                      line: "haiku", imageInput: true, thinkingDisabled: true,
                                      thinkingBetweenTools: nil, effortLow: true, builtIn: true)
    static let claudeSonnet = LLMModel(id: "claude-sonnet-5-5", provider: .claude, displayName: "Claude Sonnet 5.5",
                                       line: "sonnet", imageInput: true, thinkingDisabled: false,
                                       thinkingBetweenTools: true, effortLow: true, builtIn: true)
    static let deepseekFlash = LLMModel(id: "deepseek-flash", provider: .deepseek, displayName: "DeepSeek Flash",
                                        line: "flash", imageInput: true, thinkingDisabled: true,
                                        thinkingBetweenTools: nil, effortLow: nil, builtIn: true)

    static let builtIns: [LLMModel] = [.claudeHaiku, .claudeSonnet, .deepseekFlash]

    /// Request fields that keep the answer fast: no up-front thinking, low effort — only those the
    /// model says it supports.
    var latencyFields: [String: Any] {
        var fields: [String: Any] = [:]
        if thinkingDisabled == true {
            fields["thinking"] = ["type": "disabled"]
        } else if thinkingBetweenTools == true {
            fields["thinking"] = ["type": "between_tools"]
        }
        if provider == .claude && effortLow == true {
            fields["output_config"] = ["effort": "low"]
        }
        return fields
    }

    // MARK: Price

    /// Known list prices (December 2026). Models not listed are estimated from their family.
    private static let knownPrices: [String: LLMPrice] = [
        "claude-haiku-5-5": .anthropic(0.10, 0.50),
        "claude-sonnet-5-5": .anthropic(2, 10),
        "claude-opus-5-5": .anthropic(4, 20),
        "claude-fable-5-2": .anthropic(8, 40),
        "claude-haiku-4-5": .anthropic(1, 5),
    ]

    /// Price used for the cost estimate, and whether it is an exact list price.
    var price: (price: LLMPrice, exact: Bool)? {
        if let known = Self.knownPrices[id] { return (known, true) }
        if provider == .deepseek && id == LLMModel.deepseekFlash.id { return (Self.deepseekPrice(peak: false), true) }
        switch line ?? Self.guessLine(id) {
        case "haiku": return (.anthropic(1, 5), false)
        case "sonnet": return (.anthropic(3, 15), false)
        case "opus": return (.anthropic(5, 25), false)
        case "fable", "mythos": return (.anthropic(8, 40), false)
        case "flash": return (Self.deepseekPrice(peak: true), false)
        default: return nil
        }
    }

    /// Cost in USD of one call. Unknown prices count as zero (the settings page says so).
    func cost(_ u: LLMUsage, at date: Date = Date()) -> Double {
        let p: LLMPrice
        if id == LLMModel.deepseekFlash.id {
            p = Self.deepseekPrice(peak: Self.isDeepSeekPeak(date))
        } else if let known = price {
            p = known.price
        } else {
            return 0
        }
        let m = 1_000_000.0
        return (Double(u.input) * p.input + Double(u.output) * p.output
            + Double(u.cacheRead) * p.cacheRead + Double(u.cacheWrite) * p.cacheWrite) / m
    }

    private static func deepseekPrice(peak: Bool) -> LLMPrice {
        peak ? LLMPrice(input: 0.30, output: 1.20, cacheRead: 0.006, cacheWrite: 0.30)
             : LLMPrice(input: 0.15, output: 0.60, cacheRead: 0.003, cacheWrite: 0.15)
    }

    /// DeepSeek charges double on weekdays 01:00–04:00 and 06:00–10:00 UTC.
    static func isDeepSeekPeak(_ date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let weekday = calendar.component(.weekday, from: date)  // 1 = Sunday
        guard (2...6).contains(weekday) else { return false }
        let hour = calendar.component(.hour, from: date)
        return (1..<4).contains(hour) || (6..<10).contains(hour)
    }

    static func guessLine(_ id: String) -> String? {
        for line in ["haiku", "sonnet", "opus", "fable", "mythos", "flash", "pro"] where id.contains(line) {
            return line
        }
        return nil
    }
}
