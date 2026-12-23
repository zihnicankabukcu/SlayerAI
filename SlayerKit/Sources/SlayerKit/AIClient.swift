import Foundation

public enum AIRole: String, Codable, Sendable { case user, assistant }

/// Mesaj parçası: metin, görsel, PDF ya da araç çağrısı/sonucu. Her sağlayıcının kendi biçimine çevrilir.
public enum AIPart: Sendable {
    case text(String)
    case image(Data, mime: String)
    case pdf(Data, name: String)
    /// Sağlayıcıya ait ham bağlam bloğu (Claude thinking / Responses output item); araç turlarında aynen geri gönderilir.
    case thinking(json: String)
    /// Modelin istediği araç çağrısı. `input` JSON metni; `extra` sağlayıcıya özel ek alan (JSON) ya da nil.
    case toolUse(id: String, name: String, input: String, extra: String?)
    case toolResult(id: String, name: String, content: String)
}

public struct AIMessage: Sendable {
    public var role: AIRole
    public var parts: [AIPart]
    public init(role: AIRole, parts: [AIPart]) { self.role = role; self.parts = parts }
    public init(role: AIRole, text: String) { self.role = role; self.parts = [.text(text)] }
    public static func user(_ text: String) -> AIMessage { AIMessage(role: .user, text: text) }
    public static func assistant(_ text: String) -> AIMessage { AIMessage(role: .assistant, text: text) }
}

/// Modele sunulan araç. `schema` parametrelerin JSON Schema metnidir.
public struct AITool: Sendable {
    public var name: String
    public var description: String
    public var schema: String
    public init(name: String, description: String, schema: String) {
        self.name = name; self.description = description; self.schema = schema
    }
}

public struct AIToolCall: Sendable {
    public var id: String
    public var name: String
    public var input: String
    public var extra: String?
    public init(id: String, name: String, input: String, extra: String? = nil) {
        self.id = id; self.name = name; self.input = input; self.extra = extra
    }
}

public struct AIUsageDelta: Sendable {
    public var input = 0, output = 0, cached = 0
    public var cacheWrite = 0
    public var inputReported = false, outputReported = false
    public init() {}
}

/// Tek bir akışlı istek. Sağlayıcıya göre Anthropic Messages ya da OpenAI Chat Completions biçimi.
struct AIClient {
    var provider: AIProvider
    var key: String

    struct Partial {
        var id = ""
        var name = ""
        var json = ""
        var extra: String?
    }

    struct Result {
        var text = ""
        var usage = AIUsageDelta()
        var stopReason: String?
        var refused = false
        var error: String?
        var calls: [Int: Partial] = [:]
        var thinking: [Int: [String: Any]] = [:]

        var toolCalls: [AIToolCall] {
            calls.keys.sorted().compactMap { i -> AIToolCall? in
                guard let p = calls[i], !p.name.isEmpty else { return nil }
                let args = p.json.trimmingCharacters(in: .whitespacesAndNewlines)
                return AIToolCall(id: p.id.isEmpty ? "call_\(i)" : p.id, name: p.name,
                                  input: args.isEmpty ? "{}" : args, extra: p.extra)
            }
        }

        var thinkingBlocks: [String] {
            thinking.keys.sorted().compactMap { i -> String? in
                guard let d = thinking[i], let data = try? JSONSerialization.data(withJSONObject: d) else { return nil }
                return String(data: data, encoding: .utf8)
            }
        }
    }

    struct Options {
        var model: String
        var maxTokens: Int
        var effort: String?       // seçilen modelin desteklediği düzey
        var tools: [AITool] = []
        var noTools = false       // araçlar tanımlı kalır ama bu turda çağrılamaz
    }

