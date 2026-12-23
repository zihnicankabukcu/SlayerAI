import Foundation
import Combine

/// Her uygulamanın kendi seçimleri (sağlayıcı, model, efor) — anahtarlar Keychain'de.
public struct AIEngineSettings: Codable, Equatable, Sendable {
    public var provider: AIProvider = .anthropic
    public var models: [String: String] = [:]          // sağlayıcı → ana model
    public var utilityModels: [String: String] = [:]   // sağlayıcı → yardımcı model ("" = ana modelle aynı)
    public var catalog: [String: [String]] = [:]       // sağlayıcı → son çekilen model listesi
    public var enabledGatewayTools: Set<String> = []
    public var effort = "medium" // legacy Claude preference
    public var modelEfforts: [String: String] = [:]

    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = (try? c.decode(AIProvider.self, forKey: .provider)) ?? .anthropic
        models = (try? c.decode([String: String].self, forKey: .models)) ?? [:]
        utilityModels = (try? c.decode([String: String].self, forKey: .utilityModels)) ?? [:]
        catalog = (try? c.decode([String: [String]].self, forKey: .catalog)) ?? [:]
        enabledGatewayTools = (try? c.decode(Set<String>.self, forKey: .enabledGatewayTools)) ?? []
        effort = (try? c.decode(String.self, forKey: .effort)) ?? "medium"
        modelEfforts = (try? c.decode([String: String].self, forKey: .modelEfforts)) ?? [:]
    }
}

public struct AIUsage: Codable, Equatable, Sendable {
    public var month: String = AIUsage.currentMonth
    public var requests = 0, input = 0, output = 0, cached = 0
    public static var currentMonth: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM"
        return f.string(from: Date())
    }
}

@MainActor public final class AIEngine: ObservableObject {
    @Published public var settings: AIEngineSettings { didSet { save() } }
    @Published public private(set) var usage: AIUsage
    @Published public private(set) var usageEvents: [AIUsageEvent]
    @Published public private(set) var keyState: [AIProvider: Bool] = [:]
    @Published public private(set) var status = ""
    @Published public private(set) var loadingModels = false

    public var monthlyAttempts: Int {
        let month = AIUsage.currentMonth
        let recorded = usage.month == month ? usage.requests : 0
        return max(recorded, UserDefaults.standard.integer(forKey: usageKey + ".attempts." + month))
    }
    private func reserveRequest() throws {
        try Task.checkCancellation()
        guard namespace == "assistant" else { return }
        let defaults = UserDefaults.standard
        let count = monthlyAttempts
        let limit = defaults.integer(forKey:"slayer.monthly.limit")
        if defaults.bool(forKey:"slayer.monthly.enabled"), count >= (limit > 0 ? limit : 1000) {
            throw AIError.message("Aylık model isteği sınırına ulaştın. Kullanım ekranından değiştirebilirsin.")
        }
        defaults.set(count + 1, forKey:usageKey + ".attempts." + AIUsage.currentMonth)
    }

    private let namespace: String
    private var settingsKey: String { "slayer.engine.\(namespace).v1" }
    private var usageKey: String { "slayer.engine.\(namespace).usage.v1" }

    private let providerOnlyRefusals: Bool

    public init(namespace: String, providerOnlyRefusals: Bool = false) {
        self.providerOnlyRefusals = providerOnlyRefusals
        self.namespace = namespace
        let d = UserDefaults.standard
        if let data = d.data(forKey: "slayer.engine.\(namespace).v1"),
           let s = try? JSONDecoder().decode(AIEngineSettings.self, from: data) { settings = s } else { settings = AIEngineSettings() }
        if let data = d.data(forKey: "slayer.engine.\(namespace).usage.v1"),
           let u = try? JSONDecoder().decode(AIUsage.self, from: data), u.month == AIUsage.currentMonth { usage = u } else { usage = AIUsage() }
        usageEvents = (d.data(forKey: "slayer.engine.\(namespace).usage.events.v1").flatMap { try? JSONDecoder().decode([AIUsageEvent].self, from: $0) }) ?? []
        refreshKeys()
    }

    // MARK: Durum

