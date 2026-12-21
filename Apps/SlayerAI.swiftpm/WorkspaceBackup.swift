import Foundation
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

enum WorkspaceBackup {
    struct Entry: Codable { let path: String; let bytes: Int64; let sha256: String }
    struct Manifest: Codable { let version: Int; let date: Date; let entries: [Entry] }
    private static let roots = ["workspace.json", "conversations", "files", "projects.json", "local-chat.json", "memory", "Media", "Agents", "profile.txt", "personality.txt"]

    static func hash(_ url: URL) throws -> (Int64, String) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var h = SHA256()
        var size: Int64 = 0
        while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
            h.update(data: data); size += Int64(data.count)
        }
        return (size, h.finalize().map { String(format: "%02x", $0) }.joined())
    }

    static func create(source: URL, target: URL) throws -> String {
        let fm = FileManager.default
        let src = source.resolvingSymlinksInPath().standardizedFileURL
        let dst = target.resolvingSymlinksInPath().standardizedFileURL
        guard src.path != dst.path, !dst.path.hasPrefix(src.path + "/") else { throw WorkspaceError("Yedek hedefi çalışma alanının dışında olmalı.") }
        let name = "SlayerAI-backup-" + UUID().uuidString
        let staging = dst.appendingPathComponent("." + name, isDirectory: true)
        let final = dst.appendingPathComponent(name, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        var finished = false
        defer { if !finished { try? fm.removeItem(at: staging) } }
        var entries: [Entry] = []
        var total: Int64 = 0

        func copy(_ item: URL, _ relative: String) throws {
            try Task.checkCancellation()
            let info = try item.resourceValues(forKeys: [.isRegularFileKey,.isDirectoryKey,.isSymbolicLinkKey,.fileSizeKey])
            guard info.isSymbolicLink != true, item.resolvingSymlinksInPath().path.hasPrefix(src.path + "/") else { throw WorkspaceError("Beklenmeyen bağlantı: " + relative) }
            let dest = staging.appendingPathComponent(relative)
            if info.isDirectory == true {
                try fm.createDirectory(at: dest, withIntermediateDirectories: false)
                for child in try fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil) {
                    try copy(child, relative + "/" + child.lastPathComponent)
                }
                return
            }
            guard info.isRegularFile == true, entries.count < 20_000, total + Int64(info.fileSize ?? 0) <= 2_000_000_000 else { throw WorkspaceError("Yedek sınırı veya desteklenmeyen öğe: " + relative) }
            var result: Result<Entry, Error>?
            var coordination: NSError?
            NSFileCoordinator().coordinate(readingItemAt: item, options: [], error: &coordination) { coordinated in
                result = Result {
                    let current = try coordinated.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
                    guard current.isRegularFile == true, current.isSymbolicLink != true,
                          let bytes = current.fileSize, total + Int64(bytes) <= 2_000_000_000 else { throw WorkspaceError("Dosya sınırı aşıldı veya dosya değişti.") }
                    let before = try hash(coordinated)
                    try fm.copyItem(at: coordinated, to: dest)
                    let after = try hash(dest)
                    guard before.0 == after.0, before.1 == after.1 else { throw WorkspaceError("Yedek doğrulanamadı: " + relative) }
                    return Entry(path: relative, bytes: after.0, sha256: after.1)
                }
            }
            if let coordination { throw coordination }
            guard let result else { throw WorkspaceError("Yedekleme koordinasyonu başarısız.") }
            let entry = try result.get()
            entries.append(entry); total += entry.bytes
        }

        for root in roots {
            let item = src.appendingPathComponent(root)
            if fm.fileExists(atPath: item.path) { try copy(item, root) }
        }
        guard !entries.isEmpty else { throw WorkspaceError("Yedeklenecek dosya bulunamadı.") }
        let manifest = Manifest(version: 1, date: Date(), entries: entries.sorted { $0.path < $1.path })
        let data = try JSONEncoder().encode(manifest)
        let manifestURL = staging.appendingPathComponent("backup-manifest.json")
        try data.write(to: manifestURL, options: .atomic)
        guard try Data(contentsOf: manifestURL) == data else { throw WorkspaceError("Manifest doğrulanamadı.") }
        try fm.moveItem(at: staging, to: final)
        finished = true
        return "\(name) · \(entries.count) dosya · \(total) bayt · SHA-256 eşleşti"
    }
}

struct WorkspaceBackupView: View {
    @State private var picking = false
    @State private var working = false
    @State private var status = ""
    var body: some View {
        Form {
            Section("Doğrulanan dosya kopyası") {
                Text("Sohbet, proje, bellek, medya ve görev dosyalarını seçtiğin ayrı klasöre kopyalar. Her dosyanın SHA-256 kontrolü yapılır. API anahtarları, cihaz izinleri, kullanım sayaçları ve dışarıdaki bağlı klasörler dahil değildir. Yedek özel veri içerir; yalnız güvendiğin konuma kaydet.")
                Text("Dosya bazlı kopyadır; başka cihazdaki eşzamanlı değişiklikler tek bir atomik anlık görüntü garantisi vermez. Geri yükleme otomasyonu yok. Sınır: 2 GB veya 20.000 dosya.").font(.caption).foregroundStyle(.secondary)
                Button(working ? "Yedekleniyor…" : "Yedek hedefi seç") { picking = true }
                    .disabled(working || WorkspaceStore.shared.error != nil)
                if !status.isEmpty { Text(status).textSelection(.enabled).font(.footnote) }
            }
        }.navigationTitle("Çalışma alanı yedeği")
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                do {
                    let target = try result.get()
                    let source = WorkspaceStore.shared.root
                    guard target.startAccessingSecurityScopedResource() else { throw WorkspaceError("Hedef klasöre erişim izni yok.") }
                    working = true; status = ""
                    Task {
                        let output = await Task.detached {
                            defer { target.stopAccessingSecurityScopedResource() }
                            do { return try WorkspaceBackup.create(source: source, target: target) }
                            catch { return "HATA: " + error.localizedDescription }
                        }.value
                        status = output; working = false
                    }
                } catch { status = "HATA: " + error.localizedDescription }
            }
    }
}
