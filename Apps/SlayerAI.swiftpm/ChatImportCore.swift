import Foundation

enum ChatImportCore {
    struct ImportMessage { let role: String; let text: String; let date: Date? }
    struct ImportChat { let sourceID: String; let title: String; let messages: [ImportMessage] }
    struct Preview { var chats: [ImportChat] = []; var skipped = 0; var omittedContent = 0 }
    enum Failure: Error { case format, limit }
    static let maxBytes = 30 * 1024 * 1024
    static func parse(_ data: Data) throws -> Preview {
        guard data.count <= maxBytes else { throw Failure.limit }
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw Failure.format }
        guard rows.count <= 500 else { throw Failure.limit }
        var result = Preview(), totalMessages = 0
        for row in rows {
            guard let id = (row["conversation_id"] ?? row["id"]) as? String, !id.isEmpty,
                  let mapping = row["mapping"] as? [String: [String: Any]],
                  let current = row["current_node"] as? String else { result.skipped += 1; continue }
            var next: String? = current
            var visited = Set<String>(), chain: [[String: Any]] = [], valid = true
            while let key = next {
                guard visited.insert(key).inserted, let node = mapping[key] else { valid = false; break }
                guard visited.count <= 50000 else { throw Failure.limit }
                if let message = node["message"] as? [String: Any] { chain.append(message) }
                next = node["parent"] as? String
            }
            guard valid else { result.skipped += 1; continue }
            var messages: [ImportMessage] = []
            for message in chain.reversed() {
                guard let author = message["author"] as? [String: Any],
                      let role = author["role"] as? String,
                      role == "user" || role == "assistant" else { continue }
                guard let content = message["content"] as? [String: Any],
                      let parts = content["parts"] as? [Any] else { result.omittedContent += 1; continue }
                let texts = parts.compactMap { $0 as? String }
                result.omittedContent += parts.count - texts.count
                let text = texts.joined(separator: "\n")
                guard !text.isEmpty else { continue }
                let seconds = message["create_time"] as? Double
                let date = seconds.flatMap { $0.isFinite && abs($0) < 100_000_000_000 ? Date(timeIntervalSince1970: $0) : nil }
                messages.append(ImportMessage(role: role == "user" ? "USER" : "AI", text: text, date: date))
                totalMessages += 1
                guard totalMessages <= 50000 else { throw Failure.limit }
            }
            guard !messages.isEmpty else { result.skipped += 1; continue }
            let title = (row["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "İçe aktarılan sohbet"
            result.chats.append(ImportChat(sourceID: "chatgpt:" + id, title: title, messages: messages))
        }
        return result
    }
}