    public var provider: AIProvider { settings.provider }
    public var model: String {
        let m = settings.models[provider.rawValue] ?? provider.suggestedModel
        return m.isEmpty ? provider.suggestedModel : m
    }
    public var utilityModel: String {
        let u = settings.utilityModels[provider.rawValue] ?? provider.suggestedUtilityModel
        return u.isEmpty ? model : u
    }
    public func hasKey(_ p: AIProvider) -> Bool { keyState[p] ?? false }
    public var isReady: Bool { hasKey(provider) && !model.isEmpty }
    public var displayName: String { model.isEmpty ? provider.title : model }
    public var readinessHint: String {
        if !hasKey(provider) { return "\(provider.title) API anahtarı girilmemiş. Ayarlar › Yapay zekâ." }
        if model.isEmpty { return "\(provider.title) için model seçilmemiş. Ayarlar › Yapay zekâ." }
        return ""
    }

    private func effortKey(_ p: AIProvider, _ m: String) -> String { p.rawValue + ":" + m }
    public var toolsEnabled: Bool {
        get { !provider.isGateway || settings.enabledGatewayTools.contains(effortKey(provider, model)) }
        set {
            guard provider.isGateway, !model.isEmpty else { return }
            let key = effortKey(provider, model)
            if newValue { settings.enabledGatewayTools.insert(key) }
            else { settings.enabledGatewayTools.remove(key) }
        }
    }
    public var reasoningLevels: [String] { AIReasoningPolicy.levels(provider: provider.rawValue, model: model) }
    public var reasoningSelection: String {
        AIReasoningPolicy.selection(provider: provider.rawValue, model: model,
            stored: settings.modelEfforts[effortKey(provider, model)], legacy: settings.effort)
    }
    public func setReasoningEffort(_ value: String) {
        guard value == "auto" || reasoningLevels.contains(value) else { return }
        settings.modelEfforts[effortKey(provider, model)] = value
    }
    public static func effortTitle(_ value: String) -> String { AIReasoningPolicy.title(value) }
    private func requestEffort(_ p: AIProvider, _ m: String, utility: Bool = false) -> String? {
        let levels = AIReasoningPolicy.levels(provider: p.rawValue, model: m)
        if utility { return levels.contains("low") ? "low" : nil }
        let selected = AIReasoningPolicy.selection(provider: p.rawValue, model: m,
            stored: settings.modelEfforts[effortKey(p, m)], legacy: settings.effort)
        return selected == "auto" ? nil : selected
    }

    public func setModel(_ m: String) { settings.models[provider.rawValue] = m }
    public func setUtilityModel(_ m: String) { settings.utilityModels[provider.rawValue] = m }
    public func catalog(for p: AIProvider) -> [String] { settings.catalog[p.rawValue] ?? [] }

    @discardableResult public func setKey(_ value: String, for p: AIProvider) -> Bool {
        guard AIKeychain.save(value, for: p) else {
            status = "Anahtarlık güncellenemedi. Kaydı kontrol et."
            return false
        }
        refreshKeys()
        guard value.isEmpty ? !hasKey(p) : AIKeychain.load(p) == value.trimmingCharacters(in: .whitespacesAndNewlines) else {
            status = "Anahtarın son durumu doğrulanamadı."
            return false
        }
        status = hasKey(p) ? "\(p.title) anahtarı kaydedildi." : "\(p.title) anahtarı silindi."
        if hasKey(p) { Task { await fetchModels(for: p) } }
        return true
    }

    private func refreshKeys() {
        var s: [AIProvider: Bool] = [:]
        for p in AIProvider.allCases { s[p] = !AIKeychain.load(p).isEmpty }
        keyState = s
    }

    private func save() {
        if let data = try? JSONEncoder().encode(settings) { UserDefaults.standard.set(data, forKey: settingsKey) }
    }

    public func resetUsage() {
        usage = AIUsage()
        if let data = try? JSONEncoder().encode(usage) { UserDefaults.standard.set(data, forKey: usageKey) }
    }

