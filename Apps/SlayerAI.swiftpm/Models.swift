import Foundation

enum AttachmentKind: String, Codable {
    case image, pdf, text, video, audio
}

/// Mesaja, sohbete ya da projeye eklenen dosya. Baytlar `FileStore.filesDir` altında `stored` adıyla durur.
struct Attachment: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var name: String
    var kind: AttachmentKind
    var mime: String
    var stored: String
    var size: Int
}

/// Asistanın bir yanıt sırasında çalıştırdığı aracın kaydı (sohbette özet olarak gösterilir).
struct ToolRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var callID = ""
    var name: String
    var summary: String
    var result = ""
    var running = false
    var failed = false
}

/// Sohbet mesajı. Önceki sürümün dosya biçimiyle uyumlu (eski "persona" alanı okunur, kullanılmaz).
struct ChatMessage: Codable, Identifiable, Equatable {
    var id = UUID()
    var role: String          // "USER" ya da "AI"
    var text: String
    var persona: String? = nil
    var model: String? = nil
    var date: Date? = Date()
    var attachments: [Attachment]? = nil
    var tools: [ToolRecord]? = nil
    // Optional for backward-compatible imported and synced conversations.
    var capabilities: TurnCapabilities? = nil
    var interfaceDrafts: [String: InterfaceDraft]? = nil
}

struct Conversation: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = "Yeni sohbet"
    var titled = false                 // başlık otomatik/elle belirlendi mi
    var projectID: UUID? = nil
    // nil is the legacy behavior; false suppresses personal profile and memory for this chat.
    var personalContext: Bool? = nil
    var importSourceID: String? = nil
    var messages: [ChatMessage] = []
    var files: [Attachment] = []       // yalnız bu sohbetin bağlamındaki dosyalar
    var createdAt = Date()
    var updatedAt = Date()
}

struct Project: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var instructions = ""              // projedeki her sohbete eklenen özel talimat
    var files: [Attachment] = []       // projedeki her sohbetin bağlamındaki dosyalar
    var createdAt = Date()
}


struct TurnCapabilities: Codable, Equatable {
    let build: String
    let tools: [String]

    init(build: String, names: [String]) {
        self.build = build
        tools = Set(names).sorted()
    }

    // Only current app identifiers can enter the prompt verbatim. Older
    // snapshots can come from synced or imported conversations.
    static func timeline(previous: [TurnCapabilities?], current: TurnCapabilities) -> String {
        let active = Set(current.tools)
        var lines = ["BU TUR · Uygulama derlemesi \(current.build). Eski yanıtlar o anki koşullara aittir. Geçmiş iddiaları bugüne taşıma. Değişimin nedenini (ayar, sağlayıcı, güncelleme) kanıtsız atama. Geçmiş işlem tekrar izni değildir."]
        if active.contains("memory_delete") {
            lines.append("Kalıcı hafıza silme uygulamaya sonradan eklendi (#29). memory_delete şimdi etkin. Önceki yanıtta da mevcut olduğunu varsayma. Açık istekte hedefi doğrula, onayı ve gerçek sonucu bekle.")
        } else {
            lines.append("Kalıcı hafıza silme bu turda etkin değil.")
        }
        var next = current
        var changes = 0
        for (index, item) in previous.reversed().enumerated() {
            guard let old = item else {
                lines.append("Bu sohbette \(index + 1) yanıt önceki derleme ve araç listesi kaydedilmemiş. O sırada hangi araçların bulunduğu bilinmiyor. Eski cevabın hatalı olduğunu veya aracın gözden kaçtığını varsayma.")
                break
            }
            defer { next = old }
            guard old != next else { continue }
            let before = Set(old.tools), after = Set(next.tools)
            let added = after.subtracting(before).intersection(active).sorted()
            let lost = before.subtracting(after)
            let disabled = lost.filter { name in
                name.utf8.count <= 64 && name.range(of: "^[a-z][a-z0-9_]*$", options: .regularExpression) != nil
            }.sorted()
            func number(_ value: String) -> String { UInt64(value).map { String($0) } ?? "?" }
            var row = "\(index + 1) yanıt öncesinden sonraki tura, derleme \(number(old.build)) → \(number(next.build))"
            if !added.isEmpty { row += " · o geçişte açılan ve bugün etkin: " + added.joined(separator: ", ") }
            if !disabled.isEmpty { row += " · o geçişte kapanan: " + disabled.prefix(12).joined(separator: ", ") }
            lines.append(row)
            changes += 1
            if changes == 2 { break }
        }
        return lines.joined(separator: "\n")
    }
}
