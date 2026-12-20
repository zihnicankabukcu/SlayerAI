import Foundation
import UIKit
import PDFKit

// MARK: - Dosya deposu

enum FileError: LocalizedError {
    case tooBig(String)
    case unsupported(String)
    case unreadable(String)
    var errorDescription: String? {
        switch self {
        case .tooBig(let n): return "\(n) çok büyük (en çok 20 MB)."
        case .unsupported(let n):
            let ext = (n as NSString).pathExtension
            return TextExtractor.hint(for: ext) ?? "\(n) okunamayan bir dosya türü. Metin, kod, CSV, JSON, PDF, Word (.docx), Excel (.xlsx) ve görsel desteklenir."
        case .unreadable(let n): return "\(n) okunamadı."
        }
    }
}

enum FileStore {
    static let root: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SlayerAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static var filesDir: URL {
        let url = root.appendingPathComponent("files", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "csv", "tsv", "json", "xml", "yaml", "yml", "toml", "ini", "log", "html", "htm", "css",
        "js", "ts", "jsx", "tsx", "swift", "py", "java", "kt", "c", "h", "cpp", "hpp", "m", "mm", "cs", "go", "rs", "rb",
        "php", "sh", "zsh", "sql", "tex", "srt", "vtt", "plist", "gradle", "r", "lua", "dart", "env", "conf", "cfg"
    ]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff", "bmp"]

    static func url(for a: Attachment) -> URL { filesDir.appendingPathComponent(a.stored) }
    static func data(for a: Attachment) -> Data? { try? Data(contentsOf: url(for: a)) }

    static func importFile(from url: URL) throws -> Attachment {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { throw FileError.unreadable(url.lastPathComponent) }
        return try importData(data, name: url.lastPathComponent)
    }

    static func importData(_ data: Data, name: String) throws -> Attachment {
        guard data.count <= 20_000_000 else { throw FileError.tooBig(name) }
        let ns = name as NSString
        let ext = ns.pathExtension.lowercased()
        let base = ns.deletingPathExtension
        let id = UUID().uuidString

        if imageExtensions.contains(ext) {
            guard let image = UIImage(data: data), let jpeg = resized(image).jpegData(compressionQuality: 0.82) else {
                throw FileError.unreadable(name)
            }
            let stored = id + ".jpg"
            try jpeg.write(to: filesDir.appendingPathComponent(stored), options: .atomic)
            return Attachment(name: base + ".jpg", kind: .image, mime: "image/jpeg", stored: stored, size: jpeg.count)
        }
        if ext == "pdf" {
            guard PDFDocument(data: data) != nil else { throw FileError.unreadable(name) }
            let stored = id + ".pdf"
            try data.write(to: filesDir.appendingPathComponent(stored), options: .atomic)
            return Attachment(name: name, kind: .pdf, mime: "application/pdf", stored: stored, size: data.count)
        }
        if ext == "docx" || ext == "xlsx" {
            guard let text = ext == "docx" ? Office.docxText(data) : Office.xlsxText(data) else { throw FileError.unreadable(name) }
            let bytes = Data(text.utf8)
            let stored = id + ".txt"
            try bytes.write(to: filesDir.appendingPathComponent(stored), options: .atomic)
            return Attachment(name: name, kind: .text, mime: "text/plain", stored: stored, size: bytes.count)
        }
        if TextExtractor.unreadable.contains(ext) { throw FileError.unsupported(name) }
        // Bilinen metin uzantıları ya da içeriği metin olan her şey.
        guard textExtensions.contains(ext) || decode(data) != nil else { throw FileError.unsupported(name) }
        guard decode(data) != nil else { throw FileError.unreadable(name) }
        let stored = ext.isEmpty ? id : id + "." + ext
        try data.write(to: filesDir.appendingPathComponent(stored), options: .atomic)
        return Attachment(name: name, kind: .text, mime: "text/plain", stored: stored, size: data.count)
    }

    static func remove(_ files: [Attachment]) {
        for a in files { try? FileManager.default.removeItem(at: url(for: a)) }
    }

    static func decode(_ data: Data) -> String? {
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .windowsCP1254), !s.contains("\u{0}") { return s }
        return nil
    }

    /// Dosyanın düz metni (görsellerde nil). PDF için metin katmanı çıkarılır.
    static func extractText(_ a: Attachment) -> String? {
        switch a.kind {
        case .text: return data(for: a).flatMap(decode)
        case .pdf: return PDFDocument(url: url(for: a))?.string
        case .image: return nil
        }
    }

    static func thumbnail(for a: Attachment) -> UIImage? {
        guard a.kind == .image, let d = data(for: a) else { return nil }
        return UIImage(data: d)
    }

    private static func resized(_ image: UIImage, maxSide: CGFloat = 1568) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxSide else { return image }
        let scale = maxSide / longest
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

// MARK: - Kütüphane: projeler ve sohbetler

@MainActor final class Library: ObservableObject {
    @Published private(set) var projects: [Project] = []
    @Published private(set) var conversations: [Conversation] = []
    @Published var loadError = ""

    private var runners: [UUID: ChatRunner] = [:]
    private var loaded = false
    private var projectsReadable = true