    private func record(_ d: AIUsageDelta, provider: AIProvider, model: String, utility: Bool = false) {
        let event = AIUsageEvent(delta: d, provider: provider, model: model, utility: utility, scope: AIUsageScope.current)
        usageEvents.append(event)
        if usageEvents.count > 10_000 { usageEvents.removeFirst(usageEvents.count - 10_000) }
        if let data = try? JSONEncoder().encode(usageEvents) { UserDefaults.standard.set(data, forKey: "slayer.engine.\(namespace).usage.events.v1") }
        var u = usage.month == AIUsage.currentMonth ? usage : AIUsage()
        u.requests += 1; u.input += event.input; u.output += event.output; u.cached += event.cacheRead
        usage = u
        if let data = try? JSONEncoder().encode(u) { UserDefaults.standard.set(data, forKey: usageKey) }
    }

    // MARK: Model listesi

    /// Anahtarı olan ama listesi hiç çekilmemiş sağlayıcılar için açılışta bir kez listeyi çeker.
    public func refreshCatalogsIfNeeded() async {
        for p in AIProvider.allCases where hasKey(p) && catalog(for: p).isEmpty {
            await fetchModels(for: p)
        }
    }

    public func fetchModels(for p: AIProvider? = nil) async {
        let p = p ?? provider
        let key = AIKeychain.load(p)
        guard !key.isEmpty else { status = "\(p.title) anahtarı yok."; return }
        loadingModels = true
        defer { loadingModels = false }
        do {
            let list = try await AIModelCatalog.fetch(p, key: key)
            guard AIKeychain.load(p) == key else { return }
            settings.catalog[p.rawValue] = list
            // Henüz model seçilmediyse mantıklı bir varsayılan seç.
            let current = settings.models[p.rawValue] ?? ""
            if current.isEmpty || !list.contains(current) {
                if let pick = AIModelCatalog.preferred(p, in: list) { settings.models[p.rawValue] = pick }
            }
            if (settings.utilityModels[p.rawValue] ?? "").isEmpty, let cheap = AIModelCatalog.preferredUtility(p, in: list) {
                settings.utilityModels[p.rawValue] = cheap
            }
            status = "\(p.title): \(list.count) model bulundu."
        } catch {
            status = error.localizedDescription
        }
    }

    // MARK: Üretim

    /// Akışlı üretim. `utility` küçük işler (çıkarım, özet) için yardımcı modeli ve düşük eforu kullanır.
    /// A separate text-only call. Never mutate the active provider, tools or chat history.
    public func independentReply(provider target: AIProvider, model name: String,
                                 system: String, prompt: String) async throws -> String {
        guard !name.isEmpty, !prompt.isEmpty, prompt.utf8.count <= 96_000 else {
            throw AIError.message("Karşılaştırma girdisi geçersiz veya çok büyük.")
        }
        let key = AIKeychain.load(target)
        guard !key.isEmpty else { throw AIError.message("Bu sağlayıcının API anahtarı eksik.") }
        let client = AIClient(provider: target,key: key)
        let options = AIClient.Options(model:name,maxTokens:4000,effort:requestEffort(target,name))
        try reserveRequest()
        let result = try await client.stream(system:system,messages:[.user(prompt)],options:options,
                                             onText:{ _ in },shouldStop:{ _ in false })
        record(result.usage,provider:target,model:name)
        try Task.checkCancellation()
        let answer = AITextTools.clean(result.text).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !answer.isEmpty, result.calls.isEmpty, !result.refused else {
            throw AIError.message("Model kullanılabilir bir metin yanıtı döndürmedi.")
        }
        return answer
    }

    public func stream(system: String, messages: [AIMessage], maxTokens: Int = 1200, utility: Bool = false,
                       onText: @escaping (String) -> Void = { _ in }, stopWhen: ((String) -> Bool)? = nil) async throws -> String {
        guard isReady else { throw AIError.message(readinessHint) }
        let p = provider
        let client = AIClient(provider: p, key: AIKeychain.load(p))
        let chosen = utility ? utilityModel : model
        // Düşünme token'ları da sınıra sayılır; geniş tutulur (yalnızca kullanılan ödenir).
        let limit = utility ? max(maxTokens, 3000) : max(maxTokens * 4, 8000)
        let options = AIClient.Options(model: chosen, maxTokens: limit, effort: requestEffort(p, chosen, utility: utility))
        status = "\(chosen) yazıyor…"
        do {
            try reserveRequest()
            let r = try await client.stream(system: system, messages: messages, options: options,
                                            onText: { onText(AITextTools.clean($0)) },
                                            shouldStop: { stopWhen?(AITextTools.clean($0)) ?? false })
            record(r.usage, provider: p, model: chosen, utility: utility)
            let text = AITextTools.clean(r.text).trimmingCharacters(in: .whitespacesAndNewlines)
            if AIClient.isRefusal(reported: r.refused, text: text, providerOnly: providerOnlyRefusals) { status = "Reddedildi."; throw AIError.refusal }
            guard !text.isEmpty else { throw AIError.message("\(chosen) boş yanıt döndürdü.") }
            status = "\(chosen) · hazır"
            return text
        } catch let e as URLError where e.code == .cancelled {
            status = "Durduruldu."
            throw CancellationError()
        } catch let e as URLError {
            status = "Bağlantı hatası."
            throw AIError.message("Bağlantı hatası: \(e.localizedDescription)")
        }
    }

