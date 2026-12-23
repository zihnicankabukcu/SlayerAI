import Foundation

/// Scope deletion to the selected archive UUID. Do not follow paths from
/// OCR/frame manifests or remove files/ copies used by chats and projects.
enum MediaDeletion {
    enum Failure: LocalizedError {
        case unsafe, changed
        var errorDescription: String? {
            switch self {
            case .unsafe: return "Medya yolu güvenli değil. Dosyaları kontrol et."
            case .changed: return "Kayıt değişmiş veya iCloud çakışması var. Arşivi yenile."
            }
        }
    }

    static func remove(in root: URL, id: UUID, category: String, file: String,
                       expectedSize: Int, validateIndex: (Data) throws -> Bool) throws {
        let stem = id.uuidString
        let ext = (file as NSString).pathExtension
        guard ["Photos", "Videos", "Audio", "Documents"].contains(category),
              file == stem + (ext.isEmpty ? "" : "." + ext),
              ext.count <= 12, ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              let directory = WorkspacePathGuard.existingChild(category, in: root),
              let analyses = WorkspacePathGuard.existingChild("Analysis", in: root),
              let indices = WorkspacePathGuard.existingChild("Index", in: root) else { throw Failure.unsafe }

        let fm = FileManager.default
        let index = indices.appendingPathComponent(stem + ".json")
        let original = directory.appendingPathComponent(file)
        func checkedSize(_ url: URL) throws -> Int {
            let info = try fm.attributesOfItem(atPath: url.path)
            guard info[.type] as? FileAttributeType == .typeRegular,
                  let bytes = info[.size] as? NSNumber else { throw Failure.unsafe }
            #if canImport(Darwin)
            if let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty {
                throw Failure.changed
            }
            #endif
            return bytes.intValue
        }
        _ = try checkedSize(index)
        guard try validateIndex(Data(contentsOf: index)) else { throw Failure.changed }
        let names = try fm.contentsOfDirectory(atPath: directory.path)
        let contents = try fm.contentsOfDirectory(at: analyses, includingPropertiesForKeys: nil)
        guard !names.contains("." + file + ".icloud"),
              !contents.contains(where: { $0.lastPathComponent.hasPrefix("." + stem + "-") && $0.pathExtension == "icloud" })
        else { throw Failure.changed }
        let files = contents.filter { $0.lastPathComponent.hasPrefix(stem + "-") }
        for url in files { _ = try checkedSize(url) }
        let hasOriginal = names.contains(file)
        if hasOriginal, try checkedSize(original) != expectedSize { throw Failure.changed }
        // Keep the index until all associated files are gone so a partial
        // failure remains visible and can be retried.
        for url in files { try fm.removeItem(at: url) }
        if hasOriginal { try fm.removeItem(at: original) }
        try fm.removeItem(at: index)
    }
}
