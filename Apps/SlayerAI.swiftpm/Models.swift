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

