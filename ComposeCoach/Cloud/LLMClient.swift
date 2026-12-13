import Foundation

struct LLMRequest {
    var model: LLMModel
    /// Stable per scene and cached by the provider.
    var system: String
    var imageJPEG: Data?
    var userText: String
    var maxTokens = 700
}

struct LLMResponse {
    var text: String
    var usage: LLMUsage
    var latency: Double
    var costUSD: Double
}

enum LLMError: Error, Equatable {
    case noKey
    case unauthorized
    case rateLimited
    case http(Int, String)
    case network(String)
    case badResponse
}

/// Calls the Anthropic Messages API, or DeepSeek's compatible endpoint, with one image and one prompt.
final class LLMClient {
    static let shared = LLMClient()

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 40
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func send(_ request: LLMRequest, apiKey: String) async throws -> LLMResponse {
        do {
            return try await send(request, apiKey: apiKey, latencyFields: true)
        } catch LLMError.http(400, let message) where !request.model.latencyFields.isEmpty
            && ["thinking", "effort", "output_config"].contains(where: { message.lowercased().contains($0) }) {
            // A model that rejects the speed settings: ask again without them.
            return try await send(request, apiKey: apiKey, latencyFields: false)
        }
    }

    private func send(_ request: LLMRequest, apiKey: String, latencyFields: Bool) async throws -> LLMResponse {
        let provider = request.model.provider
        var urlRequest = URLRequest(url: provider.endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "content-type")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body(for: request, latencyFields: latencyFields))

        let start = Date()
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: urlRequest)
        } catch {
            throw LLMError.network(error.localizedDescription)
        }
        let (data, response) = result
        let latency = Date().timeIntervalSince(start)
        guard let http = response as? HTTPURLResponse else { throw LLMError.badResponse }
        guard http.statusCode == 200 else {
            let message = Self.errorMessage(data)
            switch http.statusCode {
            case 401, 403: throw LLMError.unauthorized
            case 429: throw LLMError.rateLimited
            default: throw LLMError.http(http.statusCode, message)
            }
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LLMError.badResponse
        }
        let blocks = object["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        let usage = Self.usage(object["usage"] as? [String: Any])
        return LLMResponse(text: text, usage: usage, latency: latency,
                           costUSD: request.model.cost(usage, at: start))
    }

    private func body(for request: LLMRequest, latencyFields: Bool) -> [String: Any] {
        var content: [[String: Any]] = []
        if let jpeg = request.imageJPEG {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()],
            ])
        }
        content.append(["type": "text", "text": request.userText])

        var body: [String: Any] = [
            "model": request.model.id,
            "max_tokens": request.maxTokens,
            // Claude caches the scene's rule cards; DeepSeek caches automatically and ignores the marker.
            "system": [["type": "text", "text": request.system, "cache_control": ["type": "ephemeral"]]],
            "messages": [["role": "user", "content": content]],
        ]
        if latencyFields {
            for (key, value) in request.model.latencyFields {
                body[key] = value
            }
        }
        return body
    }

    // MARK: Model lists

    /// The provider's current models that can be used here, with what the list says about them.
    func listModels(provider: LLMProviderID, apiKey: String) async throws -> [LLMModel] {
        var models: [LLMModel] = []
        var url = provider.modelsEndpoint
        for _ in 0..<5 {
            var request = URLRequest(url: url)
            switch provider {
            case .claude:
                request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            case .deepseek:
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            let result: (Data, URLResponse)
            do {
                result = try await session.data(for: request)
            } catch {
                throw LLMError.network(error.localizedDescription)
            }
            let (data, response) = result
            guard let http = response as? HTTPURLResponse else { throw LLMError.badResponse }
            guard http.statusCode == 200 else {
                if http.statusCode == 401 || http.statusCode == 403 { throw LLMError.unauthorized }
                throw LLMError.http(http.statusCode, Self.errorMessage(data))
            }
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw LLMError.badResponse
            }
            let entries = object["data"] as? [[String: Any]] ?? []
            models += entries.compactMap { Self.model(from: $0, provider: provider) }
            if provider == .claude, (object["has_more"] as? Bool) == true, let last = object["last_id"] as? String,
               var components = URLComponents(url: provider.modelsEndpoint, resolvingAgainstBaseURL: false) {
                components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "after_id", value: last)]
                if let next = components.url { url = next; continue }
            }
            break
        }
        return models
    }

    private static func model(from e: [String: Any], provider: LLMProviderID) -> LLMModel? {
        guard let id = e["id"] as? String, !id.isEmpty else { return nil }
        func flag(_ path: [String]) -> Bool? {
            var node: Any? = e["capabilities"]
            for key in path {
                node = (node as? [String: Any])?[key]
            }
            return node as? Bool
        }
        switch provider {
        case .claude:
            if let lifecycle = e["lifecycle"] as? String, lifecycle != "active" { return nil }
            return LLMModel(id: id, provider: .claude,
                            displayName: (e["display_name"] as? String) ?? id,
                            line: (e["line"] as? String) ?? LLMModel.guessLine(id),
                            imageInput: flag(["image_input", "supported"]),
                            thinkingDisabled: flag(["thinking", "types", "disabled", "supported"]),
                            thinkingBetweenTools: flag(["thinking", "types", "between_tools", "supported"]),
                            effortLow: flag(["effort", "low", "supported"]))
        case .deepseek:
            let modalities = e["input_modalities"] as? [String]
            return LLMModel(id: id, provider: .deepseek,
                            displayName: (e["name"] as? String) ?? id,
                            line: LLMModel.guessLine(id),
                            // DeepSeek documents images only for its Flash model.
                            imageInput: modalities.map { $0.contains("image") } ?? id.contains("flash"),
                            thinkingDisabled: true,
                            thinkingBetweenTools: nil,
                            effortLow: nil)
        }
    }

    private static func usage(_ u: [String: Any]?) -> LLMUsage {
        func int(_ key: String) -> Int { (u?[key] as? NSNumber)?.intValue ?? 0 }
        return LLMUsage(input: int("input_tokens"), output: int("output_tokens"),
                        cacheRead: int("cache_read_input_tokens"), cacheWrite: int("cache_creation_input_tokens"))
    }

    private static func errorMessage(_ data: Data) -> String {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = object["error"] as? [String: Any],
           let message = error["message"] as? String {
            return String(message.prefix(120))
        }
        return String(data: data.prefix(120), encoding: .utf8) ?? ""
    }
}