    private var dir: URL {
        let url = FileStore.root.appendingPathComponent("conversations", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private var projectsFile: URL { FileStore.root.appendingPathComponent("projects.json") }
    private var legacyFile: URL { FileStore.root.appendingPathComponent("local-chat.json") }

    // MARK: Yükleme

    func load() {
        guard !loaded else { return }
        loaded = true
        let fm = FileManager.default
        var problems: [String] = []

        if fm.fileExists(atPath: projectsFile.path) {
            do { projects = try JSONDecoder().decode([Project].self, from: Data(contentsOf: projectsFile)) }
            catch { projectsReadable = false; problems.append("Proje listesi okunamadı; üzerine yazılmayacak.") }
        }

        let names = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        var skipped = 0
        for name in names where name.hasSuffix(".json") {
            do {
                let c = try JSONDecoder().decode(Conversation.self, from: Data(contentsOf: dir.appendingPathComponent(name)))
                conversations.append(c)
            } catch { skipped += 1 }
        }
        if skipped > 0 { problems.append("\(skipped) sohbet dosyası okunamadı; silinmedi ve üzerine yazılmayacak.") }

        migrateLegacyIfNeeded()
        loadError = problems.joined(separator: " ")
        if problems.isEmpty { sweepOrphans() }
    }

    /// Önceki sürümün tek sohbetini bir kez yeni sohbet olarak içe aktarır; eski dosyaya dokunmaz.
    private func migrateLegacyIfNeeded() {
        let flag = "slayerai.legacyChatImported.v1"
        guard !UserDefaults.standard.bool(forKey: flag), FileManager.default.fileExists(atPath: legacyFile.path) else { return }
        guard let data = try? Data(contentsOf: legacyFile),
              let old = try? JSONDecoder().decode([ChatMessage].self, from: data) else { return }
        UserDefaults.standard.set(true, forKey: flag)
        guard !old.isEmpty else { return }
        var c = Conversation()
        c.title = "Önceki sohbet"
        c.titled = true
        c.messages = old
        c.createdAt = old.first?.date ?? Date()
        c.updatedAt = old.last?.date ?? Date()
        conversations.append(c)
        save(c)
    }

    /// Hiçbir yerde kullanılmayan, bir günden eski dosyaları temizler (düzenlenen/silinen mesajların ekleri).
    private func sweepOrphans() {
        var used = Set<String>()
        for p in projects { p.files.forEach { used.insert($0.stored) } }
        for c in conversations {
            c.files.forEach { used.insert($0.stored) }
            for m in c.messages { m.attachments?.forEach { used.insert($0.stored) } }
        }
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-86_400)
        for name in (try? fm.contentsOfDirectory(atPath: FileStore.filesDir.path)) ?? [] where !used.contains(name) {
            let url = FileStore.filesDir.appendingPathComponent(name)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            if modified < cutoff { try? fm.removeItem(at: url) }
        }
    }

    // MARK: Okuma

    func conversation(_ id: UUID) -> Conversation? { conversations.first { $0.id == id } }
    func project(_ id: UUID) -> Project? { projects.first { $0.id == id } }

    func chats(in projectID: UUID?) -> [Conversation] {
        conversations.filter { $0.projectID == projectID }.sorted { $0.updatedAt > $1.updatedAt }
    }

    var sortedProjects: [Project] { projects.sorted { $0.createdAt < $1.createdAt } }

    func runner(for id: UUID) -> ChatRunner {
        if let r = runners[id] { return r }
        let r = ChatRunner(id: id, library: self)
        runners[id] = r
        return r
    }

    // MARK: Sohbetler

    @discardableResult
    func newConversation(in projectID: UUID?) -> UUID {
        var c = Conversation()
        c.projectID = projectID
        conversations.append(c)
        save(c)
        return c.id
    }

    func update(_ id: UUID, _ change: (inout Conversation) -> Void) {
        guard let i = conversations.firstIndex(where: { $0.id == id }) else { return }
        var c = conversations[i]
        change(&c)
        conversations[i] = c
        save(c)
    }

    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        update(id) { $0.title = t; $0.titled = true }
    }

    func move(_ id: UUID, to projectID: UUID?) {
        update(id) { $0.projectID = projectID }
    }

    func deleteConversation(_ id: UUID) {
        guard let c = conversation(id) else { return }
        runners[id]?.stop()
        runners[id] = nil
        FileStore.remove(c.files + c.messages.flatMap { $0.attachments ?? [] })
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(id.uuidString).json"))
        conversations.removeAll { $0.id == id }
    }

    private func save(_ c: Conversation) {
        do {
            let data = try JSONEncoder().encode(c)
            try data.write(to: dir.appendingPathComponent("\(c.id.uuidString).json"), options: .atomic)
        } catch {
            loadError = "Sohbet kaydedilemedi: \(error.localizedDescription)"
        }
    }

    // MARK: Projeler

    @discardableResult
    func newProject(name: String) -> UUID {
        let p = Project(name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Yeni proje" : name)
        projects.append(p)
        saveProjects()
        return p.id
    }

    func updateProject(_ id: UUID, _ change: (inout Project) -> Void) {
        guard let i = projects.firstIndex(where: { $0.id == id }) else { return }
        var p = projects[i]
        change(&p)
        projects[i] = p
        saveProjects()
    }

    /// Projeyi ve içindeki sohbetleri siler.
    func deleteProject(_ id: UUID) {
        for c in conversations where c.projectID == id { deleteConversation(c.id) }
        if let p = project(id) { FileStore.remove(p.files) }
        projects.removeAll { $0.id == id }
        saveProjects()
    }

    private func saveProjects() {
        guard projectsReadable else { loadError = "Proje listesi okunamadığı için değişiklik kaydedilmedi."; return }
        do { try JSONEncoder().encode(projects).write(to: projectsFile, options: .atomic) }
        catch { loadError = "Projeler kaydedilemedi: \(error.localizedDescription)" }
    }
}
