import Foundation

protocol LLMClient {
    func complete(system: String, user: String) async throws -> String
}

enum LLMError: LocalizedError {
    case badURL
    case http(Int, String)
    case refusal
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .badURL: return "AI endpoint URL is invalid"
        case .http(let code, let body): return "AI request failed (\(code)): \(body.prefix(200))"
        case .refusal: return "The model declined this request"
        case .emptyResponse: return "The model returned no text"
        }
    }
}

/// Claude via the Messages API (raw HTTP — there's no official Swift SDK).
struct AnthropicClient: LLMClient {
    var apiKey: String
    var model: String

    func complete(system: String, user: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": system,
            "messages": [["role": "user", "content": user]],
        ]
        // Cleanup is a light task: low effort keeps latency down on models that support it.
        if Self.supportsEffort(model) {
            body["output_config"] = ["effort": "low"]
        }
        // If a safety classifier declines, let the API retry on its recommended fallback model.
        if Self.supportsDefaultFallbacks(model) {
            body["fallbacks"] = "default"
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw LLMError.http(status, String(decoding: data, as: UTF8.self))
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        if json["stop_reason"] as? String == "refusal" { throw LLMError.refusal }
        let blocks = json["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        guard !text.isEmpty else { throw LLMError.emptyResponse }
        return text
    }

    static func supportsEffort(_ model: String) -> Bool {
        ["claude-opus-5", "claude-sonnet-5", "claude-fable-5", "claude-opus-4-8", "claude-opus-4-7",
         "claude-opus-4-6", "claude-sonnet-4-6"].contains { model.hasPrefix($0) }
    }

    static func supportsDefaultFallbacks(_ model: String) -> Bool {
        ["claude-opus-5", "claude-sonnet-5-5", "claude-fable-5"].contains { model.hasPrefix($0) }
    }
}

/// Any `/chat/completions` server: Ollama, LM Studio, OpenAI, Groq, OpenRouter…
struct OpenAICompatibleClient: LLMClient {
    var baseURL: String
    var model: String
    var apiKey: String

    func complete(system: String, user: String) async throws -> String {
        let trimmed = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: trimmed + "/chat/completions") else { throw LLMError.badURL }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
        ])

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw LLMError.http(status, String(decoding: data, as: UTF8.self))
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let message = (json?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any]
        guard let text = message?["content"] as? String, !text.isEmpty else { throw LLMError.emptyResponse }
        return text
    }
}
