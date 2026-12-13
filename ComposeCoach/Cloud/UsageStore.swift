import Foundation

/// This month's cloud usage, kept on the device to show cost and to stop at the monthly cap.
final class UsageStore: ObservableObject {
    struct ProviderUsage: Codable, Equatable {
        var requests = 0
        var failures = 0
        var tokens = LLMUsage()
        var costUSD = 0.0
        var totalLatency = 0.0

        var averageLatency: Double { requests > 0 ? totalLatency / Double(requests) : 0 }
    }

    struct Month: Codable, Equatable {
        var month: String
        var providers: [String: ProviderUsage] = [:]

        var costUSD: Double { providers.values.reduce(0) { $0 + $1.costUSD } }
        var requests: Int { providers.values.reduce(0) { $0 + $1.requests } }
    }

    static let shared = UsageStore()

    @Published private(set) var current: Month

    private let key = "cloudUsage"

    private init() {
        let thisMonth = Self.monthKey(Date())
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(Month.self, from: data),
           saved.month == thisMonth {
            current = saved
        } else {
            current = Month(month: thisMonth)
        }
    }

    /// Main thread.
    func record(provider: LLMProviderID, usage: LLMUsage, cost: Double, latency: Double, ok: Bool) {
        rollOverIfNeeded()
        var p = current.providers[provider.rawValue] ?? ProviderUsage()
        if ok {
            p.requests += 1
            p.totalLatency += latency
        } else {
            p.failures += 1
        }
        p.tokens = p.tokens + usage
        p.costUSD += cost
        current.providers[provider.rawValue] = p
        save()
    }

    func usage(for provider: LLMProviderID) -> ProviderUsage {
        current.providers[provider.rawValue] ?? ProviderUsage()
    }

    func reset() {
        current = Month(month: Self.monthKey(Date()))
        save()
    }

    func rollOverIfNeeded() {
        let thisMonth = Self.monthKey(Date())
        if current.month != thisMonth {
            current = Month(month: thisMonth)
            save()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(current) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func monthKey(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }
}
