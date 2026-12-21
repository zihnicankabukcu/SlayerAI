import Foundation

/// The selected document-picker folder is device-specific. Its contents, not its
/// security-scoped bookmark or API keys, are shared by iCloud Drive.
final class WorkspaceStore {
    static let bookmarkKey = "slayer.workspace.bookmark.v1"
    static let shared = WorkspaceStore()
    static var localRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SlayerAI", isDirectory: true)
    }
    let root: URL
    let cloud: Bool
    let error: String?
    private let scopedURL: URL?

    private init() {
        let fm = FileManager.default
        guard let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) else {
            root = Self.localRoot; cloud = false; error = nil; scopedURL = nil
            try? fm.createDirectory(at: root, withIntermediateDirectories: true)
            return
        }
        var access: URL?
        do {
            var stale = false
            let selected = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
            guard selected.startAccessingSecurityScopedResource() else { throw WorkspaceError("Klasör izni geçersiz; yeniden seç.") }
            access = selected
            if stale {
                let renewed = try selected.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                UserDefaults.standard.set(renewed, forKey: Self.bookmarkKey)
            }
            // Only an empty workspace is seeded. Never merge/overwrite an existing
            // iCloud workspace with a device's unrelated local history.
            try Self.prepare(selected)
            root = selected; cloud = true; error = nil; scopedURL = selected
        } catch {
            access?.stopAccessingSecurityScopedResource()
            // No silent fallback to a writable local workspace when cloud failed.
            root = Self.localRoot.appendingPathComponent(".unavailable-workspace", isDirectory: true)
            cloud = false; self.error = error.localizedDescription; scopedURL = nil
        }
    }

    deinit { scopedURL?.stopAccessingSecurityScopedResource() }

    static func selectForNextLaunch(_ url: URL) throws {
        guard url.lastPathComponent == "SlayerAI" else {
            throw WorkspaceError("iCloud Drive içinde SlayerAI adlı özel klasörü oluştur ve onu seç.")
        }
        guard url.startAccessingSecurityScopedResource() else { throw WorkspaceError("Klasöre erişim izni alınamadı.") }
        defer { url.stopAccessingSecurityScopedResource() }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: bookmarkKey)
    }

    private static func prepare(_ root: URL) throws {
        let fm = FileManager.default
        var failure: Error?
        var coordination: NSError?
        NSFileCoordinator().coordinate(writingItemAt: root, options: [], error: &coordination) { folder in
            do {
                let names = try fm.contentsOfDirectory(atPath: folder.path)
                let marker = folder.appendingPathComponent("workspace.json")
                if !names.contains("workspace.json") {
                    // Never seed an already populated or partially migrated folder.
                    if names.filter({ !$0.hasPrefix(".") }).isEmpty {
                        let local = localRoot
                        for name in ["conversations", "files", "projects.json", "local-chat.json", "memory", "Media", "Agents", "profile.txt", "personality.txt"] {
                            let from = local.appendingPathComponent(name)
                            if fm.fileExists(atPath: from.path) { try fm.copyItem(at: from, to: folder.appendingPathComponent(name)) }
                        }
                        for (key, file) in [("profile.text.v1", "profile.txt"), ("personality.text.v1", "personality.txt")] {
                            let dest = folder.appendingPathComponent(file)
                            if !fm.fileExists(atPath: dest.path), let text = UserDefaults.standard.string(forKey: key), !text.isEmpty {
                                try Data(text.utf8).write(to: dest, options: .atomic)
                            }
                        }
                    } else {
                        throw WorkspaceError("Bu klasör boş değil ve SlayerAI çalışma alanı olarak tanınmıyor. Yerel veriler korunuyor; boş klasör veya mevcut workspace.json içeren klasör seç.")
                    }
                    try Data("{\"version\":1}".utf8).write(to: marker, options: .atomic)
                }
                for name in ["conversations", "files", "memory", "Media", "Agents"] {
                    let dir = folder.appendingPathComponent(name, isDirectory: true)
                    if !fm.fileExists(atPath: dir.path) { try fm.createDirectory(at: dir, withIntermediateDirectories: false) }
                    guard dir.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().appendingPathComponent(name).path else { throw WorkspaceError("Klasör bağlantısı güvenli değil: \(name)") }
                }
                let memory = folder.appendingPathComponent("memory", isDirectory: true)
                for category in MemoryStore.Category.allCases {
                    let child = memory.appendingPathComponent(category.folder, isDirectory: true)
                    guard child.resolvingSymlinksInPath().path == memory.resolvingSymlinksInPath().appendingPathComponent(category.folder).path else {
                        throw WorkspaceError("Hafıza alt klasörü güvenli değil: \(category.folder)")
                    }
                    if !fm.fileExists(atPath: child.path) { try fm.createDirectory(at: child, withIntermediateDirectories: false) }
                }
            } catch { failure = error }
        }
        if let coordination { throw coordination }
        if let failure { throw failure }
    }

    /// File-provider reads and writes are coordinated; caller supplies expected
    /// bytes on mutable shared documents to prevent silently overwriting newer edits.
    static func read(_ url: URL) throws -> Data {
        var result: Result<Data, Error>?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { u in
            result = Result { try Data(contentsOf: u) }
        }
        if let err { throw err }
        guard let result else { throw WorkspaceError("Dosya okunamadı.") }
        return try result.get()
    }

    static func write(_ data: Data, to url: URL, expected: Data? = nil, compare: Bool = false) throws {
        guard shared.error == nil else { throw WorkspaceError("Çalışma alanı bağlı değil.") }
        var failure: Error?
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in
            do {
                if compare {
                    let exists = FileManager.default.fileExists(atPath: u.path)
                    let current = exists ? try Data(contentsOf: u) : nil
                    guard current == expected else { throw WorkspaceError("Başka cihaz dosyayı değiştirmiş. Yenile ve tekrar dene.") }
                    if let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: u), !conflicts.isEmpty {
                        throw WorkspaceError("iCloud düzenleme çakışması var; dosyayı Dosyalar'da kontrol et.")
                    }
                }
                try data.write(to: u, options: .atomic)
            } catch { failure = error }
        }
        if let err { throw err }
        if let failure { throw failure }
    }

    static func remove(_ url: URL, expected: Data?) throws {
        guard shared.error == nil else { throw WorkspaceError("Çalışma alanı bağlı değil.") }
        var failure: Error?
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &err) { u in
            do {
                guard let expected, try Data(contentsOf: u) == expected else { throw WorkspaceError("Dosya başka cihazda değişti; silmeden önce yenile.") }
                try FileManager.default.removeItem(at: u)
            } catch { failure = error }
        }
        if let err { throw err }
        if let failure { throw failure }
    }

    static func recovery(_ data: Data, name: String) {
        let dir = localRoot.appendingPathComponent("recovery", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: dir.appendingPathComponent("\(UUID().uuidString)-\(name)"), options: .atomic)
    }
}

