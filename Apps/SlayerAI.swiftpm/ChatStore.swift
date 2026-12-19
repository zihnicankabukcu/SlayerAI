import Foundation
import SlayerKit

enum AssistantAI {
    @MainActor static let engine = AIEngine(namespace: "assistant")
}

/// Sohbet mesajı. Önceki sürümün dosya biçimiyle uyumlu (eski "persona" alanı okunur, kullanılmaz).
struct ChatMessage: Codable, Identifiable, Equatable {
    var id = UUID()
    var role: String          // "USER" ya da "AI"
    var text: String
    var persona: String? = nil
    var model: String? = nil
    var date: Date? = Date()
}

@MainActor final class ChatStore: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var busy = false
    @Published var status = ""
    @Published var streaming = ""

    let ai = AssistantAI.engine
    private var task: Task<Void, Never>?
    private let historyBudget = 60_000
    // Önceki sürümle aynı yer: eski sohbet geçmişi korunur.
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SlayerAI/local-chat.json")

    func load() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do { messages = try JSONDecoder().decode([ChatMessage].self, from: Data(contentsOf: file)) }
        catch { status = "Sohbet arşivi okunamadı; üzerine yazılmayacak. Geçmişi silerek sıfırlayabilirsin." }
    }

    private func persist(_ next: [ChatMessage]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: file, options: .atomic)
        messages = next
    }

    func clearHistory() {
        guard !busy else { return }
        do {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            messages = []; streaming = ""; status = "Sohbet geçmişi silindi."
        } catch { status = "Geçmiş silinemedi: \(error.localizedDescription)" }
    }

    func stop() { task?.cancel() }

    func send(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !query.isEmpty else { return }
        guard !status.hasPrefix("Sohbet arşivi okunamadı") else { return }
        guard ai.isReady else { status = ai.readinessHint; return }
        busy = true
        task = Task { await run(query) }
    }

    private func run(_ query: String) async {
        defer { busy = false; streaming = ""; task = nil }
        var budget = historyBudget
        var history: [AIMessage] = []
        for m in messages.reversed() {
            guard m.text.count <= budget else { break }
            budget -= m.text.count
            history.insert(m.role == "USER" ? .user(m.text) : .assistant(m.text.replacingOccurrences(of: " [durduruldu]", with: "")), at: 0)
        }
        while let first = history.first, first.role == .assistant { history.removeFirst() }

        var next = messages
        next.append(ChatMessage(role: "USER", text: query))
        do { try persist(next) } catch { status = error.localizedDescription; return }
        let model = ai.model
        status = "\(model) yanıtlıyor…"
        do {
            let reply = try await ai.stream(system: AssistantPrompts.system(model: model),
                                            messages: history + [.user(query)], maxTokens: 2000,
                                            onText: { [weak self] partial in self?.streaming = partial })
            next.append(ChatMessage(role: "AI", text: reply, model: model))
            try persist(next)
            status = ""
        } catch is CancellationError {
            let partial = streaming.trimmingCharacters(in: .whitespacesAndNewlines)
            if !partial.isEmpty { next.append(ChatMessage(role: "AI", text: partial + " [durduruldu]", model: model)); try? persist(next) }
            status = "Durduruldu."
        } catch {
            status = error.localizedDescription
        }
    }
}

enum AssistantPrompts {
    static func system(model: String) -> String {
        """
        Sen SLAYER AI'sın: kullanıcının kişisel yapay zekâ asistanı (şu an \(model) modeli üzerinden çalışıyorsun).
        Doğal, akıcı ve doğru bir Türkçeyle konuş; kullanıcı başka dil isterse ona geç.
        Karakterin: zeki, doğrudan, şüpheci, yer yer iğneleyici esprili. Boş övgü ve kalıp nezaket yok. Yanlış ya da zayıf fikre açıkça itiraz et, gerekçesini söyle.
        Cevabı sorunun ağırlığına göre ayarla: basit soruya kısa cevap, karmaşık konuya yapılandırılmış ve derin cevap. Markdown kullanabilirsin.
        Kanıtı çıkarımdan ayır; bilmediğini uydurma, "bilmiyorum" de. Henüz internet, dosya ya da araç erişimin yok; varmış gibi davranma.
        Kullanıcı hikâye, sahne ya da oyun materyali isterse karanlık, kanlı ve korkutucu kurguyu sansürlemeden, uyarı notu eklemeden yazabilirsin.
        """
    }
}
