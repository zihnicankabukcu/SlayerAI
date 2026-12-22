import Foundation

/// Sağlayıcıdan güncel sohbet modeli listesini çeker; böylece yeni çıkan modeller uygulama güncellemesi beklemeden seçilebilir.
enum AIModelCatalog {
    static func fetch(_ p: AIProvider, key: String) async throws -> [String] {
        var req: URLRequest
        switch p {
        case .anthropic:
            req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .openai, .oneAI, .inferway, .malibu:
            req = URLRequest(url: p.modelsURL)
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        case .gemini:
            req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200")!)
            req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        }
        req.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: req, delegate: p.isGateway ? GatewayRedirectPolicy.shared : nil)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw AIError.message(AIClient.describe(provider: p, status: status, body: String(decoding: data, as: UTF8.self)))
        }
        return try decode(p, data: data)
    }

    static func decode(_ p: AIProvider, data: Data) throws -> [String] {
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }

        switch p {
        case .anthropic:
            // API en yeniden eskiye sıralı döndürür.
            return (o["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        case .oneAI, .inferway, .malibu:
            let ids = (o["data"] as? [[String: Any]] ?? []).compactMap { row -> String? in
                guard let id = (row["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !id.isEmpty else { return nil }
                if let outputs = row["output_modalities"] as? [String], !outputs.contains("text") { return nil }
                return id
            }
            return Set(ids).sorted()
        case .openai:
            let skip = ["audio", "realtime", "tts", "transcribe", "image", "embedding", "moderation", "dall-e",
                        "whisper", "instruct", "search", "davinci", "babbage", "codex", "computer-use", "deep-research"]
            let rows = (o["data"] as? [[String: Any]] ?? []).compactMap { r -> (String, Int)? in
                guard let id = r["id"] as? String else { return nil }
                let l = id.lowercased()
                guard l.hasPrefix("gpt") || l.hasPrefix("o") || l.hasPrefix("chatgpt") else { return nil }
                guard !skip.contains(where: { l.contains($0) }) else { return nil }
                return (id, r["created"] as? Int ?? 0)
            }
            return rows.sorted { $0.1 > $1.1 }.map(\.0)
        case .gemini:
            let skip = ["embedding", "aqa", "imagen", "tts", "image", "live", "native-audio", "learnlm", "gemma", "veo", "robotics"]
            let ids = (o["models"] as? [[String: Any]] ?? []).compactMap { m -> String? in
                guard let name = m["name"] as? String else { return nil }
                let methods = m["supportedGenerationMethods"] as? [String] ?? []
                guard methods.contains("generateContent") else { return nil }
                let id = name.hasPrefix("models/") ? String(name.dropFirst(7)) : name
                let l = id.lowercased()
                guard l.hasPrefix("gemini"), !skip.contains(where: { l.contains($0) }) else { return nil }
                return id
            }
            return Array(Set(ids)).sorted(by: >)
        }
    }

    /// Ana anlatıcı/asistan için akıllı bir varsayılan.
    static func preferred(_ p: AIProvider, in list: [String]) -> String? {
        switch p {
        case .oneAI, .inferway, .malibu: return nil
        case .anthropic:
            return list.first { $0.contains("sonnet") } ?? list.first
        case .openai:
            return list.first { $0.hasPrefix("gpt-") && !$0.contains("mini") && !$0.contains("nano") && !$0.contains("preview") }
                ?? list.first
        case .gemini:
            return list.first { $0.contains("pro") && !$0.contains("preview") && !$0.contains("exp") }
                ?? list.first { $0.contains("pro") } ?? list.first
        }
    }

    /// Seçenek çıkarma, özet gibi küçük işler için ucuz model.
    static func preferredUtility(_ p: AIProvider, in list: [String]) -> String? {
        switch p {
        case .oneAI, .inferway, .malibu: return nil
        case .anthropic: return list.first { $0.contains("haiku") }
        case .openai: return list.first { $0.hasPrefix("gpt-") && $0.contains("mini") && !$0.contains("preview") }
        case .gemini: return list.first { $0.contains("flash") && !$0.contains("preview") && !$0.contains("exp") } ?? list.first { $0.contains("flash") }
        }
    }
}
