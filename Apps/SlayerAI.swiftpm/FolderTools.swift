import Foundation

/// Kullanıcının eklediği klasörlerde okuma/yazma. Yol dışarı çıkamaz (".." ve sembolik bağlantı denetimi).
enum FolderTools {
    private static let lost = "HATA: Klasöre erişilemedi (erişim süresi dolmuş olabilir). Ayarlar › Klasörler'den klasörü yeniden ekle."

    private static func withRoot<T>(_ ref: FolderRef, _ body: (URL) -> T) -> T? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: ref.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        guard !stale else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return body(url)
    }

    private static func safeURL(root: URL, path: String) -> URL? {
        let parts = path.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." }
        guard !parts.contains("..") else { return nil }
        let base = root.resolvingSymlinksInPath()
        let target = parts.reduce(base) { $0.appendingPathComponent($1) }.resolvingSymlinksInPath()
        guard target.path == base.path || target.path.hasPrefix(base.path + "/") else { return nil }
        return target
    }

    static func list(_ ref: FolderRef, path: String) -> String {
        withRoot(ref) { root -> String in
            guard let dir = safeURL(root: root, path: path) else { return "HATA: Geçersiz yol." }
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles]) else {
                return "HATA: Klasör okunamadı: \(path.isEmpty ? ref.name : path)"
            }
            if items.isEmpty { return "(boş)" }
            let lines = items.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .prefix(300).map { u -> String in
                    let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                    if v?.isDirectory == true { return u.lastPathComponent + "/" }
                    return "\(u.lastPathComponent) · \(FileStore.sizeText(v?.fileSize ?? 0))"
                }
            return lines.joined(separator: "\n") + (items.count > 300 ? "\n[… \(items.count - 300) öğe daha]" : "")
        } ?? lost
    }

    static func read(_ ref: FolderRef, path: String, offset: Int) -> String {
        withRoot(ref) { root -> String in
            guard let url = safeURL(root: root, path: path) else { return "HATA: Geçersiz yol." }
            let ext = url.pathExtension.lowercased()
            if let hint = TextExtractor.hint(for: ext) { return "HATA: " + hint }
            if FileStore.imageExtensions.contains(ext) { return "HATA: Görseller metin olarak okunamaz." }
            if (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true,
               let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus,
               status == .notDownloaded {
                do { try FileManager.default.startDownloadingUbiquitousItem(at: url) }
                catch { return "HATA: iCloud indirme başlatılamadı: \(error.localizedDescription)" }
                return "HATA: iCloud indirmesi başlatıldı; dosya hazır olduğunda tekrar oku. Henüz okunmadı."
            }
            guard FileManager.default.fileExists(atPath: url.path) else { return "HATA: Dosya yok: \(path)" }
            var error: NSError?
            var extracted: String?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &error) { coordinated in
                extracted = TextExtractor.extract(url: coordinated)
            }
            if let error { return "HATA: Dosya koordinasyonu: \(error.localizedDescription)" }
            guard let text = extracted else {
                return "HATA: Dosya okunamadı (iCloud'da indirilmemiş ya da desteklenmeyen biçim olabilir)."
            }
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "HATA: Dosyada okunabilir metin yok." }
            return AssistantTools.slice(text, offset: offset, limit: 20_000, header: "\(ref.name)/\(path)")
        } ?? lost
    }

    static func analyzeTable(_ ref: FolderRef, path: String, arguments: [String: Any]) -> String {
        withRoot(ref) { root -> String in
            guard let url = safeURL(root: root, path: path), ["csv","tsv"].contains(url.pathExtension.lowercased()) else {
                return "HATA: Yalnız bağlı klasördeki .csv/.tsv dışa aktarımı desteklenir."
            }
            if (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true,
               let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus,
               status == .notDownloaded {
                do { try FileManager.default.startDownloadingUbiquitousItem(at: url) }
                catch { return "HATA: iCloud indirme başlatılamadı." }
                return "HATA: iCloud indirmesi başlatıldı; dosya hazır olunca tekrar dene."
            }
            var coordinatedError: NSError?
            var result = "HATA: Tablo okunamadı."
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinatedError) { file in
                do {
                    guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { return }
                    let handle = try FileHandle(forReadingFrom: file)
                    defer { try? handle.close() }
                    var data = Data()
                    while data.count <= TableTools.maxBytes {
                        guard let part = try handle.read(upToCount: min(65536, TableTools.maxBytes + 1 - data.count)), !part.isEmpty else { break }
                        data.append(part)
                    }
                    guard data.count <= TableTools.maxBytes else { result = "HATA: 8 MB sınırı aşıldı."; return }
                    guard let text = String(data: data, encoding: .utf8) else { result = "HATA: UTF-8 CSV/TSV gerekli."; return }
                    result = "\(ref.name)/\(path)\n" + TableTools.analyze(text, arguments)
                    if let range = result.range(of: "\nHATA: ") { result = String(result[range.upperBound...]); result = "HATA: " + result }
                } catch { result = "HATA: Tablo okuma başarısız: \(error.localizedDescription)" }
            }
            if let coordinatedError { return "HATA: Dosya koordinasyonu: \(coordinatedError.localizedDescription)" }
            return result
        } ?? lost
    }

    static func exists(_ ref: FolderRef, path: String) -> Bool {
        withRoot(ref) { root -> Bool in
            guard let url = safeURL(root: root, path: path) else { return false }
            return FileManager.default.fileExists(atPath: url.path)
        } ?? false
    }

    static func write(_ ref: FolderRef, path: String, content: String, overwrite: Bool) -> String {
        withRoot(ref) { root -> String in
            guard let url = safeURL(root: root, path: path), url.path != root.resolvingSymlinksInPath().path else { return "HATA: Geçersiz yol." }
            let ext = url.pathExtension.lowercased()
            guard FileStore.textExtensions.contains(ext) else {
                return "HATA: Yalnız metin biçimleri yazılır (.txt, .md, .csv, .json …). Numbers/Excel için .csv yaz; Numbers açar."
            }
            let data = Data(content.utf8)
            guard data.count <= 1_000_000 else { return "HATA: İçerik 1 MB'tan büyük." }
            let existed = FileManager.default.fileExists(atPath: url.path)
            if existed && !overwrite { return "HATA: Dosya zaten var. Üzerine yazmak için overwrite=true ver (ayrıca izin sorulur)." }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                var coordinationError: NSError?
                var writeError: Error?
                NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: overwrite ? .forReplacing : [], error: &coordinationError) { coordinated in
                    do { try data.write(to: coordinated, options: overwrite ? .atomic : .withoutOverwriting) }
                    catch { writeError = error }
                }
                if let coordinationError { throw coordinationError }
                if let writeError { throw writeError }
                return "Yazıldı: \(ref.name)/\(path) (\(FileStore.sizeText(data.count)))" + (existed ? " — mevcut dosyanın üzerine." : ".")
            } catch {
                return "HATA: Yazılamadı: \(error.localizedDescription)"
            }
        } ?? lost
    }
}
