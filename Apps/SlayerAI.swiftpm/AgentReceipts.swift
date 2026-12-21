import Foundation

/// Per-chat journal. No raw arguments, results, tokens or health data are persisted.
enum AgentReceipts {
    private static func read(_ chat: UUID) throws -> ([AgentReceipt], Data?, URL) {
        guard WorkspaceStore.shared.error == nil else { throw WorkspaceError("Çalışma alanı bağlı değil.") }
        let root = WorkspaceStore.shared.root.resolvingSymlinksInPath()
        let dir = root.appendingPathComponent("Agents", isDirectory: true)
        guard dir.resolvingSymlinksInPath().path == dir.path else { throw WorkspaceError("Görev klasörü güvenli değil.") }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(chat.uuidString + ".receipts.json")
        guard url.resolvingSymlinksInPath().path == url.path else { throw WorkspaceError("İşlem kaydı güvenli değil.") }
        guard FileManager.default.fileExists(atPath: url.path) else { return ([], nil, url) }
        let data = try WorkspaceStore.read(url)
        guard data.count <= 1_000_000 else { throw WorkspaceError("İşlem kaydı boyut sınırı.") }
        return (try JSONDecoder().decode([AgentReceipt].self, from: data), data, url)
    }

    private static func save(_ entries: [AgentReceipt], expected: Data?, url: URL) throws {
        let bytes = try JSONEncoder().encode(entries)
        try WorkspaceStore.write(bytes, to: url, expected: expected, compare: true)
    }

    static func entries(_ chat: UUID) throws -> [AgentReceipt] { try read(chat).0 }

    static func begin(_ chat: UUID, tool: String, input: String) throws -> UUID {
        var (entries, expected, url) = try read(chat)
        let mutation = AgentRunCore.mutations.contains(tool)
        let hash = mutation ? AgentRunCore.fingerprint(tool: tool, input: input) : ""
        guard !AgentRunCore.blocked(entries, tool: tool, fingerprint: hash) else {
            throw WorkspaceError("Aynı yazma/yayın işleminin önceki sonucu belirsiz. Önce gerçek hedefi kontrol et; Görev merkezi'nde kullanıcı kaydı inceleyip onaylamadan tekrar çalıştırılamaz.")
        }
        guard AgentRunCore.room(&entries) else { throw WorkspaceError("İşlem günlüğü çözümlenmemiş kayıtlarla dolu.") }
        let entry = AgentReceipt(tool: tool, fingerprint: hash, mutation: mutation)
        entries.append(entry)
        try save(entries, expected: expected, url: url)
        return entry.id
    }

    static func finish(_ chat: UUID, receipt: UUID, state: String) throws {
        var (entries, expected, url) = try read(chat)
        guard let i = entries.firstIndex(where: { $0.id == receipt }), entries[i].state == "STARTED" else { throw WorkspaceError("Başlangıç kaydı bulunamadı.") }
        entries[i].state = state
        entries[i].finished = Date()
        try save(entries, expected: expected, url: url)
    }

    static func acknowledge(_ chat: UUID, receipt: UUID) throws {
        var (entries, expected, url) = try read(chat)
        guard let i = entries.firstIndex(where: { $0.id == receipt }), entries[i].unresolved else { throw WorkspaceError("Belirsiz kayıt bulunamadı.") }
        entries[i].acknowledged = Date()
        try save(entries, expected: expected, url: url)
    }

    static func context(_ chat: UUID) -> String {
        do {
            let entries = try Self.entries(chat)
            let unresolved = entries.filter(\.unresolved)
            let recent = entries.suffix(12)
            guard !entries.isEmpty else { return "" }
            return "Kalıcı araç işlem günlüğü (son 12, sonuç dönmesi başarı kanıtı değildir):\n" +
                recent.map { "\($0.id.uuidString) · \($0.tool) · \($0.state) · \($0.started.formatted(.iso8601))" }.joined(separator: "\n") +
                "\nÇözümlenmemiş yazma/yayın: \(unresolved.count). Aynı işlemi otomatik tekrarlama; gerçek hedefi doğrula. Gerekirse kullanıcı Görev merkezi'nde inceleyip kilidi kaldırabilir."
        } catch { return "İşlem günlüğü okunamadı: \(error.localizedDescription)" }
    }
}
