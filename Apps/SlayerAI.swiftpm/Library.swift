import Foundation
import UIKit
import PDFKit
import UniformTypeIdentifiers

// MARK: - Dosya deposu

enum FileError: LocalizedError {
    case tooBig(String)
    case unsupported(String)
    case unreadable(String)
    var errorDescription: String? {
        switch self {
        case .tooBig(let n): return "\(n) çok büyük (en çok \(FileStore.sizeText(FileStore.limit(for: n))) dosya boyutu)."
        case .unsupported(let n):
            let ext = (n as NSString).pathExtension
            return TextExtractor.hint(for: ext) ?? "\(n) okunamayan bir dosya türü. Metin, kod, CSV, JSON, PDF, Word (.docx), Excel (.xlsx), PowerPoint (.pptx), görsel, video ve ses desteklenir."
        case .unreadable(let n): return "\(n) okunamadı."
        }
    }
}

enum FileStore {
    static var root: URL { WorkspaceStore.shared.root }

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
    // Disk import limit is separate from provider payload and extraction limits.
    static let documentLimit = 100_000_000
    static let nativePDFLimit = 10_000_000
    static func limit(for name: String) -> Int {
        let ext = (name as NSString).pathExtension.lowercased()
        let media = imageExtensions.contains(ext) || MediaArchive.videoExtensions.contains(ext) || MediaArchive.audioExtensions.contains(ext)
        return media ? MediaArchive.mediaLimit : documentLimit
    }
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff", "bmp"]

    static func url(for a: Attachment) -> URL { filesDir.appendingPathComponent(a.stored) }
    static func data(for a: Attachment) -> Data? {
        if let data = try? WorkspaceStore.read(url(for: a)) { return data }
        guard let e = MediaArchive.entry(a.id), let original = try? MediaArchive.originalData(e) else { return nil }
        switch a.kind {
        case .image: return UIImage(data: original).flatMap { resized($0).jpegData(compressionQuality: 0.82) }
        case .text:
            let ext = (e.originalName as NSString).pathExtension.lowercased()
            if DocumentEngine.extensions.contains(ext) {
                return Office.text(original, ext: ext).map { Data($0.utf8) }
            }
            return original
        case .pdf: return original
        case .audio, .video: return nil
        }
    }

    static func importFile(from url: URL) throws -> Attachment {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        if TextExtractor.unreadable.contains(ext) { throw FileError.unsupported(url.lastPathComponent) }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > limit(for: url.lastPathComponent) { throw FileError.tooBig(url.lastPathComponent) }
        guard let data = try? WorkspaceStore.read(url) else { throw FileError.unreadable(url.lastPathComponent) }
        return try importData(data, name: url.lastPathComponent)
    }

    static func importData(_ data: Data, name: String) throws -> Attachment {
        guard WorkspaceStore.shared.error == nil else { throw WorkspaceError("Çalışma alanı bağlı değil.") }
        
        let ns = name as NSString
        let ext = ns.pathExtension.lowercased()
        let base = ns.deletingPathExtension
        let id = UUID().uuidString
        if TextExtractor.unreadable.contains(ext) { throw FileError.unsupported(name) }
        guard data.count <= limit(for: name) else { throw FileError.tooBig(name) }
        func archived(_ a: Attachment) throws -> Attachment { try MediaArchive.save(data, name: name, attachment: a); return a }
        if MediaArchive.videoExtensions.contains(ext) || MediaArchive.audioExtensions.contains(ext) {
            let video = MediaArchive.videoExtensions.contains(ext)
            let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? (video ? "video/mp4" : "audio/mpeg")
            return try archived(Attachment(name: name, kind: video ? .video : .audio, mime: mime, stored: id + "." + ext, size: data.count))
        }

        if imageExtensions.contains(ext) {
            guard let image = UIImage(data: data), let jpeg = resized(image).jpegData(compressionQuality: 0.82) else {
                throw FileError.unreadable(name)
            }
            let stored = id + ".jpg"
            try WorkspaceStore.write(jpeg, to: filesDir.appendingPathComponent(stored), compare: true)
            return try archived(Attachment(name: base + ".jpg", kind: .image, mime: "image/jpeg", stored: stored, size: jpeg.count))
        }
        if ext == "pdf" {
            guard PDFDocument(data: data) != nil else { throw FileError.unreadable(name) }
            let stored = id + ".pdf"
            try WorkspaceStore.write(data, to: filesDir.appendingPathComponent(stored), compare: true)
            return try archived(Attachment(name: name, kind: .pdf, mime: "application/pdf", stored: stored, size: data.count))
        }
        if DocumentEngine.extensions.contains(ext) {
            guard let text = Office.text(data, ext: ext) else { throw FileError.unreadable(name) }
            let bytes = Data(text.utf8)
            let stored = id + ".txt"
            try WorkspaceStore.write(bytes, to: filesDir.appendingPathComponent(stored), compare: true)
            return try archived(Attachment(name: name, kind: .text, mime: "text/plain", stored: stored, size: bytes.count))
        }
        if TextExtractor.unreadable.contains(ext) { throw FileError.unsupported(name) }
        // Bilinen metin uzantıları ya da içeriği metin olan her şey.
        guard textExtensions.contains(ext) || decode(data) != nil else { throw FileError.unsupported(name) }
        guard decode(data) != nil else { throw FileError.unreadable(name) }
        let stored = ext.isEmpty ? id : id + "." + ext
        try WorkspaceStore.write(data, to: filesDir.appendingPathComponent(stored), compare: true)
        return try archived(Attachment(name: name, kind: .text, mime: "text/plain", stored: stored, size: data.count))
    }

