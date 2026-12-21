import SwiftUI
import UniformTypeIdentifiers

struct ChatImportView: View {
    @EnvironmentObject private var library: Library
    @State private var picking = false
    @State private var preview: ChatImportCore.Preview?
    @State private var status = ""
    var body: some View {
        Form {
            Section("ChatGPT dışa aktarımı") {
                Text("Dışa aktarma ZIP dosyasındaki conversations.json dosyasını seç. Aktif konuşma dalındaki kullanıcı ve asistan metinleri, tarihleriyle yerel çalışma alanına alınır. Diğer dallar, sistem talimatları, araç çıktıları ve ek dosyalar aktarılmaz.").font(.footnote)
                Button("conversations.json seç") { picking = true }
                Text("En çok 30 MB, 500 sohbet, 50.000 mesaj. İçe aktarma API çağrısı yapmaz; kişisel bağlam kapalı başlar. iCloud çalışma alanı seçilmişse kayıtlar orada tutulur.").font(.caption).foregroundStyle(.secondary)
            }
            if let p = preview {
                Section("Önizleme") {
                    Text("\(p.chats.count) sohbet · \(p.skipped) geçersiz/boş · \(p.omittedContent) atlanan içerik")
                    ForEach(Array(p.chats.prefix(12).enumerated()), id: \.offset) { entry in
                        Text(entry.element.title).lineLimit(2)
                    }
                    Button("Yerel geçmişe aktar") {
                        let r = library.importArchive(p.chats)
                        status = "\(r.imported) aktarıldı, \(r.skipped) zaten mevcut, \(r.failed) kaydedilemedi."
                        preview = nil
                    }.disabled(p.chats.isEmpty)
                    Button("Vazgeç", role: .cancel) { preview = nil }
                }
            }
            if !status.isEmpty { Text(status).font(.footnote) }
        }
        .navigationTitle("Geçmiş içe aktarma")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            preview = nil; status = ""
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                guard let size, size <= ChatImportCore.maxBytes else { throw ChatImportCore.Failure.limit }
                preview = try ChatImportCore.parse(Data(contentsOf: url))
            } catch { status = "Dosya okunamadı veya belirtilen biçim/sınırlar dışında: \(error.localizedDescription)" }
        }
    }
}