    /// Araç kullanabilen üretim döngüsü: model araç isterse `run` ile çalıştırılır, sonuç modele geri verilir.
    /// Dönen metin, tüm adımlarda yazılan metinlerin birleşimidir. `onTool` çağrı başlarken (sonuç nil) ve biterken çağrılır.
    public func agent(system: String, messages: [AIMessage], tools: [AITool], maxTokens: Int = 2000, maxSteps: Int = 8, exactOutputLimit: Bool = false,
                      run: @escaping (AIToolCall) async -> String,
                      onText: @escaping (String) -> Void = { _ in },
                      onTool: @escaping (AIToolCall, String?) -> Void = { _, _ in }) async throws -> String {
        guard isReady else { throw AIError.message(readinessHint) }
        let p = provider
        let client = AIClient(provider: p, key: AIKeychain.load(p))
        let chosen = model
        let effort = requestEffort(p, chosen)
        let limit = exactOutputLimit ? max(1, maxTokens) : max(maxTokens * 4, 8000)
        let allowedTools = toolsEnabled ? tools : []
        let steps = max(1, maxSteps)
        var convo = messages
        var combined = ""
        var usedTools = false
        status = "\(chosen) yazıyor…"
        do {
            for step in 0..<steps {
                let finalStep = step == steps - 1
                let options = AIClient.Options(model: chosen, maxTokens: limit,
                                               effort: effort,
                                               tools: allowedTools, noTools: finalStep)
                let base = combined
                guard namespace != "assistant" || (provider == p && model == chosen) else {
                    throw AIError.message("Sağlayıcı veya model değişti. Sonraki adım gönderilmedi.")
                }
                try reserveRequest()
                let r = try await client.stream(system: system, messages: convo, options: options,
                                                onText: { partial in
                                                    let t = AITextTools.clean(partial)
                                                    onText(base.isEmpty ? t : (t.isEmpty ? base : base + "\n\n" + t))
                                                },
                                                shouldStop: { _ in false })
                record(r.usage, provider: p, model: chosen)
                if r.refused { status = "Reddedildi."; throw AIError.refusal }
                let text = AITextTools.clean(r.text).trimmingCharacters(in: .whitespacesAndNewlines)
                let calls = finalStep ? [] : r.toolCalls
                if !text.isEmpty { combined = combined.isEmpty ? text : combined + "\n\n" + text }
                if calls.isEmpty { break }
                guard calls.allSatisfy({ call in allowedTools.contains { $0.name == call.name } }) else {
                    throw AIError.message("Model etkin olmayan bir araç istedi.")
                }

                var parts: [AIPart] = r.thinkingBlocks.map { .thinking(json: $0) }
                if !text.isEmpty { parts.append(.text(text)) }
                parts += calls.map { .toolUse(id: $0.id, name: $0.name, input: $0.input, extra: $0.extra) }
                convo.append(AIMessage(role: .assistant, parts: parts))

                var results: [AIPart] = []
                for call in calls {
                    try Task.checkCancellation()
                    usedTools = true
                    status = "\(call.name) çalışıyor…"
                    onTool(call, nil)
                    let out = await run(call)
                    onTool(call, out)
                    results.append(.toolResult(id: call.id, name: call.name, content: out))
                }
                convo.append(AIMessage(role: .user, parts: results))
                status = "\(chosen) yazıyor…"
            }
        } catch let e as URLError where e.code == .cancelled {
            status = "Durduruldu."
            throw CancellationError()
        } catch let e as URLError {
            status = "Bağlantı hatası."
            throw AIError.message("Bağlantı hatası: \(e.localizedDescription)")
        }
        if combined.isEmpty { throw AIError.message("\(chosen) boş yanıt döndürdü.") }
        if !usedTools && AIClient.isRefusal(reported: false, text: combined, providerOnly: providerOnlyRefusals) { status = "Reddedildi."; throw AIError.refusal }
        status = "\(chosen) · hazır"
        return combined
    }