    static func remove(_ files: [Attachment]) {
        // Paylaşılan çalışma alanında diğer cihazların referansları henüz gelmemiş olabilir.
        guard !WorkspaceStore.shared.cloud else { return }
        for a in files where MediaArchive.entry(a.id) == nil { try? FileManager.default.removeItem(at: url(for: a)) }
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
        case .pdf: return data(for: a).flatMap { PDFDocument(data: $0)?.string }
        case .image: return MediaArchive.text(a.id, "ocr.txt")
        case .video, .audio: return MediaArchive.text(a.id, "transcript.txt")
        }
    }

    static func thumbnail(for a: Attachment) -> UIImage? {
        if a.kind == .video, let frame = MediaArchive.frames(a.id).first, let d = MediaArchive.frameData(a.id, frame) { return UIImage(data: d) }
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
    private var chatBytes: [UUID: Data] = [:]
    private var projectBytes: Data?
    var isBusy: Bool { runners.values.contains { $0.busy } }

    @discardableResult
    func refreshWorkspace() -> Bool {
        guard !isBusy, WorkspaceStore.shared.error == nil else { return false }
        guard WorkspaceStore.shared.cloud else { return loadError.isEmpty }
        loaded = false
        load()
        return loadError.isEmpty
    }

    private var dir: URL {
        FileStore.root.appendingPathComponent("conversations", isDirectory: true)
    }
    private var projectsFile: URL { FileStore.root.appendingPathComponent("projects.json") }
    private var legacyFile: URL { FileStore.root.appendingPathComponent("local-chat.json") }

    // MARK: Yükleme

    func load() {
        guard !loaded else { return }
        loaded = true
        guard WorkspaceStore.shared.error == nil else { loadError = WorkspaceStore.shared.error ?? "Çalışma alanı bağlı değil."; return }
        let fm = FileManager.default
        // A failed/temporarily unavailable provider listing must not erase the
        // last successfully loaded snapshot or make existing chats disappear.
        guard WorkspacePathGuard.existingChild("conversations", in: FileStore.root) != nil,
              let names = try? fm.contentsOfDirectory(atPath: dir.path) else {
            loadError = "Sohbet klasörü okunamadı. iCloud erişimini kontrol et ve yeniden oku."
            return
        }
        let oldProjects = projects
        let oldChats = Dictionary(conversations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let oldBytes = chatBytes
        var nextProjects: [Project] = [], nextChats: [Conversation] = []
        chatBytes = [:]; projectBytes = nil; projectsReadable = true
        var problems: [String] = []

        if fm.fileExists(atPath: projectsFile.path) {
            do { let bytes = try WorkspaceStore.read(projectsFile); nextProjects = try JSONDecoder().decode([Project].self, from: bytes); projectBytes = bytes }
            catch { nextProjects = oldProjects; projectsReadable = false; problems.append("Proje listesi okunamadı; üzerine yazılmayacak.") }
        }

        var skipped = 0
        for name in names where name.hasSuffix(".json") {
            do {
                let bytes = try WorkspaceStore.read(dir.appendingPathComponent(name))
                let c = try JSONDecoder().decode(Conversation.self, from: bytes)
                nextChats.append(c); chatBytes[c.id] = bytes
            } catch {
                skipped += 1
                // An iCloud placeholder may be temporarily unreadable. Keep
                // the old snapshot for this specific file, with the old CAS
                // bytes so a newer cloud version cannot be overwritten.
                if let id = UUID(uuidString: String(name.dropLast(5))),
                   let old = oldChats[id], let bytes = oldBytes[id] {
                    nextChats.append(old); chatBytes[id] = bytes
                }
            }
        }
        if skipped > 0 { problems.append("\(skipped) sohbet dosyası okunamadı; silinmedi ve üzerine yazılmayacak.") }

        // Publish a complete snapshot instead of momentarily removing the open chat.
        nextChats.sort { $0.id.uuidString < $1.id.uuidString }
        if projects != nextProjects { projects = nextProjects }
        if conversations.sorted(by: { $0.id.uuidString < $1.id.uuidString }) != nextChats { conversations = nextChats }
        if !WorkspaceStore.shared.cloud { migrateLegacyIfNeeded() }
        loadError = problems.joined(separator: " ")
        if problems.isEmpty && !WorkspaceStore.shared.cloud { sweepOrphans() }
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
        var used = Set(MediaArchive.entries().map { $0.attachment.stored })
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
    func newConversation(in projectID: UUID?) -> UUID? {
        guard WorkspaceStore.shared.error == nil else {
            loadError = "Sohbet oluşturulamadı: " + (WorkspaceStore.shared.error ?? "Çalışma alanı bağlı değil.")
            return nil
        }
        guard WorkspacePathGuard.existingChild("conversations", in: FileStore.root) != nil else {
            loadError = "Sohbet oluşturulamadı: sohbet klasörü erişilemiyor."
            return nil
        }
        if let projectID, project(projectID) == nil {
            loadError = "Sohbet oluşturulamadı: proje bulunamadı."
            return nil
        }
        var c = Conversation()
        c.projectID = projectID
        guard save(c) else { return nil }
        conversations.append(c)
        return c.id
    }

    func importArchive(_ items: [ChatImportCore.ImportChat]) -> (imported: Int, skipped: Int, failed: Int) {
        var known = Set(conversations.compactMap(\.importSourceID))
        var imported = 0, skipped = 0, failed = 0
        for item in items {
            guard !known.contains(item.sourceID) else { skipped += 1; continue }
            var c = Conversation()
            c.title = item.title; c.titled = true
            c.personalContext = false; c.importSourceID = item.sourceID
            c.messages = item.messages.map { ChatMessage(role: $0.role, text: $0.text, date: $0.date) }
            c.createdAt = item.messages.compactMap(\.date).min() ?? Date()
            c.updatedAt = item.messages.compactMap(\.date).max() ?? c.createdAt
            if save(c) { conversations.append(c); known.insert(item.sourceID); imported += 1 }
            else { failed += 1 }
        }
        return (imported, skipped, failed)
    }

    func update(_ id: UUID, _ change: (inout Conversation) -> Void) {
        _ = commitChat(id, change)
    }

    func commitChat(_ id: UUID, _ change: (inout Conversation) -> Void) -> Bool {
        guard let i = conversations.firstIndex(where: { $0.id == id }) else { return false }
        var c = conversations[i]
        change(&c)
        guard save(c) else { return false }
        conversations[i] = c
        return true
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
        do {
            try WorkspaceStore.remove(dir.appendingPathComponent("\(id.uuidString).json"), expected: chatBytes[id])
            chatBytes[id] = nil
            FileStore.remove(c.files + c.messages.flatMap { $0.attachments ?? [] })
            conversations.removeAll { $0.id == id }
        } catch { loadError = error.localizedDescription }
    }

    @discardableResult private func save(_ c: Conversation) -> Bool {
        do {
            let data = try JSONEncoder().encode(c)
            do {
                try WorkspaceStore.write(data, to: dir.appendingPathComponent("\(c.id.uuidString).json"), expected: chatBytes[c.id], compare: true)
            } catch {
                WorkspaceStore.recovery(data, name: "\(c.id.uuidString).json")
                throw error
            }
            chatBytes[c.id] = data
            return true
        } catch {
            loadError = "Sohbet kaydedilemedi: \(error.localizedDescription) (yerel kurtarma kopyası denenmiştir)."
            return false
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
        guard !conversations.contains(where: { $0.projectID == id }) else { return }
        if let p = project(id) { FileStore.remove(p.files) }
        projects.removeAll { $0.id == id }
        saveProjects()
    }

    private func saveProjects() {
        guard projectsReadable else { loadError = "Proje listesi okunamadığı için değişiklik kaydedilmedi."; return }
        do {
            let data = try JSONEncoder().encode(projects)
            do { try WorkspaceStore.write(data, to: projectsFile, expected: projectBytes, compare: true) }
            catch { WorkspaceStore.recovery(data, name: "projects.json"); throw error }
            projectBytes = data
        } catch { loadError = "Projeler kaydedilemedi: \(error.localizedDescription) (yerel kurtarma kopyası denenmiştir)." }
    }
}