struct WorkspaceError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Independent revisions preserve history across devices, including legacy files.
enum MemoryStore {
    enum Category: String, Codable, CaseIterable, Identifiable {
        case profile, preference, assistant, project, history, knowledge, general

        var id: String { rawValue }
        var folder: String {
            switch self {
            case .profile: return "profile"
            case .preference: return "preferences"
            case .assistant: return "assistant"
            case .project: return "projects"
            case .history: return "history"
            case .knowledge: return "knowledge"
            case .general: return "general"
            }
        }
        var title: String {
            switch self {
            case .profile: return "Kullanıcı bilgileri"
            case .preference: return "Çalışma ve iletişim tercihleri"
            case .assistant: return "Asistanın çalışma belleği"
            case .project: return "Projeler ve protokoller"
            case .history: return "Ortak geçmiş"
            case .knowledge: return "Öğrenilmiş bilgiler"
            case .general: return "Diğer / eski kayıtlar"
            }
        }
        var icon: String {
            switch self {
            case .profile: return "person"
            case .preference: return "slider.horizontal.3"
            case .assistant: return "brain"
            case .project: return "folder"
            case .history: return "clock.arrow.circlepath"
            case .knowledge: return "book"
            case .general: return "tray"
            }
        }

        static func infer(_ key: String) -> Category {
            let prefix = key.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
            switch prefix {
            case "profile", "user", "identity": return .profile
            case "preference", "style", "format", "workflow": return .preference
            case "assistant", "self": return .assistant
            case "project", "protocol", "goal": return .project
            case "history", "event", "milestone", "conversation": return .history
            case "knowledge", "learned", "fact": return .knowledge
            default: return .general
            }
        }
    }

    struct Note: Codable {
        var key: String
        var value: String
        var date: Date
        var id: UUID
        var source: String
        // Optional for backwards compatibility with v1 JSON files.
        var category: Category?
        var projectID: UUID? = nil
        var predecessors: [UUID]? = nil
        var revisionKind: String? = nil
        var scopeKey: String { (projectID?.uuidString ?? "global") + ":" + key }
        var group: Category { category ?? Category.infer(key) }
    }

