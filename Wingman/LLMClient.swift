import Foundation

enum LLMError: LocalizedError {
    case noKey
    case badURL(String)
    case http(Int, String)
    case emptyResponse
    case decodeFailed(String)
    case network(String)
    /// 免费额度用完 / 订阅过期，需要去 App 内订阅
    case subscriptionRequired(String)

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
        case .subscriptionRequired(let msg):
            return msg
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

    /// 键盘扩展里共享 session 有时会被系统秒拒，用独立 ephemeral 配置更稳。
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = true
        return URLSession(configuration: config)
    }()

    static func normalizedBase(_ raw: String) -> String {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if !base.lowercased().contains("/v1"), base.lowercased().contains("deepseek") {
            base += "/v1"
        }
        return base
    }

    /// 诊断：返回 Key 前缀、最终 URL、HTTP 状态或系统错误码。
    static func probe(settings: Settings) async -> String {
        var lines: [String] = []
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        lines.append("Key：" + (key.isEmpty ? "空" : "\(key.prefix(7))…\(key.suffix(4))｜\(key.count) 位"))
        let base = normalizedBase(settings.baseURL)
        let full = base + "/chat/completions"
        lines.append("URL：" + full)
        guard let url = URL(string: full) else { return lines.joined(separator: "\n") + "\nURL 非法" }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "model": settings.model,
            "max_tokens": 1,
            "messages": [["role": "user", "content": "hi"]]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            lines.append("HTTP：\(code)")
            if let text = String(data: data, encoding: .utf8) {
                lines.append("返回：" + String(text.prefix(100)))
            }
        } catch {
            let ns = error as NSError
            lines.append("错误：\(ns.localizedDescription)")
            lines.append("码：\(ns.domain) \(ns.code)")
        }
        return lines.joined(separator: "\n")
    }

    func suggest(conversation: String, extra: String, images: [Data] = []) async throws -> ReplyResult {
        // 免 Key 模式：所有请求走我们自己的后端，模型成本由我们承担
        if let backend = settings.backendURL {
            return try await RemoteClient(baseURL: backend).suggest(conversation: conversation, extra: extra)
        }

        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw LLMError.noKey }

        let base = LLMClient.normalizedBase(settings.baseURL)
        guard let url = URL(string: base + "/chat/completions") else { throw LLMError.badURL(base) }

        let prompt = PromptBuilder.user(conversation: conversation,
                                        extra: extra,
                                        imageCount: images.count)

        // content 是数组 = 多模态；字符串 = 纯文本
        func makeBody(withImages: Bool) -> [String: Any] {
            let userContent: Any
            if withImages, !images.isEmpty {
                var blocks: [[String: Any]] = [["type": "text", "text": prompt]]
                for data in images {
                    blocks.append([
                        "type": "image_url",
                        "image_url": ["url": "data:image/jpeg;base64," + data.base64EncodedString()]
                    ])
                }
                userContent = blocks
            } else {
                userContent = prompt
            }
            var body: [String: Any] = [
                "model": settings.model,
                "temperature": 0.9,
                "messages": [
                    ["role": "system", "content": PromptBuilder.system],
                    ["role": "user", "content": userContent]
                ]
            ]
            // deepseek-flash 默认开思考模式（effort=high），键盘里等不起。
            // 只对 DeepSeek 官方端点发这个字段，换别家 provider 不会被拒。
            if base.contains("deepseek") {
                if settings.deepThinking == true {
                    body["thinking"] = ["type": "enabled"]
                    body["reasoning_effort"] = "low"
                } else {
                    body["thinking"] = ["type": "disabled"]
                }
            }
            return body
        }

        func send(_ body: [String: Any]) async throws -> (Data, HTTPURLResponse) {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 60
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
            do {
                let (data, response) = try await LLMClient.session.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw LLMError.emptyResponse }
                return (data, http)
            } catch let error as LLMError {
                throw error
            } catch {
                throw LLMError.network(error.localizedDescription)
            }
        }

        var (data, http) = try await send(makeBody(withImages: true))

        // 换成了不支持看图的模型（比如 deepseek-v4-pro）时会返回 400。
        // 手里还有文字才值得退回纯文本重试；纯截图重试只会拿到胡话，直接说清原因。
        if http.statusCode == 400, !images.isEmpty {
            let hasText = !conversation.contains("以截图形式附在下面")
                && conversation.trimmingCharacters(in: .whitespacesAndNewlines).count > 12
            if hasText {
                (data, http) = try await send(makeBody(withImages: false))
            } else {
                throw LLMError.network("当前模型看不了图，把模型换成 deepseek-flash")
            }
        }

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

