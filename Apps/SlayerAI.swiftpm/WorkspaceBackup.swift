import Foundation
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

enum WorkspaceBackup {
    struct Entry: Codable, Equatable { let path: String; let bytes: Int64; let sha256: String }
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

    static func restore(source: URL, target: URL, active: URL) throws -> String {
        let dst = target.resolvingSymlinksInPath().standardizedFileURL.path
        let current = active.resolvingSymlinksInPath().standardizedFileURL.path
        guard dst != current, !dst.hasPrefix(current + "/") else { throw WorkspaceError("Etkin alanın dışında bir konum seç.") }
        let file = source.appendingPathComponent("backup-manifest.json")
        let info = try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? Int.max) <= 32_000_000
        else { throw WorkspaceError("Yedek listesi okunamadı.") }
        let expected = try JSONDecoder().decode(Manifest.self,from:Data(contentsOf:file))
        guard expected.version == 1, !expected.entries.isEmpty, expected.entries.count <= 20_000 else { throw WorkspaceError("Desteklenmeyen yedek.") }
        return try create(source:source,target:target,expected:expected)
    }

    static func create(source: URL, target: URL, expected: Manifest? = nil) throws -> String {
        let fm = FileManager.default
        let src = source.resolvingSymlinksInPath().standardizedFileURL
        let dst = target.resolvingSymlinksInPath().standardizedFileURL
        guard src.path != dst.path, !dst.path.hasPrefix(src.path + "/") else { throw WorkspaceError("Yedek hedefi çalışma alanının dışında olmalı.") }
        let name = (expected == nil ? "SlayerAI-backup-" : "Restore-") + UUID().uuidString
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
        if let expected {
            guard expected.entries == manifest.entries else { throw WorkspaceError("Dosya listesi, boyutu veya SHA-256 eşleşmedi. Geri yükleme durduruldu.") }
            let marker = staging.appendingPathComponent("workspace.json")
            if !fm.fileExists(atPath:marker.path) {
                try Data(#"{"version":1}"#.utf8).write(to:marker,options:.withoutOverwriting)
            }
            try fm.createDirectory(at:final,withIntermediateDirectories:false)
            do { try fm.moveItem(at:staging,to:final.appendingPathComponent("SlayerAI",isDirectory:true)) }
            catch { throw error }
            finished = true
            return "\(entries.count) dosya doğrulandı. Ayarlarda çalışma alanı olarak \(name)/SlayerAI klasörünü seçip uygulamayı yeniden aç."
        }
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
    @State private var restoring = false
    @State private var backup: URL?
    @State private var working = false
    @State private var status = ""
    var body: some View {
        Form {
            Section("Doğrulanan dosya kopyası") {
                Text("Sohbet, proje, bellek, medya ve görev dosyalarını seçtiğin ayrı klasöre kopyalar. Her dosyanın SHA-256 kontrolü yapılır. API anahtarları, cihaz izinleri, kullanım sayaçları ve dışarıdaki bağlı klasörler dahil değildir. Yedek özel veri içerir; yalnız güvendiğin konuma kaydet.")
                Text("Dosya bazlı kopyadır; başka cihazdaki eşzamanlı değişiklikler tek bir atomik anlık görüntü garantisi vermez. Sınır: 2 GB veya 20.000 dosya.").font(.caption).foregroundStyle(.secondary)
                Button("Yedek hedefi seç") { restoring = false; picking = true }
                    .disabled(working || WorkspaceStore.shared.error != nil)
            }
            Section("Yeni klasöre geri yükle") {
                Text("Yalnız kendi güvendiğin yedeği seç. Dosya listesi, boyut ve özetler doğrulanır. Etkin alan değişmez.").font(.footnote)
                Button("1. Yedek klasörünü seç") { restoring = true; backup = nil; picking = true }.disabled(working)
                if let backup {
                    Text(backup.lastPathComponent).font(.caption)
                    Button("2. Yeni kopyanın konumunu seç") { restoring = true; picking = true }.disabled(working)
                }
            }
            Section {
                if working { ProgressView("Dosyalar doğrulanıyor…") }
                if !status.isEmpty { Text(status).textSelection(.enabled).font(.footnote) }
            }
        }.navigationTitle("Çalışma alanı yedeği")
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                do {
                    let target = try result.get()
                    if restoring && backup == nil { backup = target; status = ""; return }
                    let restoreFrom = restoring ? backup : nil
                    let source = WorkspaceStore.shared.root
                    guard target.startAccessingSecurityScopedResource() else { throw WorkspaceError("Hedef klasöre erişim izni yok.") }
                    working = true; status = ""
                    Task {
                        let output = await Task.detached {
                            defer { target.stopAccessingSecurityScopedResource() }
                            do {
                                if let restoreFrom {
                                    guard restoreFrom.startAccessingSecurityScopedResource() else { throw WorkspaceError("Yedek klasörüne erişilemiyor.") }
                                    defer { restoreFrom.stopAccessingSecurityScopedResource() }
                                    return try WorkspaceBackup.restore(source: restoreFrom, target: target, active: source)
                                }
                                return try WorkspaceBackup.create(source: source, target: target)
                            }
                            catch { return "HATA: " + error.localizedDescription }
                        }.value
                        status = output; working = false
                    }
                } catch { status = "HATA: " + error.localizedDescription }
            }
    }
}