    public func respond(system: String, prompt: String, maxTokens: Int = 1200, utility: Bool = false) async throws -> String {
        try await stream(system: system, messages: [.user(prompt)], maxTokens: maxTokens, utility: utility)
    }

    public func testConnection() async -> String {
        do {
            let t = try await respond(system: "Sadece istenen kısa cevabı ver.", prompt: "Yalnızca şunu yaz: Bağlantı tamam.", maxTokens: 50)
            return "✓ \(model): \(t)"
        } catch {
            return "✗ " + error.localizedDescription
        }
    }
}

public enum AITextTools {
    /// <think>…</think> bloklarını ve kapanmamış düşünme kuyruğunu gizler.
    public static func clean(_ raw: String) -> String {
        var s = raw
        while let open = s.range(of: "<think>") {
            if let close = s.range(of: "</think>", range: open.upperBound..<s.endIndex) {
                s.removeSubrange(open.lowerBound..<close.upperBound)
            } else {
                s.removeSubrange(open.lowerBound..<s.endIndex)
            }
        }
        return s.replacingOccurrences(of: "</think>", with: "")
    }
}

extension AIEngine {
    public static let pictureModel = "gpt-image-2"

    public func picture(prompt: String, quality: String, size: String, jpegInputs: [Data]) async throws -> Data {
        let key = AIKeychain.load(.openai)
        guard !key.isEmpty else { throw PictureFailure("Bu cihazda OpenAI anahtarını ayarla.") }
        return try await Self.requestPicture(key: key, prompt: prompt, quality: quality, size: size, jpegInputs: jpegInputs)
    }

    private struct PictureFailure: LocalizedError {
        let detail: String
        init(_ detail: String) { self.detail = detail }
        var errorDescription: String? { detail }
    }

    nonisolated private static func requestPicture(key: String, prompt: String, quality: String, size: String, jpegInputs: [Data]) async throws -> Data {
        let endpoint = jpegInputs.isEmpty ? "generations" : "edits"
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/images/" + endpoint)!, timeoutInterval: 420)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        let fields = ["model": "gpt-image-2", "prompt": prompt, "quality": quality, "size": size, "output_format": "png"]
        if jpegInputs.isEmpty {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        } else {
            let boundary = UUID().uuidString
            request.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
            var body = Data()
            func add(_ s: String) { body.append(Data(s.utf8)) }
            for (name, value) in fields {
                add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
            }
            for (i, bytes) in jpegInputs.enumerated() {
                add("--\(boundary)\r\nContent-Disposition: form-data; name=\"image[]\"; filename=\"ref\(i).jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
                body.append(bytes)
                add("\r\n")
            }
            add("--\(boundary)--\r\n")
            request.httpBody = body
        }
        try Task.checkCancellation()
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard code == 200 else {
            let reason = (json?["error"] as? [String: Any])?["code"] as? String ?? ""
            let message: String
            switch reason {
            case "insufficient_quota", "billing_hard_limit_reached": message = "API kredisi veya harcama sınırı doldu."
            case "moderation_blocked", "content_policy_violation": message = "Görsel isteği içerik kontrolünde reddedildi."
            default:
                switch code {
                case 401, 403: message = "OpenAI anahtarını ve görsel modeli erişimini kontrol et."
                case 429: message = "İstek veya kota sınırı. API kullanımını kontrol et."
                default: message = "Görsel alınamadı."
                }
            }
            throw PictureFailure("OpenAI HTTP \(code) · " + message)
        }
        guard let rows = json?["data"] as? [[String: Any]], let value = rows.first?["b64_json"] as? String,
              let png = Data(base64Encoded: value), png.starts(with: [137,80,78,71,13,10,26,10]) else {
            throw PictureFailure("PNG yanıtı doğrulanamadı. Ücret oluşmuş olabilir.")
        }
        return png
    }
}
