import Foundation

// Standalone fixture types. Compile only with ContextCore, RelevanceSearch
// and ConversationContext. The secret sentinel tests filter placement.
struct ChatMessage: Equatable {
    var id = UUID()
    var role = "USER"
    var text: String
    var date: Date? = Date(timeIntervalSince1970: 100)
}
struct Conversation {
    var id = UUID()
    var title = "Sohbet"
    var projectID: UUID?
    var personalContext: Bool?
    var messages: [ChatMessage] = []
    var updatedAt = Date()
}
enum MemoryStore {
    static func containsSecret(_ value: String) -> Bool { value.contains("SECRET_MARKER") }
}

@main struct ConversationRecallFixtures {
    static func main() async {
        let question = ChatMessage(text: "aynı soru")
        let duplicate = ChatMessage(text: "aynı soru")
        let previous = ChatMessage(role: "AI", text: "önceki yanıt")
        let reply = ChatMessage(role: "AI", text: "yeni yanıt")
        func plan(_ messages: [ChatMessage], _ expected: ChatMessage, _ replacing: UUID? = nil) -> ReplyCommit {
            ReplyCommit.plan(messages: messages, expected: expected, replacing: replacing, response: reply)
        }
        precondition(plan([question], question) == .append)
        precondition(plan([duplicate], question) == .conflict)
        precondition(plan([question, previous], previous, previous.id) == .replace)
        precondition(plan([question, previous], previous, UUID()) == .conflict)
        precondition(plan([question, previous, duplicate], previous, previous.id) == .conflict)
        precondition(plan([question, reply], question) == .alreadySaved)
        precondition(plan([], question) == .conflict)
        print("Reply commit fixtures passed")
        let project = UUID()
        let filler = String(repeating: "deneme 👨‍👩‍👧‍👦 ", count: 2400)
        let marker = "G02035 lor peyniri"
        let long = filler + marker + filler
        let terms = RelevanceSearch.tokens("G02035 peynir")
        let hit = RelevanceSearch.passage(long, terms: terms, limit: 800)
        precondition(hit.contains(marker) && hit.count <= 800)
        let boundary = String(repeating: " ", count: 790) + marker + filler
        precondition(RelevanceSearch.passage(boundary, terms: terms, limit: 800).contains(marker))
        precondition(RelevanceSearch.passage("kısa", terms: terms, limit: 0).isEmpty)
        let old = ChatMessage(text: "G02035 eski", date: Date(timeIntervalSince1970: 1))
        let new = ChatMessage(text: "G02035 güncel")
        let ask = ChatMessage(text: "G02035")
        var current = Conversation(projectID: project, messages: [old, new, ask])
        let local = await ConversationContext.archive(current, excludingRecent: 1)
        precondition(local.range(of: new.text)!.lowerBound < local.range(of: old.text)!.lowerBound)
        precondition(!local.contains(ask.id.uuidString))
        precondition(local.components(separatedBy: new.id.uuidString).count == 2)
        let tiny = await ConversationContext.archive(current, excludingRecent: 1, budget: 5)
        precondition(tiny.isEmpty)
        let distant = ChatMessage(text: long)
        let unrelated = (0..<18).map { ChatMessage(text: "deneme \($0)") }
        current.messages = unrelated + [distant] + unrelated + [ask]
        let deep = await ConversationContext.archive(current, excludingRecent: 1)
        precondition(deep.contains(marker))
        let source = Conversation(title: "SECRET_MARKER", projectID: project, messages: [
            old, new, distant, ChatMessage(role: "AI", text: "G02035 asistanTahmini"),
            ChatMessage(text: long + " SECRET_MARKER")])
        let excluded = Conversation(projectID: UUID(), messages: [ChatMessage(text: "G02035 diğerProje")])
        let disabled = Conversation(projectID: project, personalContext: false, messages: [ChatMessage(text: "G02035 gizli")])
        let chats = [current, source, excluded, disabled]
        let results = await ConversationContext.projectArchive(current, chats: chats)
        precondition(results.contains(marker) && results.contains("1970-01-01T00:01:40Z"))
        precondition(results.contains(source.id.uuidString) && !results.contains(current.id.uuidString))
        precondition(!results.contains("SECRET_MARKER") && !results.contains("asistanTahmini"))
        precondition(!results.contains("diğerProje") && !results.contains("gizli"))
        precondition(!results.contains(source.messages.last!.id.uuidString))
        current.personalContext = false
        let privateResult = await ConversationContext.projectArchive(current, chats: chats)
        precondition(privateResult.isEmpty)
        print("Conversation recall fixtures passed")
    }
}
