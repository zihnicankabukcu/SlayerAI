import Foundation

/// The assistant can request one exact visible key. Only the settings screen
/// can construct a workspace-wide deletion. Never use a model string as a path.
struct MemoryDeletion: Sendable {
    enum Target: Sendable {
        case record(String, UUID?)
        case all
        func matches(_ note: MemoryStore.Note) -> Bool {
            switch self {
            case let .record(key, project): return note.key == key && note.projectID == project
            case .all: return true
            }
        }

        static func forChat(key: String, scope: String, project: UUID?) throws -> Target {
            let key = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty, key.count <= 80,
                  key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
            else { throw WorkspaceError("Tam bir hafıza anahtarı gerekiyor.") }
            if scope == "global" { return .record(key, nil) }
            if scope == "project", let project { return .record(key, project) }
            throw WorkspaceError("Kayıt kapsamı geçersiz. Önce hafızada ara.")
        }
    }

    private struct Revision: Equatable, Sendable {
        let url: URL
        let bytes: Data
        let scopeKey: String
        let date: Date
    }

    private let target: Target
    private let revisions: [Revision]
    private let workspace: URL
    private var count: Int { Set(revisions.map(\.scopeKey)).count }
    func message(projectName: (UUID) -> String?) -> String {
        let name: String
        switch target {
        case .all: name = "Genel ve tüm projelerdeki \(count) kayıt"
        case let .record(key, project):
            if let project {
                let label = projectName(project) ?? "Proje"
                name = "\(key) · \(label) · \(project.uuidString.prefix(8))"
            } else {
                name = key + " · Genel"
            }
        }
        return "\(name)\n\(revisions.count) sürüm etkin çalışma alanından kalıcı olarak silinecek. Bu işlem geri alınamaz. Sohbet geçmişi, profil metni ve dosyalar korunur."
    }

    private static func scan(in workspace: URL, target: Target) throws -> [Revision] {
        guard let root = WorkspacePathGuard.existingChild("memory", in: workspace) else {
            throw WorkspaceError("Hafıza klasörü erişilemiyor.")
        }
        var folders = [root]
        for group in MemoryStore.Category.allCases {
            guard let child = WorkspacePathGuard.existingChild(group.folder, in: root) else {
                throw WorkspaceError("Hafıza klasörleri eksik veya erişilemiyor.")
            }
            folders.append(child)
        }
        var result: [Revision] = []
        for folder in folders {
            for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
                if url.lastPathComponent.hasSuffix(".json.icloud") {
                    throw WorkspaceError("Bazı sürümler indirilmemiş. iCloud hafıza klasörünü indir ve tekrar dene.")
                }
                guard url.pathExtension == "json", !url.lastPathComponent.hasPrefix(".") else { continue }
                let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
                guard attrs[.type] as? FileAttributeType == .typeRegular,
                      let size = attrs[.size] as? NSNumber, size.intValue <= 40_000 else {
                    throw WorkspaceError("Beklenmeyen hafıza dosyası. Klasörü kontrol et.")
                }
                let bytes = try Data(contentsOf: url)
                let note = try JSONDecoder().decode(MemoryStore.Note.self, from: bytes)
                guard target.matches(note) else { continue }
                guard NSFileVersion.unresolvedConflictVersionsOfItem(at: url)?.isEmpty != false else {
                    throw WorkspaceError("iCloud çakışması var. Dosyaları kontrol et.")
                }
                result.append(Revision(url: url, bytes: bytes, scopeKey: note.scopeKey, date: note.date))
            }
        }
        return result.sorted { $0.date == $1.date ? $0.url.path < $1.url.path : $0.date < $1.date }
    }

    static func prepare(_ target: Target, in workspace: URL = WorkspaceStore.shared.root) throws -> Self {
        var snapshot: Result<[Revision], Error>?
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: workspace, options: [], error: &error) { root in
            snapshot = Result { try scan(in: root, target: target) }
        }
        if let error { throw error }
        guard let entries = try snapshot?.get(), !entries.isEmpty else {
            throw WorkspaceError("Bu kapsamda kayıt bulunamadı. Hafızayı yenile.")
        }
        return Self(target: target, revisions: entries, workspace: workspace)
    }

    func commit() throws {
        var error: NSError?
        var failure: Error?
        var removed = 0
        NSFileCoordinator().coordinate(writingItemAt: workspace, options: [], error: &error) { root in
            do {
                // Compare every revision, including legacy flat files, before deleting any.
                guard try Self.scan(in: root, target: target) == revisions else {
                    throw WorkspaceError("Hafıza değişti. Yenile ve silmeyi yeniden onayla.")
                }
                for item in revisions {
                    try FileManager.default.removeItem(at: item.url)
                    removed += 1
                }
                guard try Self.scan(in: root, target: target).isEmpty else {
                    throw WorkspaceError("Hafızada yeni bir sürüm bulundu.")
                }
            } catch { failure = error }
        }
        if let problem = failure ?? error {
            if removed > 0 { throw WorkspaceError("\(removed) sürüm silindi. Tam silme doğrulanamadı. Yenile ve kalan sürümleri kontrol et.") }
            throw problem
        }
        guard removed == revisions.count else { throw WorkspaceError("Silme doğrulanamadı.") }
    }
}
