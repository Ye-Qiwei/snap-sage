import Foundation

/// Local-only usage log (JSON lines): which suggestions were shown, whether they got fixed, and
/// which photos were taken. Never uploaded; can be cleared from Settings.
final class SuggestionLog {
    static let shared = SuggestionLog()

    private let queue = DispatchQueue(label: "suggestion.log")
    private let url: URL
    private let formatter = ISO8601DateFormatter()

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("suggestion-log.jsonl")
    }

    func record(_ event: String, _ fields: [String: Any] = [:]) {
        let time = Date()
        queue.async {
            var object = fields
            object["event"] = event
            object["time"] = self.formatter.string(from: time)
            guard JSONSerialization.isValidJSONObject(object),
                  var line = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
            line.append(0x0A)
            if let handle = try? FileHandle(forWritingTo: self.url) {
                handle.seekToEndOfFile()
                handle.write(line)
                try? handle.close()
            } else {
                try? line.write(to: self.url)
            }
        }
    }

    func clear(completion: @escaping () -> Void = {}) {
        queue.async {
            try? FileManager.default.removeItem(at: self.url)
            DispatchQueue.main.async(execute: completion)
        }
    }
}
