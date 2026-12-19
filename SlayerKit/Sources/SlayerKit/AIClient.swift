import Foundation

public enum AIRole: String, Codable, Sendable { case user, assistant }

/// Mesaj parçası: metin, görsel ya da PDF. Görsel/PDF her sağlayıcının kendi biçimine çevrilir.
public enum AIPart: Sendable {
    case text(String)
    case image(Data, mime: String)
    case pdf(Data, name: String)
}

public struct AIMessage: Sendable {
    public var role: AIRole
    public var parts: [AIPart]
    public init(role: AIRole, parts: [AIPart]) { self.role = role; self.parts = parts }
    public init(role: AIRole, text: String) { self.role = role; self.parts = [.text(text)] }
    public static func user(_ text: String) -> AIMessage { AIMessage(role: .user, text: text) }
    public static func assistant(_ text: String) -> AIMessage { AIMessage(role: .assistant, text: text) }
}

public struct AIUsageDelta: Sendable {
    public var input = 0, output = 0, cached = 0
}

/// Tek bir akışlı istek. Sağlayıcıya göre Anthropic Messages ya da OpenAI Chat Completions biçimi.
struct AIClient {
    var provider: AIProvider
    var key: String

    struct Result {
        var text = ""
        var usage = AIUsageDelta()
        var stopReason: String?
        var refused = false
        var error: String?
    }

    struct Options {
        var model: String
        var maxTokens: Int
        var effort: String?       // yalnız Claude: low / medium / high
    }

