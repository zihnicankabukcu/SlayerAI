import Foundation
import Security

/// Desteklenen bulut sağlayıcıları. Gemini, Google'ın OpenAI uyumlu uç noktası üzerinden konuşulur.
public enum AIProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case anthropic, openai, gemini, oneAI, inferway, malibu

    public var isGateway: Bool { self == .oneAI || self == .inferway || self == .malibu }

    public static let inferwayQwen = "qwen/qwen4-35b-a3b-uncensored"

    var modelsURL: URL {
        chatURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("models")
    }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .anthropic: return "Claude"
        case .openai: return "ChatGPT"
        case .gemini: return "Gemini"
        case .oneAI: return "One AI API Key"
        case .inferway: return "Inferway"
        case .malibu: return "Malibu"
        }
    }

    public var company: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .openai: return "OpenAI"
        case .gemini: return "Google"
        case .oneAI: return "One AI API Key"
        case .inferway: return "Inferway"
        case .malibu: return "Malibu"
        }
    }

    /// Model listesi alınamazsa önerilecek başlangıç modeli (boş = listeden seç).
    public var suggestedModel: String {
        switch self {
        case .anthropic: return "claude-sonnet-5-5"
        case .openai, .gemini, .oneAI, .inferway, .malibu: return ""
        }
    }

    public var suggestedUtilityModel: String {
        switch self {
        case .anthropic: return "claude-haiku-5-5"
        case .openai, .gemini, .oneAI, .inferway, .malibu: return ""
        }
    }

    /// Anahtarın alınacağı sayfa.
    public var keyPage: URL {
        switch self {
        case .anthropic: return URL(string: "https://platform.claude.com/settings/keys")!
        case .openai: return URL(string: "https://platform.openai.com/api-keys")!
        case .gemini: return URL(string: "https://aistudio.google.com/apikey")!
        case .oneAI: return URL(string: "https://oneaiapikey.com/docs")!
        case .inferway: return URL(string: "https://inferway.ai/docs")!
        case .malibu: return URL(string: "https://malibu.tech/docs/getting-started/introduction")!
        }
    }

    var chatURL: URL {
        switch self {
        case .anthropic: return URL(string: "https://api.anthropic.com/v1/messages")!
        case .openai: return URL(string: "https://api.openai.com/v1/chat/completions")!
        case .gemini: return URL(string: "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions")!
        case .oneAI: return URL(string: "https://api.oneaiapikey.com/v1/chat/completions")!
        case .inferway: return URL(string: "https://api.inferway.ai/v1/chat/completions")!
        case .malibu: return URL(string: "https://api.malibu.tech/v1/chat/completions")!
        }
    }

    var keychainAccount: String { "api-key-" + rawValue }
}

public enum AIKeychain {
    // SLAYER AI'nin önceki sürümüyle aynı servis adı: kayıtlı Claude anahtarı korunur.
    private static let service = "com.slayerai.cloud"

    @discardableResult public static func save(_ value: String, for provider: AIProvider) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: provider.keychainAccount]
        if value.isEmpty {
            let status = SecItemDelete(base as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let update = [kSecValueData as String: Data(trimmed.utf8)]
        let status = SecItemUpdate(base as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    public static func load(_ provider: AIProvider) -> String {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: provider.keychainAccount,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
}

public enum AIError: LocalizedError {
    case message(String)
    case refusal
    public var errorDescription: String? {
        switch self {
        case .message(let m): return m
        case .refusal: return "Model bu isteği yazmayı reddetti."
        }
    }
}

/// Never forward gateway credentials or messages through an HTTP redirect.
final class GatewayRedirectPolicy: NSObject, URLSessionTaskDelegate {
    static let shared = GatewayRedirectPolicy()
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
