import Foundation

enum LLMError: LocalizedError {
    case noKey
    case badURL(String)
    case http(Int, String)
    case emptyResponse
    case decodeFailed(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .noKey:
            return "还没填 Key：点左下 ⚙ → 「📋 从剪贴板读入」（先在军师 App 里点「复制 Key 到剪贴板」）"
        case .badURL(let v):
            return "Base URL 不对：" + v
        case .http(let code, let body):
            return "接口返回 \(code)：" + String(body.prefix(120))
        case .emptyResponse:
            return "模型没返回内容，再试一次。"
        case .decodeFailed(let v):
            return "模型没按格式回答：" + String(v.prefix(80))
        case .network(let v):
            return "网络错误（键盘需开启「完全访问」）：" + v
        }
    }
}

private struct Envelope: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message
    }
    let choices: [Choice]
}

private struct Payload: Decodable {
    struct Item: Decodable {
        let tag: String?
        let text: String
    }
    let read: String?
    let options: [Item]
}

struct LLMClient {
    let settings: Settings

    func suggest(conversation: String, extra: String) async throws -> ReplyResult {
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw LLMError.noKey }

        var base = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        // 用户常只填 https://api.deepseek.com，漏了 /v1 → 自动补
        if !base.lowercased().contains("/v1"), base.lowercased().contains("deepseek") {
            base += "/v1"
        }
        guard let url = URL(string: base + "/chat/completions") else { throw LLMError.badURL(base) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "model": settings.model,
            "temperature": 0.9,
            "messages": [
                ["role": "system", "content": PromptBuilder.system],
                ["role": "user", "content": PromptBuilder.user(conversation: conversation, extra: extra)]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw LLMError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { throw LLMError.emptyResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw LLMError.http(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              let content = envelope.choices.first?.message.content,
              !content.isEmpty else {
            throw LLMError.emptyResponse
        }

        return try ReplyParser.parse(content)
    }
}

enum ReplyParser {
    static func parse(_ raw: String) throws -> ReplyResult {
        let cleaned = stripFences(raw)
        if let json = extractJSON(cleaned),
           let data = json.data(using: .utf8),
           let payload = try? JSONDecoder().decode(Payload.self, from: data) {
            let options = payload.options.prefix(3).map {
                ReplyOption(tag: $0.tag ?? "", text: $0.text)
            }
            if !options.isEmpty {
                return ReplyResult(read: payload.read ?? "", options: Array(options))
            }
        }

        let tags = ["稳健", "会撩", "强势"]
        let lines = cleaned
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t-*•0123456789.、")) }
            .filter { $0.count >= 4 }
        guard !lines.isEmpty else { throw LLMError.decodeFailed(raw) }

        let options = lines.prefix(3).enumerated().map { index, text in
            ReplyOption(tag: tags[min(index, tags.count - 1)], text: text)
        }
        return ReplyResult(read: "", options: Array(options))
    }

    private static func stripFences(_ s: String) -> String {
        var value = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("```") {
            if let firstBreak = value.firstIndex(of: "\n") {
                value = String(value[value.index(after: firstBreak)...])
            }
            if let range = value.range(of: "```", options: .backwards) {
                value = String(value[value.startIndex..<range.lowerBound])
            }
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractJSON(_ s: String) -> String? {
        guard let start = s.firstIndex(of: "{"), let end = s.lastIndex(of: "}"), start < end else {
            return nil
        }
        return String(s[start...end])
    }
}