    func stream(system: String, messages: [AIMessage], options: Options,
                onText: (String) -> Void, shouldStop: (String) -> Bool) async throws -> Result {
        guard !key.isEmpty else { throw AIError.message("\(provider.title) API anahtarı girilmemiş (Ayarlar › Yapay zekâ).") }
        guard !options.model.isEmpty else { throw AIError.message("\(provider.title) için model seçilmemiş (Ayarlar › Yapay zekâ).") }

        // Sağlayıcı bir parametreyi reddederse o parametre düşürülüp tekrar denenir.
        var flags = RequestFlags(provider: provider, effort: options.effort)
        var bytes: URLSession.AsyncBytes
        var attempt = 0
        while true {
            attempt += 1
            let request = try makeRequest(system: system, messages: messages, options: options, flags: flags)
            let (b, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw AIError.message("Sunucudan geçersiz yanıt.") }
            if (200..<300).contains(http.statusCode) { bytes = b; break }
            var body = ""
            for try await line in b.lines { body += line; if body.count > 3000 { break } }
            if http.statusCode == 400, attempt < 4, flags.relax(for: body.lowercased()) { continue }
            throw AIError.message(Self.describe(provider: provider, status: http.statusCode, body: body))
        }

        var result = Result()
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if provider == .anthropic { Self.parseAnthropic(obj, into: &result) } else { Self.parseOpenAI(obj, into: &result) }
            onText(result.text)
            if shouldStop(result.text) { break }
        }
        if let e = result.error, result.text.isEmpty { throw AIError.message("\(provider.title) hatası: " + e) }
        if result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && result.stopReason == "max_tokens" {
            throw AIError.message("Model cevap yazmadan önce düşünme bütçesini bitirdi. Düşünme eforunu düşür ya da tekrar dene.")
        }
        return result
    }

    // MARK: İstek

    struct RequestFlags {
        var temperature = false          // hiçbir sağlayıcıya varsayılan olarak gönderilmez
        var effort: String?
        var includeUsage: Bool
        var completionTokensKey: String  // "max_tokens" ya da "max_completion_tokens"

        init(provider: AIProvider, effort: String?) {
            self.effort = provider == .anthropic ? effort : nil
            includeUsage = provider != .anthropic
            completionTokensKey = provider == .openai ? "max_completion_tokens" : "max_tokens"
        }

        /// Hata metnine bakarak sorunlu parametreyi gevşetir; değişiklik yapıldıysa true.
        mutating func relax(for body: String) -> Bool {
            if effort != nil && (body.contains("effort") || body.contains("output_config")) { effort = nil; return true }
            if includeUsage && body.contains("stream_options") { includeUsage = false; return true }
            if completionTokensKey == "max_tokens" && body.contains("max_completion_tokens") { completionTokensKey = "max_completion_tokens"; return true }
            if completionTokensKey == "max_completion_tokens" && body.contains("max_completion_tokens") && body.contains("unsupported") { completionTokensKey = "max_tokens"; return true }
            return false
        }
    }

    private func makeRequest(system: String, messages: [AIMessage], options: Options, flags: RequestFlags) throws -> URLRequest {
        var req = URLRequest(url: provider.chatURL, timeoutInterval: 240)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["model": options.model, "stream": true]
        switch provider {
        case .anthropic:
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body["max_tokens"] = options.maxTokens
            // Sabit sistem metni önbelleğe alınır: her istekte tekrar gönderilen kurallar ucuzlar.
            body["system"] = [["type": "text", "text": system, "cache_control": ["type": "ephemeral"]]]
            body["messages"] = messages.map(Self.anthropicMessage)
            if let effort = flags.effort { body["output_config"] = ["effort": effort] }
        case .openai, .gemini:
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            body[flags.completionTokensKey] = options.maxTokens
            body["messages"] = [["role": "system", "content": system]] + messages.map(Self.openAIMessage)
            if flags.includeUsage { body["stream_options"] = ["include_usage": true] }
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    static func anthropicMessage(_ m: AIMessage) -> [String: Any] {
        let content: [[String: Any]] = m.parts.map { part in
            switch part {
            case .text(let t): return ["type": "text", "text": t]
            case .image(let d, let mime):
                return ["type": "image", "source": ["type": "base64", "media_type": mime, "data": d.base64EncodedString()]]
            case .pdf(let d, _):
                return ["type": "document", "source": ["type": "base64", "media_type": "application/pdf", "data": d.base64EncodedString()]]
            }
        }
        return ["role": m.role.rawValue, "content": content]
    }

    static func openAIMessage(_ m: AIMessage) -> [String: Any] {
        // Yalnız metin içeren mesaj düz metin olarak gider (en geniş uyumluluk).
        if m.parts.count == 1, case .text(let t) = m.parts[0] { return ["role": m.role.rawValue, "content": t] }
        let content: [[String: Any]] = m.parts.map { part in
            switch part {
            case .text(let t): return ["type": "text", "text": t]
            case .image(let d, let mime):
                return ["type": "image_url", "image_url": ["url": "data:\(mime);base64,\(d.base64EncodedString())"]]
            case .pdf(let d, let name):
                return ["type": "file", "file": ["filename": name, "file_data": "data:application/pdf;base64,\(d.base64EncodedString())"]]
            }
        }
        return ["role": m.role.rawValue, "content": content]
    }

    // MARK: Akış ayrıştırma

    static func parseAnthropic(_ o: [String: Any], into r: inout Result) {
        switch o["type"] as? String {
        case "message_start":
            if let u = (o["message"] as? [String: Any])?["usage"] as? [String: Any] {
                r.usage.input += (u["input_tokens"] as? Int ?? 0) + (u["cache_creation_input_tokens"] as? Int ?? 0)
                r.usage.cached += u["cache_read_input_tokens"] as? Int ?? 0
            }
        case "content_block_delta":
            if let d = o["delta"] as? [String: Any], d["type"] as? String == "text_delta", let t = d["text"] as? String { r.text += t }
        case "message_delta":
            if let u = o["usage"] as? [String: Any] { r.usage.output = u["output_tokens"] as? Int ?? r.usage.output }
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
            if let d = first["delta"] as? [String: Any], let t = d["content"] as? String { r.text += t }
            if let reason = first["finish_reason"] as? String {
                r.stopReason = reason == "length" ? "max_tokens" : reason
                if reason == "content_filter" { r.refused = true }
            }
        }
        if let u = o["usage"] as? [String: Any] {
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
        return hint + " " + String(detail.prefix(260))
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
