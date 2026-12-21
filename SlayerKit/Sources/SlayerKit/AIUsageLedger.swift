import Foundation

public struct AIUsageScope: Sendable {
    public let chatID: UUID
    public let projectID: UUID?
    public let messageID: UUID?
    public init(chatID: UUID, projectID: UUID?, messageID: UUID?) {
        self.chatID = chatID; self.projectID = projectID; self.messageID = messageID
    }
    @TaskLocal public static var current: AIUsageScope?
}

public struct AIUsageEvent: Codable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let provider: AIProvider
    public let model: String
    public let utility: Bool
    public let chatID: UUID?
    public let projectID: UUID?
    public let messageID: UUID?
    public let input: Int
    public let output: Int
    public let cacheRead: Int
    public let cacheWrite: Int
    public let inputReported: Bool
    public let outputReported: Bool

    public init(delta: AIUsageDelta, provider: AIProvider, model: String, utility: Bool = false, scope: AIUsageScope? = nil) {
        id = UUID(); date = Date(); self.provider = provider; self.model = model; self.utility = utility
        chatID = scope?.chatID; projectID = scope?.projectID; messageID = scope?.messageID
        // Anthropic's existing parser includes cache creation but not cache reads in input.
        input = max(0, delta.input) + (provider == .anthropic ? max(0, delta.cached) : 0)
        output = max(0, delta.output); cacheRead = max(0, delta.cached); cacheWrite = max(0, delta.cacheWrite)
        inputReported = delta.inputReported; outputReported = delta.outputReported
    }

    public static func report(_ rows: [AIUsageEvent]) -> String {
        let input = rows.reduce(0) { $0 + $1.input }
        let output = rows.reduce(0) { $0 + $1.output }
        let cache = rows.reduce(0) { $0 + $1.cacheRead }
        let write = rows.reduce(0) { $0 + $1.cacheWrite }
        let incomplete = rows.filter { !$0.inputReported || !$0.outputReported }.count
        return "\(rows.count) API yanıtı · girdi \(input) · çıktı \(output) · toplam \(input + output) · önbellek okuma \(cache) · önbellek yazma \(write) · eksik kullanım verisi \(incomplete)"
    }
}