// MARK: - 免 Key 后端客户端

private struct RemoteBody: Decodable {
    struct Item: Decodable {
        let tag: String?
        let text: String
    }
    struct Usage: Decodable {
        let freeLeft: Int?
        let entitled: Bool?
        let expiresAt: String?
    }
    struct APIError: Decodable {
        let code: String?
        let message: String?
    }
    let read: String?
    let options: [Item]?
    let usage: Usage?
    let error: APIError?
}

private struct RemoteEntitlement: Decodable {
    let freeLeft: Int?
    let entitled: Bool?
    let freeUses: Int?
}

/// 走我们自己的后端：用户不需要任何 Key，成本与额度由服务端控制。
struct RemoteClient {
    let baseURL: URL

    private func endpoint(_ path: String) -> URL {
        baseURL.appendingPathComponent(path)
    }

    private func makeRequest(_ path: String, timeout: TimeInterval = 45) throws -> URLRequest {
        // 空设备 ID 会让服务端把两台设备算成两份独立额度，宁可直接失败
        guard Settings.deviceIdAvailable else {
            throw LLMError.network("无法识别设备，请先打开一次「军师」App")
        }
        var request = URLRequest(url: endpoint(path))
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Settings.deviceId, forHTTPHeaderField: "X-Device-Id")
        return request
    }

    func suggest(conversation: String, extra: String) async throws -> ReplyResult {
        var request = try makeRequest("v1/replies")
        let payload: [String: Any] = ["conversation": conversation, "extra": extra]
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await LLMClient.session.data(for: request)
        } catch {
            // 带上 host：地址填错 / 隧道挂了，一眼能看出是连哪台机器失败
            let host = baseURL.host ?? baseURL.absoluteString
            throw LLMError.network("连不上 \(host)（\(error.localizedDescription)）")
        }

        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        let decoded = try? JSONDecoder().decode(RemoteBody.self, from: data)

        if code == 402 || decoded?.error?.code == "subscription_required" {
            throw LLMError.subscriptionRequired("免费次数用完了：打开「军师」App 订阅后继续用")
        }
        if code == 429 {
            throw LLMError.subscriptionRequired("今天用得有点多了，明天再来")
        }
        guard (200..<300).contains(code) else {
            let message = decoded?.error?.message ?? "服务暂时不可用（\(code)）"
            throw LLMError.http(code, message)
        }
        guard let body = decoded, let rawOptions = body.options, !rawOptions.isEmpty else {
            throw LLMError.emptyResponse
        }

        let options = rawOptions.prefix(3).map { ReplyOption(tag: $0.tag ?? "", text: $0.text) }
        return ReplyResult(read: body.read ?? "", options: Array(options))
    }

    /// 订阅完成后上报交易，让服务端记账
    func verifyPurchase(transactionId: String, productId: String, expiresAt: Date?) async throws {
        var request = try makeRequest("v1/iap/verify", timeout: 30)
        var payload: [String: Any] = ["transactionId": transactionId, "productId": productId]
        if let expiresAt {
            payload["expiresAt"] = ISO8601DateFormatter().string(from: expiresAt)
        }
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        let (data, response) = try await LLMClient.session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(code) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw LLMError.http(code, text)
        }
    }

    /// 查询剩余免费次数 / 订阅状态
    func entitlement() async throws -> (freeLeft: Int, entitled: Bool) {
        guard Settings.deviceIdAvailable else {
            throw LLMError.network("无法识别设备，请先打开一次「军师」App")
        }
        var request = URLRequest(url: endpoint("v1/entitlement"))
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue(Settings.deviceId, forHTTPHeaderField: "X-Device-Id")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await LLMClient.session.data(for: request)
        } catch {
            throw LLMError.network("连不上 \(baseURL.host ?? "")")
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw LLMError.http((response as? HTTPURLResponse)?.statusCode ?? -1, "")
        }
        let body = try JSONDecoder().decode(RemoteEntitlement.self, from: data)
        return (body.freeLeft ?? 0, body.entitled ?? false)
    }
}
