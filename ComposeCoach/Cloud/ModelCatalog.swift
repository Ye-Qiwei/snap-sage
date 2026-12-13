import Foundation

/// The models the app can choose from: the built-in ones plus whatever each provider's model list
/// currently offers (refreshed on demand and automatically once a week). Only models that accept
/// images, or whose list entry does not say, are offered.
final class ModelCatalog: ObservableObject {
    static let shared = ModelCatalog()

    @Published private(set) var models: [LLMModel]
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var refreshing = false
    @Published private(set) var lastError: String?

    private let storeKey = "modelCatalog"
    private let dateKey = "modelCatalogDate"

    private init() {
        var list = LLMModel.builtIns
        if let data = UserDefaults.standard.data(forKey: storeKey),
           let saved = try? JSONDecoder().decode([LLMModel].self, from: data) {
            list = Self.merge(builtIns: LLMModel.builtIns, fetched: saved)
        }
        models = list
        lastRefresh = UserDefaults.standard.object(forKey: dateKey) as? Date
    }

    func models(for provider: LLMProviderID) -> [LLMModel] {
        models.filter { $0.provider == provider }
    }

    func model(id: String) -> LLMModel? {
        models.first { $0.id == id }
    }

    /// Weekly refresh, called at launch.
    func refreshIfStale() {
        if let last = lastRefresh, Date().timeIntervalSince(last) < 7 * 24 * 3600 { return }
        refresh()
    }

    /// Asks every provider that has a key for its current models.
    func refresh() {
        guard !refreshing else { return }
        let providers = LLMProviderID.allCases.filter { APIKeys.shared.has($0) }
        guard !providers.isEmpty else { return }
        refreshing = true
        lastError = nil
        Task { @MainActor in
            var fetched: [LLMModel] = []
            var errors: [String] = []
            for provider in providers {
                guard let key = APIKeys.shared.key(for: provider) else { continue }
                do {
                    fetched += try await LLMClient.shared.listModels(provider: provider, apiKey: key)
                } catch {
                    errors.append("\(provider.displayName): \(CloudCoach.describe(error))")
                    // Keep what we had for this provider.
                    fetched += self.models.filter { $0.provider == provider && !$0.builtIn }
                }
            }
            self.models = Self.merge(builtIns: LLMModel.builtIns, fetched: fetched)
            if errors.isEmpty {
                self.lastRefresh = Date()
                UserDefaults.standard.set(self.lastRefresh, forKey: self.dateKey)
            }
            self.lastError = errors.isEmpty ? nil : errors.joined(separator: "; ")
            if let data = try? JSONEncoder().encode(fetched) {
                UserDefaults.standard.set(data, forKey: self.storeKey)
            }
            self.refreshing = false
            SuggestionLog.shared.record("models_refreshed", ["count": self.models.count, "errors": errors])
        }
    }

    /// Built-ins first (their capability flags are checked), then the rest, newest list order kept;
    /// models that cannot take images are dropped.
    private static func merge(builtIns: [LLMModel], fetched: [LLMModel]) -> [LLMModel] {
        var out: [LLMModel] = []
        var seen = Set<String>()
        for model in builtIns {
            out.append(model)
            seen.insert(model.id)
        }
        for model in fetched where !seen.contains(model.id) && model.imageInput != false {
            var m = model
            m.builtIn = false
            out.append(m)
            seen.insert(m.id)
        }
        return out.sorted { a, b in
            if a.provider != b.provider { return a.provider == .claude }
            if a.builtIn != b.builtIn { return a.builtIn }
            return false
        }
    }
}
