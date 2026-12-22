import Foundation

/// Pure storage decisions. No provider calls, tool execution or mutation on conflicts.
enum ReplyCommit: Equatable {
    case append, replace, alreadySaved, conflict

    static func plan(messages: [ChatMessage], expected: ChatMessage, replacing: UUID?, response: ChatMessage) -> Self {
        if let existing = messages.first(where: { $0.id == response.id }) {
            return existing == response ? .alreadySaved : .conflict
        }
        guard messages.last == expected else { return .conflict }
        if let replacing {
            guard expected.role == "AI", expected.id == replacing,
                  messages.dropLast().last?.role == "USER" else { return .conflict }
            return .replace
        }
        return expected.role == "USER" ? .append : .conflict
    }
}