    func stream(system: String, messages: [AIMessage], options: Options,
                onText: (String) -> Void, shouldStop: (String) -> Bool) async throws -> Result {
        guard !key.isEmpty else { throw AIError.message("\(provider.title) API anahtarı girilmemiş (Ayarlar › Yapay zekâ).") }
        guard !options.model.isEmpty else { throw AIError.message("\(provider.title) için model seçilmemiş (Ayarlar › Yapay zekâ).") }

        // GPT-6'nın Chat Completions uç noktası, muhakeme + function tools birleşimini
        // reddedebilir. Araçlı sohbeti (son, araçsız yanıt turu dahil) Responses'ta tut.
        if AIReasoningPolicy.usesResponses(provider: provider.rawValue, model: options.model, effort: options.effort, hasTools: !options.tools.isEmpty) {
            return try await streamResponses(system: system, messages: messages, options: options,
                                             onText: onText)
        }

        // Sağlayıcı bir parametreyi reddederse o parametre düşürülüp tekrar denenir.
        var flags = RequestFlags(provider: provider, effort: options.effort)
        // Bazı OpenAI modelleri araçlarla birlikte muhakemeyi kabul etmez; bir kez öğrenilince sonraki isteklerde baştan kapatılır.
        if provider == .openai && !options.tools.isEmpty && NoReasoningModels.contains(options.model) { flags.toolEffort = "none" }
        var bytes: URLSession.AsyncBytes
        var attempt = 0
        while true {
            attempt += 1
            let request = try makeRequest(system: system, messages: messages, options: options, flags: flags)
            let (b, response) = try await URLSession.shared.bytes(for: request, delegate: provider.isGateway ? GatewayRedirectPolicy.shared : nil)
            guard let http = response as? HTTPURLResponse else { throw AIError.message("Sunucudan geçersiz yanıt.") }
            if (200..<300).contains(http.statusCode) { bytes = b; break }
            var body = ""
            for try await line in b.lines { body += line; if body.count > 3000 { break } }
            if http.statusCode == 400, attempt < 5, flags.relax(for: body.lowercased(), usesTools: !options.tools.isEmpty) {
                if provider == .openai && flags.toolEffort == "none" { NoReasoningModels.insert(options.model) }
                continue
            }
            throw AIError.message(Self.describe(provider: provider, status: http.statusCode, body: body))
        }

        var result = Result()
        var marker = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { marker = true; break }
            if payload.isEmpty { continue }
            guard let data = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw AIError.message("Yanıt akışında bozuk veri alındı.")
            }
            if obj["type"] as? String == "message_stop" { marker = true; break }
            if obj["error"] != nil { throw AIError.message("Sağlayıcı akış sırasında hata bildirdi.") }
            if provider == .anthropic { Self.parseAnthropic(obj, into: &result) } else { Self.parseOpenAI(obj, into: &result) }
            onText(result.text)
            if shouldStop(result.text), result.calls.isEmpty, result.error == nil { return result }
        }
        if provider.isGateway && result.error != nil { throw AIError.message("\(provider.title) yanıt akışında hata bildirdi.") }
        if let e = result.error, result.text.isEmpty, result.toolCalls.isEmpty { throw AIError.message("\(provider.title) hatası: " + e) }
        if result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && result.stopReason == "max_tokens" && result.toolCalls.isEmpty {
            throw AIError.message("Model cevap yazmadan önce düşünme bütçesini bitirdi. Düşünme eforunu düşür ya da tekrar dene.")
        }
        try Self.validateEnd(result, provider: provider, marker: marker)
        return result
    }

    // A transport EOF alone must never authorize execution of a tool.
    static func validateEnd(_ result: Result, provider: AIProvider, marker: Bool) throws {
        guard result.error == nil else { throw AIError.message("Yanıt akışında hata oluştu.") }
        let reason = result.stopReason ?? ""
        if reason == "max_tokens" || reason == "model_context_window_exceeded" || reason == "pause_turn" {
            throw AIError.message("Model sınırına ulaşıldı. Yanıt yarıda kaldı. Kaldığı yerden devam etmesini isteyebilirsin.")
        }
        let valid = provider == .anthropic
            ? ["end_turn","stop_sequence","tool_use","refusal"].contains(reason) && marker
            : ["stop","tool_calls","content_filter"].contains(reason) || (reason.isEmpty && marker && result.calls.isEmpty)
        guard valid else { throw AIError.message("Yanıt akışı tamamlanmadı. Bu adımın araçları çalıştırılmadı.") }
        if !result.calls.isEmpty {
            guard reason == (provider == .anthropic ? "tool_use" : "tool_calls") else {
                throw AIError.message("Araç çağrısı tamamlanmadı.")
            }
        }
        try validateCalls(result)
    }

    static func validateCalls(_ result: Result) throws {
        var ids = Set<String>()
        for call in result.calls.values {
            let args = call.json.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !call.name.isEmpty, !call.id.isEmpty, ids.insert(call.id).inserted,
                  (try? JSONSerialization.jsonObject(with: Data((args.isEmpty ? "{}" : args).utf8))) is [String: Any] else {
                throw AIError.message("Eksik veya yinelenen araç çağrısı çalıştırılmadı.")
            }
        }
    }

    // MARK: OpenAI Responses (GPT-6 araç döngüsü)

    /// Responses girişinde araç sonuçları ayrı item'lardır. Önceki turdan gelen
    /// ham output item'ları (şifreli reasoning dahil) sıralarıyla tekrar gönderilir.
    static func responsesItems(_ m: AIMessage) -> [[String: Any]] {
        let replay = m.parts.compactMap { part -> [String: Any]? in
            guard case .thinking(let json) = part else { return nil }
            let item = jsonObject(json)
            return item["type"] == nil ? nil : item
        }
        // AIEngine aynı zamanda kullanıcıya gösterilen metin ve araç çağrılarını
        // ekler. Ham Responses item'ları mevcutsa bunları ikinci kez göndermeyiz.
        if m.role == .assistant, !replay.isEmpty { return replay }

        if m.parts.count == 1, case .text(let t) = m.parts[0] {
            return [["role": m.role.rawValue, "content": t]]
        }
        var items: [[String: Any]] = []
        var content: [[String: Any]] = []
        func flush() {
            guard !content.isEmpty else { return }
            items.append(["role": m.role.rawValue, "content": content])
            content = []
        }
        for part in m.parts {
            switch part {
            case .text(let t):
                content.append(["type": m.role == .assistant ? "output_text" : "input_text", "text": t])
            case .image(let d, let mime):
                content.append(["type": "input_image", "image_url": "data:\(mime);base64,\(d.base64EncodedString())", "detail": "auto"])
            case .pdf(let d, let name):
                content.append(["type": "input_file", "filename": name, "file_data": "data:application/pdf;base64,\(d.base64EncodedString())"])
            case .toolUse(let id, let name, let input, _):
                flush()
                items.append(["type": "function_call", "call_id": id, "name": name, "arguments": input])
            case .toolResult(let id, _, let result):
                flush()
                items.append(["type": "function_call_output", "call_id": id, "output": result])
            case .thinking: break
            }
        }
        flush()
        return items
    }

    private func streamResponses(system: String, messages: [AIMessage], options: Options,
                                 onText: (String) -> Void) async throws -> Result {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!, timeoutInterval: 240)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let input = [["role": "developer", "content": system] as [String: Any]]
            + messages.flatMap(Self.responsesItems)
        let definitions = options.tools.map { t -> [String: Any] in
            let schema = Self.jsonObject(t.schema)
            return ["type": "function", "name": t.name, "description": t.description,
                    "parameters": schema.isEmpty ? ["type": "object", "properties": [String: Any]()] : schema,
                    "strict": false]
        }
        var body: [String: Any] = [
            "model": options.model, "input": input, "stream": true,
            "max_output_tokens": options.maxTokens, "store": false,
            "include": ["reasoning.encrypted_content"]
        ]
        if !definitions.isEmpty { body["tools"] = definitions; body["tool_choice"] = options.noTools ? "none" : "auto" }
        if let effort = options.effort { body["reasoning"] = ["effort": effort] }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIError.message("Sunucudan geçersiz yanıt.") }
        guard (200..<300).contains(http.statusCode) else {
            var detail = ""
            for try await line in bytes.lines { detail += line; if detail.count > 3000 { break } }
            throw AIError.message(Self.describe(provider: provider, status: http.statusCode, body: detail))
        }

        var result = Result()
        var terminal = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let obj = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
            let kind = obj["type"] as? String ?? ""
            switch kind {
            case "response.output_text.delta":
                result.text += obj["delta"] as? String ?? ""
                onText(result.text)
            case "response.refusal.delta":
                result.refused = true
            case "response.completed", "response.incomplete", "response.failed":
                guard let final = obj["response"] as? [String: Any] else {
                    throw AIError.message("Responses API: son yanıt okunamadı.")
                }
                Self.parseResponsesFinal(final, into: &result)
                if let error = result.error { throw AIError.message("Responses API: " + error) }
                if kind == "response.failed" {
                    throw AIError.message(result.error ?? "Responses API: model isteği başarısız.")
                }
                guard kind == "response.completed" else {
                    onText(result.text)
                    throw AIError.message("Yanıt sağlayıcı tarafından yarıda kesildi. Eksik araç çağrıları çalıştırılmadı.")
                }
                try Self.validateCalls(result)
                terminal = true
                onText(result.text)
            case "error":
                let detail = obj["message"] as? String ?? (obj["error"] as? [String: Any])?["message"] as? String ?? "bilinmeyen hata"
                throw AIError.message("Responses API: " + detail)
            default: break
            }
            if terminal { break }
        }
        guard terminal else { throw AIError.message("Responses API akışı tamamlanmadan kesildi; araçlar çalıştırılmadı.") }
        if options.noTools && !result.calls.isEmpty { throw AIError.message("Responses API: kapalı araç turunda çağrı döndü.") }
        return result
    }

    static func parseResponsesFinal(_ final: [String: Any], into r: inout Result) {
        r.calls = [:]
        r.thinking = [:]
        var texts: [String] = []
        for (index, item) in (final["output"] as? [[String: Any]] ?? []).enumerated() {
            // Tüm output item'ları tek tek ve orijinal sırada saklanır.
            r.thinking[index] = item
            switch item["type"] as? String {
            case "function_call":
                guard let id = item["call_id"] as? String, !id.isEmpty,
                      let name = item["name"] as? String, !name.isEmpty,
                      let arguments = item["arguments"] as? String else {
                    r.error = "Geçersiz function_call item."
                    continue
                }
                r.calls[index] = Partial(id: id, name: name, json: arguments)
            case "message":
                for part in item["content"] as? [[String: Any]] ?? [] {
                    if part["type"] as? String == "output_text", let t = part["text"] as? String { texts.append(t) }
                    if part["type"] as? String == "refusal" { r.refused = true }
                }
            default: break
            }
        }
        r.text = texts.joined(separator: "\n\n")
        if let u = final["usage"] as? [String: Any] {
            r.usage.inputReported = u["input_tokens"] is Int
            r.usage.outputReported = u["output_tokens"] is Int
            r.usage.input = u["input_tokens"] as? Int ?? 0
            r.usage.output = u["output_tokens"] as? Int ?? 0
            r.usage.cached = (u["input_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int ?? 0
        }
        r.stopReason = (final["incomplete_details"] as? [String: Any])?["reason"] as? String ?? final["status"] as? String
        if let error = final["error"] as? [String: Any] { r.error = error["message"] as? String ?? "bilinmeyen hata" }
    }

    // MARK: İstek

    struct RequestFlags {
        var temperature = false          // hiçbir sağlayıcıya varsayılan olarak gönderilmez
        var effort: String?
        var toolEffort: String?          // OpenAI: araç kullanılırken reasoning_effort
        var includeUsage: Bool
        var completionTokensKey: String  // "max_tokens" ya da "max_completion_tokens"

        init(provider: AIProvider, effort: String?) {
            self.effort = effort
            includeUsage = provider != .anthropic
            completionTokensKey = provider == .openai ? "max_completion_tokens" : "max_tokens"
        }

        /// Hata metnine bakarak sorunlu parametreyi gevşetir; değişiklik yapıldıysa true.
        mutating func relax(for body: String, usesTools: Bool = false) -> Bool {
            if effort == nil && body.contains("reasoning_effort") {
                if toolEffort == "none" { toolEffort = nil; return true }
                if toolEffort == nil && usesTools && body.contains("none") && body.contains("function tools") { toolEffort = "none"; return true }
            }
            if includeUsage && body.contains("stream_options") { includeUsage = false; return true }
            if completionTokensKey == "max_tokens" && body.contains("max_completion_tokens") { completionTokensKey = "max_completion_tokens"; return true }
            if completionTokensKey == "max_completion_tokens" && body.contains("max_completion_tokens") && body.contains("unsupported") { completionTokensKey = "max_tokens"; return true }
            return false
        }
    }

    private static func jsonObject(_ s: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:]
    }

    private func toolObjects(_ tools: [AITool]) -> [[String: Any]] {
        tools.map { t -> [String: Any] in
            var schema = Self.jsonObject(t.schema)
            if schema.isEmpty { schema = ["type": "object", "properties": [String: Any]()] }
            switch provider {
            case .anthropic:
                return ["name": t.name, "description": t.description, "input_schema": schema]
            case .openai, .gemini, .oneAI, .inferway, .malibu:
                return ["type": "function", "function": ["name": t.name, "description": t.description, "parameters": schema] as [String: Any]]
            }
        }
    }

    func makeRequest(system: String, messages: [AIMessage], options: Options, flags: RequestFlags) throws -> URLRequest {
        var req = URLRequest(url: provider.chatURL, timeoutInterval: 240)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["model": options.model, "stream": true]
        let usesTools = !options.tools.isEmpty
        switch provider {
        case .anthropic:
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body["max_tokens"] = options.maxTokens
            // Sabit sistem metni önbelleğe alınır: her istekte tekrar gönderilen kurallar ucuzlar.
            body["system"] = [["type": "text", "text": system, "cache_control": ["type": "ephemeral"]]]
            body["messages"] = messages.map(Self.anthropicMessage)
            if let effort = flags.effort { body["output_config"] = ["effort": effort] }
            if usesTools {
                body["tools"] = toolObjects(options.tools)
                if options.noTools { body["tool_choice"] = ["type": "none"] }
            }
        case .openai, .gemini, .oneAI, .inferway, .malibu:
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            body[flags.completionTokensKey] = options.maxTokens
            let provider = self.provider
            body["messages"] = [["role": "system", "content": system]] + messages.flatMap { Self.openAIMessages($0, provider: provider) }
            if flags.includeUsage { body["stream_options"] = ["include_usage": true] }
            if let effort = flags.effort { body["reasoning_effort"] = effort }
            else if let e = flags.toolEffort, usesTools { body["reasoning_effort"] = e }
            if usesTools {
                body["tools"] = toolObjects(options.tools)
                if options.noTools { body["tool_choice"] = "none" }
            }
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    static func anthropicMessage(_ m: AIMessage) -> [String: Any] {
        // Claude düşünme blokları içerikte en başta durmalı; araç sonuçları kullanıcı mesajında en başta.
        var content: [[String: Any]] = []
        for part in m.parts {
            switch part {
            case .thinking(let json): content.append(jsonObject(json))
            default: break
            }
        }
        for part in m.parts {
            switch part {
            case .thinking: break
            case .text(let t): content.append(["type": "text", "text": t])
            case .image(let d, let mime):
                content.append(["type": "image", "source": ["type": "base64", "media_type": mime, "data": d.base64EncodedString()]])
            case .pdf(let d, _):
                content.append(["type": "document", "source": ["type": "base64", "media_type": "application/pdf", "data": d.base64EncodedString()]])
            case .toolUse(let id, let name, let input, _):
                content.append(["type": "tool_use", "id": id, "name": name, "input": jsonObject(input)])
            case .toolResult(let id, _, let result):
                content.append(["type": "tool_result", "tool_use_id": id, "content": result])
            }
        }
        return ["role": m.role.rawValue, "content": content]
    }

    /// OpenAI biçiminde bir AI mesajı birden çok mesaja açılabilir (her araç sonucu ayrı `tool` mesajıdır).
    static func openAIMessages(_ m: AIMessage, provider: AIProvider) -> [[String: Any]] {
        // Yalnız metin içeren mesaj düz metin olarak gider (en geniş uyumluluk).
        if m.parts.count == 1, case .text(let t) = m.parts[0] { return [["role": m.role.rawValue, "content": t]] }

        var out: [[String: Any]] = []
        var texts: [String] = []
        var calls: [[String: Any]] = []
        var rich: [[String: Any]] = []

        for part in m.parts {
            switch part {
            case .thinking: break
            case .text(let t):
                texts.append(t)
                rich.append(["type": "text", "text": t])
            case .image(let d, let mime):
                rich.append(["type": "image_url", "image_url": ["url": "data:\(mime);base64,\(d.base64EncodedString())"]])
            case .pdf(let d, let name):
                rich.append(["type": "file", "file": ["filename": name, "file_data": "data:application/pdf;base64,\(d.base64EncodedString())"]])
            case .toolUse(let id, let name, let input, let extra):
                var call: [String: Any] = ["id": id, "type": "function", "function": ["name": name, "arguments": input]]
                if let extra, let obj = try? JSONSerialization.jsonObject(with: Data(extra.utf8)) { call["extra_content"] = obj }
                calls.append(call)
            case .toolResult(let id, let name, let result):
                var msg: [String: Any] = ["role": "tool", "tool_call_id": id, "content": result]
                if provider == .gemini { msg["name"] = name }
                out.append(msg)
            }
        }

        if !calls.isEmpty {
            let content: Any = texts.isEmpty ? NSNull() : texts.joined(separator: "\n\n")
            out.append(["role": "assistant", "content": content, "tool_calls": calls])
        } else if !rich.isEmpty {
            out.append(["role": m.role.rawValue, "content": rich])
        }
        return out
    }

    // MARK: Akış ayrıştırma

    static func parseAnthropic(_ o: [String: Any], into r: inout Result) {
        let index = o["index"] as? Int ?? 0
        switch o["type"] as? String {
        case "message_start":
            if let u = (o["message"] as? [String: Any])?["usage"] as? [String: Any] {
                r.usage.inputReported = u["input_tokens"] is Int
                r.usage.cacheWrite += u["cache_creation_input_tokens"] as? Int ?? 0
                r.usage.input += (u["input_tokens"] as? Int ?? 0) + (u["cache_creation_input_tokens"] as? Int ?? 0)
                r.usage.cached += u["cache_read_input_tokens"] as? Int ?? 0
            }
        case "content_block_start":
            guard let b = o["content_block"] as? [String: Any] else { break }
            switch b["type"] as? String {
            case "tool_use":
                var p = Partial()
                p.id = b["id"] as? String ?? ""
                p.name = b["name"] as? String ?? ""
                r.calls[index] = p
            case "thinking":
                r.thinking[index] = ["type": "thinking", "thinking": b["thinking"] as? String ?? "", "signature": b["signature"] as? String ?? ""]
            case "redacted_thinking":
                r.thinking[index] = b
            default: break
            }
        case "content_block_delta":
            guard let d = o["delta"] as? [String: Any] else { break }
            switch d["type"] as? String {
            case "text_delta":
                if let t = d["text"] as? String { r.text += t }
            case "input_json_delta":
                r.calls[index]?.json += d["partial_json"] as? String ?? ""
            case "thinking_delta":
                let old = r.thinking[index]?["thinking"] as? String ?? ""
                r.thinking[index]?["thinking"] = old + (d["thinking"] as? String ?? "")
            case "signature_delta":
                r.thinking[index]?["signature"] = d["signature"] as? String ?? ""
            default: break
            }
        case "message_delta":
            if let u = o["usage"] as? [String: Any], let output = u["output_tokens"] as? Int { r.usage.output = output; r.usage.outputReported = true }
            if let reason = (o["delta"] as? [String: Any])?["stop_reason"] as? String {
                r.stopReason = reason
                if reason == "refusal" { r.refused = true }
            }
        case "error":
            r.error = (o["error"] as? [String: Any])?["message"] as? String ?? "bilinmeyen hata"
        default: break
        }
    }

    static func parseOpenAI(_ o: [String: Any], into r: inout Result) {
        if let choices = o["choices"] as? [[String: Any]], let first = choices.first {
            if let d = first["delta"] as? [String: Any] {
                if let refusal = d["refusal"] as? String, !refusal.isEmpty { r.refused = true }
                if let t = d["content"] as? String { r.text += t }
                if let tcs = d["tool_calls"] as? [[String: Any]] {
                    for tc in tcs {
                        let id = tc["id"] as? String ?? ""
                        let last = r.calls.keys.max()
                        let idx: Int
                        if let i = tc["index"] as? Int { idx = i }
                        else if !id.isEmpty { idx = (last ?? -1) + 1 }       // bazı sağlayıcılar index göndermez
                        else { idx = last ?? 0 }
                        var p = r.calls[idx] ?? Partial()
                        if !id.isEmpty { p.id = id }
                        if let f = tc["function"] as? [String: Any] {
                            if let n = f["name"] as? String, !n.isEmpty { p.name = n }
                            if let a = f["arguments"] as? String { p.json += a }
                        }
                        if let ex = tc["extra_content"], JSONSerialization.isValidJSONObject(ex),
                           let data = try? JSONSerialization.data(withJSONObject: ex) {
                            p.extra = String(data: data, encoding: .utf8)
                        }
                        r.calls[idx] = p
                    }
                }
            }
            if let reason = first["finish_reason"] as? String {
                r.stopReason = reason == "length" ? "max_tokens" : reason
                if reason == "content_filter" { r.refused = true }
            }
        }
        if let u = o["usage"] as? [String: Any] {
            if u["prompt_tokens"] is Int { r.usage.inputReported = true }
            if u["completion_tokens"] is Int { r.usage.outputReported = true }
            r.usage.input = u["prompt_tokens"] as? Int ?? r.usage.input
            r.usage.output = u["completion_tokens"] as? Int ?? r.usage.output
            if let det = u["prompt_tokens_details"] as? [String: Any] { r.usage.cached = det["cached_tokens"] as? Int ?? r.usage.cached }
        }
        if let e = o["error"] as? [String: Any] { r.error = e["message"] as? String ?? "bilinmeyen hata" }
    }

    static func describe(provider: AIProvider, status: Int, body: String) -> String {
        var detail = body
        if let d = body.data(using: .utf8), let any = try? JSONSerialization.jsonObject(with: d) {
            let o = (any as? [String: Any]) ?? ((any as? [[String: Any]])?.first ?? [:])
            detail = ((o["error"] as? [String: Any])?["message"] as? String) ?? (o["message"] as? String) ?? body
        }
        let hint: String
        switch status {
        case 401: hint = "\(provider.title) API anahtarı geçersiz."
        case 402: hint = "\(provider.title) bakiyesi yetersiz."
        case 403: hint = "Bu anahtarın bu modele erişimi yok."
        case 404: hint = "Model adı bulunamadı; model listesinden yeniden seç."
        case 429: hint = "Hız ya da kota sınırı; biraz bekle ya da bakiyeyi kontrol et."
        case 500...599: hint = "\(provider.company) sunucusu şu an yanıt veremiyor; tekrar dene."
        default: hint = "\(provider.title) hatası (\(status))."
        }
        if provider.isGateway {
            if status == 400 || status == 422 { return "\(provider.title) isteği kabul etmedi. Model kimliğini, ekleri ve araç desteğini kontrol et." }
            return hint
        }
        return hint + " " + String(detail.prefix(260))
    }

    // Legacy clients can opt into the old text heuristic. A quote is not a provider signal.
    static func isRefusal(reported: Bool, text: String, providerOnly: Bool) -> Bool {
        reported || (!providerOnly && looksLikeRefusal(text))
    }

    /// Açık reddi metinden yakala (bazı sağlayıcılar ayrı durum kodu vermez).
    static func looksLikeRefusal(_ text: String) -> Bool {
        guard text.count < 600 else { return false }
        let t = text.prefix(400).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR")).lowercased()
        let markers = ["i can't help", "i cannot help", "i can't write", "i won't write", "i'm not able to",
                       "yardimci olamam", "bunu yazamam", "bu icerigi yazamam", "bu istegi yerine getiremem"]
        return markers.contains { t.contains($0) }
    }
}


/// Araç çağrısında muhakemenin kapatılması gereken OpenAI modelleri (çalışma süresince hatırlanır).
enum NoReasoningModels {
    private static let lock = NSLock()
    private static var models = Set<String>()
    static func contains(_ m: String) -> Bool { lock.lock(); defer { lock.unlock() }; return models.contains(m) }
    static func insert(_ m: String) { lock.lock(); defer { lock.unlock() }; models.insert(m) }
}
