import Foundation
import SwiftUI

/// User-facing preferences, persisted in UserDefaults. API keys are not here: they live in the keychain.
final class AppSettings: ObservableObject {
    @Published var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Keys.language) }
    }
    @Published var showGrid: Bool {
        didSet { defaults.set(showGrid, forKey: Keys.grid) }
    }
    @Published var showDetections: Bool {
        didSet { defaults.set(showDetections, forKey: Keys.detections) }
    }

    // Cloud advice
    @Published var cloudEnabled: Bool {
        didSet { defaults.set(cloudEnabled, forKey: Keys.cloudEnabled) }
    }
    /// The model whose advice is shown.
    @Published var primaryModelID: String {
        didSet { defaults.set(primaryModelID, forKey: Keys.primaryModel) }
    }
    /// Compare mode: the second model asked about the same frame.
    @Published var compareModelID: String {
        didSet { defaults.set(compareModelID, forKey: Keys.compareModel) }
    }
    @Published var compareMode: Bool {
        didSet { defaults.set(compareMode, forKey: Keys.compare) }
    }
    /// Score (1–10) at which the frame counts as ready to shoot.
    @Published var goodScore: Int {
        didSet { defaults.set(goodScore, forKey: Keys.goodScore) }
    }
    @Published var monthlyBudgetUSD: Double {
        didSet { defaults.set(monthlyBudgetUSD, forKey: Keys.budget) }
    }

    private let defaults = UserDefaults.standard

    init() {
        let d = UserDefaults.standard
        language = AppLanguage(rawValue: d.string(forKey: Keys.language) ?? "") ?? .zh
        showGrid = (d.object(forKey: Keys.grid) as? Bool) ?? true
        showDetections = d.bool(forKey: Keys.detections)
        cloudEnabled = (d.object(forKey: Keys.cloudEnabled) as? Bool) ?? true
        // Earlier builds stored a provider and a Claude model separately.
        let legacyPrimary: String? = {
            if d.string(forKey: "cloudProvider") == LLMProviderID.deepseek.rawValue { return LLMModel.deepseekFlash.id }
            return d.string(forKey: "claudeModel")
        }()
        primaryModelID = d.string(forKey: Keys.primaryModel) ?? legacyPrimary ?? LLMModel.claudeHaiku.id
        compareModelID = d.string(forKey: Keys.compareModel) ?? LLMModel.deepseekFlash.id
        compareMode = d.bool(forKey: Keys.compare)
        let target = d.integer(forKey: Keys.goodScore)
        goodScore = (5...10).contains(target) ? target : 7
        let budget = d.double(forKey: Keys.budget)
        monthlyBudgetUSD = budget > 0 ? budget : 5
    }

    /// Localized text for the current language.
    func t(_ key: L10nKey, _ args: [String] = []) -> String {
        L10n.text(key, language, args)
    }

    /// Text of a suggestion: the model's own words for cloud advice, the localized rule text otherwise.
    func text(_ s: Suggestion) -> String {
        s.rawText ?? t(s.key, s.args)
    }

    var primaryModel: LLMModel {
        ModelCatalog.shared.model(id: primaryModelID) ?? .claudeHaiku
    }

    /// The second model for compare mode, or nil when compare mode is off or it is the same model.
    var compareModel: LLMModel? {
        guard compareMode, compareModelID != primaryModelID else { return nil }
        return ModelCatalog.shared.model(id: compareModelID)
    }

    /// Provider of the primary model.
    var provider: LLMProviderID { primaryModel.provider }

    private enum Keys {
        static let language = "language"
        static let grid = "showGrid"
        static let detections = "showDetections"
        static let cloudEnabled = "cloudEnabled"
        static let primaryModel = "cloudPrimaryModel"
        static let compareModel = "cloudCompareModel"
        static let compare = "cloudCompare"
        static let budget = "monthlyBudgetUSD"
        static let goodScore = "goodScore"
    }
}
