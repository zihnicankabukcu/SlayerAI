import Foundation

/// Only advertise effort values confirmed for these model families.
enum AIReasoningPolicy {
    static func levels(provider: String, model: String) -> [String] {
        let m = model.lowercased()
        switch provider.lowercased() {
        case "openai":
            if m.contains("-chat") || m.contains("instant") { return [] }
            if m.hasPrefix("gpt-6.2-sol") || m.hasPrefix("gpt-6.2-astra") || m.hasPrefix("gpt-6.3-astra") || m.hasPrefix("gpt-6.1-sol") || m.hasPrefix("gpt-6-astra") {
                return ["low", "medium", "high", "xhigh", "max"]
            }
            if m.hasPrefix("gpt-6.2-terra") || m.hasPrefix("gpt-6.2-luna") || m.hasPrefix("gpt-6-sol") || m.hasPrefix("gpt-6-luna") {
                return ["none", "low", "medium", "high", "xhigh", "max"]
            }
            if m.hasPrefix("gpt-5.5-pro") { return ["medium", "high", "xhigh"] }
            if m.hasPrefix("gpt-5.5") { return ["none", "low", "medium", "high", "xhigh"] }
            if m.hasPrefix("gpt-5.4") || m.hasPrefix("gpt-5.2") || m.hasPrefix("gpt-5.1") {
                return ["low", "medium", "high"]
            }
            if m == "gpt-5" || m.hasPrefix("gpt-5-mini") || m.hasPrefix("gpt-5-nano") || m.hasPrefix("o3") || m.hasPrefix("o4-mini") {
                return ["low", "medium", "high"]
            }
        case "anthropic":
            if ["claude-opus-5", "claude-sonnet-5", "claude-fable-5", "claude-haiku-5-5"].contains(where: { m.hasPrefix($0) }) {
                return ["low", "medium", "high", "xhigh", "max"]
            }
            if m.hasPrefix("claude-opus-4-7") || m.hasPrefix("claude-opus-4-8") || m.hasPrefix("claude-sonnet-4-7") {
                return ["low", "medium", "high", "xhigh", "max"]
            }
            if m.hasPrefix("claude-opus-4-6") || m.hasPrefix("claude-sonnet-4-6") { return ["low", "medium", "high", "max"] }
            if m.hasPrefix("claude-opus-4-5") { return ["low", "medium", "high"] }
        case "gemini":
            if m.hasPrefix("gemini-3") || m.hasPrefix("gemini-2.5-pro") || m.hasPrefix("gemini-2.5-flash") {
                return ["low", "high"]
            }
        default: break
        }
        return []
    }
    static func selection(provider: String, model: String, stored: String?, legacy: String) -> String {
        let supported = levels(provider: provider, model: model)
        if let stored { return supported.contains(stored) ? stored : "auto" }
        return provider.lowercased() == "anthropic" && supported.contains(legacy) ? legacy : "auto"
    }
    static func title(_ value: String) -> String {
        switch value {
        case "none": return "Kapalı"
        case "low": return "Düşük"
        case "medium": return "Orta"
        case "high": return "Yüksek"
        case "xhigh": return "Çok yüksek"
        case "max": return "Maksimum"
        default: return "Otomatik"
        }
    }
    static func usesResponses(provider: String, model: String, effort: String?, hasTools: Bool) -> Bool {
        provider.lowercased() == "openai" && (effort != nil || (model.lowercased().hasPrefix("gpt-6") && hasTools))
    }
}
