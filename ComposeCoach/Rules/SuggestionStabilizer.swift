import Foundation

/// Keeps suggestions from flickering: a rule must hold for `onDelay` before it shows, and must be gone
/// for `offDelay` before it counts as fixed.
final class SuggestionStabilizer {
    struct Output {
        var current: Suggestion?
        var allClear: Bool
        var activated: [Suggestion]
        var resolved: [(Suggestion, TimeInterval)]
    }

    private struct Entry {
        var firstSeen: TimeInterval
        var lastSeen: TimeInterval
        var activatedAt: TimeInterval?
        var latest: Suggestion
    }

    var onDelay: TimeInterval = 0.4
    var offDelay: TimeInterval = 0.6
    var clearDelay: TimeInterval = 0.6

    private var entries: [String: Entry] = [:]
    private var clearSince: TimeInterval?

    func reset() {
        entries.removeAll()
        clearSince = nil
    }

    func update(_ candidates: [Suggestion], now: TimeInterval) -> Output {
        var activated: [Suggestion] = []
        var resolved: [(Suggestion, TimeInterval)] = []
        var seen = Set<String>()

        for s in candidates where !seen.contains(s.id) {
            seen.insert(s.id)
            if var e = entries[s.id] {
                e.lastSeen = now
                e.latest = s
                if e.activatedAt == nil && now - e.firstSeen >= onDelay {
                    e.activatedAt = now
                    activated.append(s)
                }
                entries[s.id] = e
            } else {
                entries[s.id] = Entry(firstSeen: now, lastSeen: now, activatedAt: onDelay <= 0 ? now : nil, latest: s)
                if onDelay <= 0 { activated.append(s) }
            }
        }

        for id in Array(entries.keys) where !seen.contains(id) {
            guard let e = entries[id] else { continue }
            if let at = e.activatedAt {
                if now - e.lastSeen >= offDelay {
                    entries.removeValue(forKey: id)
                    resolved.append((e.latest, now - at))
                }
            } else {
                // Never shown: it must be present continuously to activate.
                entries.removeValue(forKey: id)
            }
        }

        let active = entries.values.filter { $0.activatedAt != nil }.map { $0.latest }
        let current = active.max(by: { $0.priority < $1.priority })

        if active.isEmpty {
            if clearSince == nil { clearSince = now }
        } else {
            clearSince = nil
        }
        let allClear = clearSince.map { now - $0 >= clearDelay } ?? false
        return Output(current: current, allClear: allClear, activated: activated, resolved: resolved)
    }
}
