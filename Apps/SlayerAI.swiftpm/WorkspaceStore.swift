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
                        for name in ["conversations", "files", "projects.json", "local-chat.json", "memory", "profile.txt", "personality.txt"] {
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
                for name in ["conversations", "files", "memory"] {
                    let dir = folder.appendingPathComponent(name, isDirectory: true)
                    if !fm.fileExists(atPath: dir.path) { try fm.createDirectory(at: dir, withIntermediateDirectories: false) }
                    guard dir.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().appendingPathComponent(name).path else { throw WorkspaceError("Klasör bağlantısı güvenli değil: \(name)") }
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

/// Independent version files avoid two devices overwriting one memory record.
/// Each key has a newest version; older versions remain readable in Files.
enum MemoryStore {
    struct Note: Codable {
        var key: String
        var value: String
        var date: Date
        var id: UUID
        var source: String
    }

    static var enabled: Bool { WorkspaceStore.shared.cloud && WorkspaceStore.shared.error == nil }
    private static var dir: URL { WorkspaceStore.shared.root.appendingPathComponent("memory", isDirectory: true) }

    private static func versions() -> [Note] {
        guard enabled, dir.resolvingSymlinksInPath().path == WorkspaceStore.shared.root.resolvingSymlinksInPath().appendingPathComponent("memory").path else { return [] }
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])) ?? []
        return urls.filter { u in
            guard let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
            return u.pathExtension == "json" && v.isRegularFile == true && v.isSymbolicLink != true
        }.compactMap { u in
            guard let data = try? WorkspaceStore.read(u), data.count <= 40_000 else { return nil }
            return try? JSONDecoder().decode(Note.self, from: data)
        }.sorted { a, b in a.date == b.date ? a.id.uuidString > b.id.uuidString : a.date > b.date }
    }

    static func notes() -> [Note] {
        var seen = Set<String>()
        return versions().filter { seen.insert($0.key).inserted }
    }

    static func recall(_ query: String, budget: Int = 10_000) -> String {
        let tokens = query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { $0.count >= 3 }.map(String.init)
        func score(_ n: Note) -> Int {
            let text = (n.key + " " + n.value).lowercased()
            return tokens.filter { text.contains($0) }.count * 3 + (n.key.hasPrefix("profile-") || n.key.hasPrefix("preference-") ? 2 : 0)
        }
        let sorted = notes().sorted { a,b in score(a) == score(b) ? a.date > b.date : score(a) > score(b) }
        var result = ""
        for note in sorted.prefix(20) {
            let line = "[\(note.key) | \(ISO8601DateFormatter().string(from: note.date)) | \(note.source)] \(note.value)\n"
            guard result.count + line.count <= budget else { continue }
            result += line
        }
        return result
    }

    static func write(key: String, value: String, source: String) -> String {
        guard enabled, dir.resolvingSymlinksInPath().path == WorkspaceStore.shared.root.resolvingSymlinksInPath().appendingPathComponent("memory").path else { return "HATA: iCloud hafızası bağlı değil." }
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty, k.count <= 80, k.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              !v.isEmpty, v.utf8.count <= 12_000 else { return "HATA: Anahtar 1–80 ASCII harf/rakam/-/_; değer 1–12000 bayt olmalı." }
        if notes().first(where: { $0.key == k })?.value == v { return "Hafıza zaten güncel: \(k)." }
        let n = Note(key: k, value: v, date: Date(), id: UUID(), source: source)
        do {
            let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try WorkspaceStore.write(try enc.encode(n), to: dir.appendingPathComponent(n.id.uuidString + ".json"), compare: true)
            return "Hafıza kaydedildi: \(k) (önceki sürümler korunur)."
        } catch { return "HATA: Hafıza kaydedilemedi: \(error.localizedDescription)" }
    }
}