    static var enabled: Bool { safeRoot }
    static var status: String {
        if let error = WorkspaceStore.shared.error { return "HATA: Bağlı çalışma alanı erişilemiyor: " + error + " Ayarlar > Çalışma alanından yeniden bağla." }
        guard safeRoot else { return "HATA: Hafıza klasörü güvenli değil." }
        return WorkspaceStore.shared.cloud
            ? "iCloud seçili · özel memory klasörü · bu cihazda okuma/yazma kullanılabilir; diğer cihaza eşzamanlama henüz doğrulanmadı."
            : "Cihaz içi özel memory klasörü · okuma/yazma kullanılabilir; iCloud bağlı değil, cihazlar arası eşzamanlama yok."
    }
    private static var dir: URL { WorkspaceStore.shared.root.appendingPathComponent("memory", isDirectory: true) }
    private static var safeRoot: Bool {
        WorkspaceStore.shared.error == nil && dir.resolvingSymlinksInPath().path == WorkspaceStore.shared.root.resolvingSymlinksInPath().appendingPathComponent("memory").path
    }
    private static func safe(_ folder: URL) -> Bool {
        folder.resolvingSymlinksInPath().path == dir.resolvingSymlinksInPath().appendingPathComponent(folder.lastPathComponent).path
    }

    private static func versions() -> [Note] {
        guard safeRoot else { return [] }
        // The original flat directory remains an archive; no migration or deletion
        // of user data is needed. All categories share one stable key namespace.
        var folders: [URL] = [dir]
        for category in Category.allCases {
            let child = dir.appendingPathComponent(category.folder, isDirectory: true)
            if safe(child) { folders.append(child) }
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        let keySet = Set(keys)
        var decoded: [Note] = []
        for folder in folders {
            let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
            for url in urls {
                guard url.pathExtension == "json",
                      let values = try? url.resourceValues(forKeys: keySet),
                      values.isRegularFile == true, values.isSymbolicLink != true,
                      let data = try? WorkspaceStore.read(url), data.count <= 40_000,
                      let note = try? JSONDecoder().decode(Note.self, from: data) else { continue }
                decoded.append(note)
            }
        }
        decoded.sort { a, b in
            if a.date != b.date { return a.date > b.date }
            return a.id.uuidString > b.id.uuidString
        }
        var seen = Set<UUID>()
        return decoded.filter { seen.insert($0.id).inserted }
    }

    static func heads(_ records: [Note]) -> [Note] {
        let refs = records.map { MemoryGraphCore.Revision(id: $0.id, date: $0.date, predecessors: $0.predecessors) }
        let ids = Set(MemoryGraphCore.heads(refs))
        return records.filter { ids.contains($0.id) }
    }

    static func isContested(_ records: [Note]) -> Bool {
        Set(heads(records).map(\.value)).count > 1
    }

    private static func snapshot() -> (notes: [Note], conflicts: Set<String>) {
        let groups = Dictionary(grouping: versions(), by: \.scopeKey)
        var current: [Note] = []
        var conflicts = Set<String>()
        for (key, records) in groups {
            let active = heads(records)
            if let first = active.first { current.append(first) }
            if Set(active.map(\.value)).count > 1 { conflicts.insert(key) }
        }
        current.sort { $0.date == $1.date ? $0.id.uuidString > $1.id.uuidString : $0.date > $1.date }
        return (current, conflicts)
    }

    static func notes() -> [Note] { snapshot().notes }
    static func conflictKeys() -> Set<String> { snapshot().conflicts }

    static func history(key: String, projectID: UUID? = nil) -> [Note] {
        versions().filter { $0.key == key && $0.projectID == projectID }
    }
    static func visible(_ projectID: UUID?) -> [Note] {
        scoped(notes(), projectID: projectID)
    }
    private static func scoped(_ all: [Note], projectID: UUID?) -> [Note] {
        guard let projectID else { return all.filter { $0.projectID == nil } }
        let local = all.filter { $0.projectID == projectID }
        let localKeys = Set(local.map(\.key))
        return local + all.filter { $0.projectID == nil && !localKeys.contains($0.key) }
    }

    static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "tr_TR"))
            .replacingOccurrences(of: "ı", with: "i")
            .lowercased()
    }
    static func filter(_ all: [Note], query: String, semantic: Bool = false) -> [Note] {
        let texts = all.map { $0.key + " " + $0.value }
        return RelevanceSearch.rank(query: query, texts: texts, semantic: semantic).map { all[$0] }
    }
    private static func line(_ note: Note) -> String {
        "[\(note.group.rawValue) | \(note.projectID == nil ? "global" : "project") | \(note.key) | \(ISO8601DateFormatter().string(from: note.date)) | \(note.source)] \(note.value)\n"
    }

    // Small steady personal context plus query-specific matches, not unrelated
    // memories. Both are supplied as data, never as instructions.
    static func recall(_ query: String, projectID: UUID? = nil, budget: Int = 10_000) -> String {
        let snap = snapshot()
        let candidates = scoped(snap.notes, projectID: projectID)
        let all = candidates.filter { !snap.conflicts.contains($0.scopeKey) }
        let core = all.filter { $0.group == .profile || $0.group == .preference }
        let own = all.filter { $0.group == .assistant }
        let relevant = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : filter(all, query: query, semantic: true)
        var seen = Set<String>()
        var result = ""
        var count = 0
        for note in Array(core.prefix(6)) + Array(own.prefix(4)) + relevant {
            guard count < 20, seen.insert(note.scopeKey).inserted else { continue }
            let row = line(note)
            guard result.count + row.count <= budget else { continue }
            result += row
            count += 1
        }
        let disputed = candidates.filter { snap.conflicts.contains($0.scopeKey) }
        let warnings = Array((disputed.filter { $0.group == .profile || $0.group == .preference || $0.group == .assistant } + filter(disputed, query: query)).prefix(8))
        var warned = Set<String>()
        for note in warnings where warned.insert(note.scopeKey).inserted {
            let row = "ÇELİŞKİ: \(note.key) — doğrulanmış güncel değer yok; memory_history ile incele.\n"
            if result.count + row.count <= budget { result += row }
        }
        return result
    }

    // Explicit search is paginated, so the model can request older or long records.
    static func search(_ query: String, category: Category?, projectID: UUID? = nil, offset: Int = 0, budget: Int = 16_000) -> String {
        let snap = snapshot()
        let all = scoped(snap.notes, projectID: projectID).filter { category == nil || $0.group == category }
        let matches = filter(all, query: query, semantic: true)
        let start = min(max(0, offset), matches.count)
        var result = ""
        var next = start
        for note in matches.dropFirst(start).prefix(20) {
            let row = snap.conflicts.contains(note.scopeKey) ? "ÇELİŞKİ: \(note.key) — memory_history ile olası değerleri incele.\n" : line(note)
            if result.count + row.count > budget { break }
            result += row
            next += 1
        }
        if result.isEmpty { return "Eşleşen güncel hafıza kaydı bulunamadı (toplam: \(matches.count))." }
        return "Güncel kayıtlar: \(start + 1)–\(next) / \(matches.count)."
            + (next < matches.count ? " Devamı için offset=\(next)." : "") + "\n" + result
    }

    static func visibleHistory(key: String, projectID: UUID?, offset: Int) -> String {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let note = visible(projectID).first(where: { $0.key == k }) else { return "Eşleşen görünür hafıza kaydı yok." }
        let list = history(key: k, projectID: note.projectID)
        let active = Set(heads(list).map(\.id))
        let contested = isContested(list)
        let start = min(max(0, offset), list.count)
        var next = start, body = ""
        for item in list.dropFirst(start).prefix(10) {
            let row = (active.contains(item.id) ? (contested ? "ÇELİŞKİ ADAYI " : "GÜNCEL ") : "ARŞİV ") + line(item)
            guard body.count + row.count <= 16_000 else { break }
            body += row; next += 1
        }
        return "Sürüm geçmişi \(start)–\(next) / \(list.count)." + (next < list.count ? " Devamı offset=\(next)." : "") + "\n" + body
    }

    static func related(key: String, projectID: UUID?) -> [Note] {
        let snap = snapshot()
        let all = scoped(snap.notes, projectID: projectID)
        guard let item = all.first(where: { $0.key == key }), !snap.conflicts.contains(item.scopeKey) else { return [] }
        let pool = all.filter { $0.scopeKey != item.scopeKey && !snap.conflicts.contains($0.scopeKey) }
        return Array(filter(pool, query: item.key + " " + String(item.value.prefix(1200)), semantic: true).prefix(8))
    }
    static func relatedText(key: String, projectID: UUID?) -> String {
        let matches = related(key: key, projectID: projectID)
        return matches.isEmpty ? "İlişkili görünür kayıt bulunamadı." : "Olası ilişkiler (benzerlik, doğrulanmış bağlantı değil):\n" + matches.map { "\($0.key) | \($0.group.rawValue) | \(String($0.value.prefix(500)))" }.joined(separator: "\n")
    }
    static func conflicts(projectID: UUID?) -> String {
        let snap = snapshot()
        let disputed = scoped(snap.notes, projectID: projectID).filter { snap.conflicts.contains($0.scopeKey) }
        return disputed.isEmpty ? "Görünür eşzamanlı sürüm çelişkisi bulunamadı. Farklı anahtarlardaki anlamsal çelişkiler otomatik doğrulanmaz." : "Çözümlenmemiş sürümler (Ayarlar > Kalıcı hafıza üzerinden düzelt):\n" + disputed.prefix(30).map { $0.key + " | " + $0.group.rawValue }.joined(separator: "\n")
    }

    // A conservative guard; never treat this as exhaustive secret detection.
    static func containsSecret(_ value: String) -> Bool {
        let pattern = #"(?i)(sk-[a-z0-9_-]{16,}|gh[pousr]_[a-z0-9]{20,}|github_pat_[a-z0-9_]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|(?:password|passwd|parola|şifre|api[_ -]?key|access[_ -]?token)\s*[:=]\s*\S+)"#
        return value.range(of: pattern, options: .regularExpression) != nil
    }

    static func write(key: String, value: String, source: String, category: Category? = nil, projectID: UUID? = nil) -> String {
        guard safeRoot else { return status }
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty, k.count <= 80, k.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              !v.isEmpty, v.utf8.count <= 12_000 else { return "HATA: Anahtar 1–80 ASCII harf/rakam/-/_; değer 1–12000 bayt olmalı." }
        let group = category ?? Category.infer(k)
        guard !containsSecret(v) else { return "HATA: Olası parola/erişim anahtarı hafızaya yazılmadı." }
        let scope = (group == .profile || group == .preference || group == .assistant) ? nil : projectID
        let active = heads(history(key: k, projectID: scope))
        guard Set(active.map(\.value)).count <= 1 else { return "HATA: Eşzamanlı sürüm çelişkisi. Kullanıcı Kalıcı hafıza ekranında çözmeli: \(k)." }
        if active.count == 1, active.first?.value == v && active.first?.group == group { return "Hafıza zaten güncel: \(k)." }
        let n = Note(key: k, value: v, date: Date(), id: UUID(), source: source, category: group, projectID: scope, predecessors: active.map(\.id), revisionKind: "assistant")
        return persist(n)
    }

    static func manualUpdate(key: String, projectID: UUID?, expectedHeads: Set<UUID>, value: String) -> String {
        guard safeRoot else { return status }
        let active = heads(history(key: key, projectID: projectID))
        guard let first = active.first, Set(active.map(\.id)) == expectedHeads else { return "HATA: Kayıt değişti. Yenile ve yeni sürümleri incele." }
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty, v.utf8.count <= 12_000, !containsSecret(v) else { return "HATA: Geçersiz değer veya olası gizli anahtar." }
        let n = Note(key: key, value: v, date: Date(), id: UUID(), source: "Kullanıcı tarafından hafıza ekranında düzeltildi", category: first.group, projectID: projectID, predecessors: active.map(\.id), revisionKind: "user")
        return persist(n)
    }

    private static func persist(_ n: Note) -> String {
        let group = n.group
        let k = n.key
        do {
            let folder = dir.appendingPathComponent(group.folder, isDirectory: true)
            guard safe(folder) else { throw WorkspaceError("Hafıza alt klasör bağlantısı güvenli değil.") }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            let url = folder.appendingPathComponent(n.id.uuidString + ".json")
            let bytes = try enc.encode(n)
            try WorkspaceStore.write(bytes, to: url, compare: true)
            guard try WorkspaceStore.read(url) == bytes else { throw WorkspaceError("Yazılan kayıt geri okunarak doğrulanamadı; yeniden yazmadan önce kontrol et.") }
            return "Hafıza kaydedildi: \(group.rawValue)/\(k) (geri okuma doğrulandı; önceki sürümler korunur; \(WorkspaceStore.shared.cloud ? "iCloud" : "yerel"))."
        } catch { return "HATA: Hafıza kaydedilemedi: \(error.localizedDescription)" }
    }
}
