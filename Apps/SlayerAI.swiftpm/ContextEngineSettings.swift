import SwiftUI

struct ContextEngineSettings: View {
    @AppStorage("slayer.history.size") private var size = 90_000
    @AppStorage(ContextCore.styleKey) private var style = "adaptive"
    @AppStorage(ContextCore.lengthKey) private var length = "balanced"
    @AppStorage(ContextCore.recallKey) private var recall = true
    @AppStorage(ContextCore.projectRecallKey) private var projectRecall = false

    var body: some View {
        Form {
            Section("İletişim") {
                Picker("Üslup", selection: $style) {
                    Text("Uyarlanabilir").tag("adaptive")
                    Text("Bilimsel").tag("scientific")
                    Text("Doğrudan").tag("direct")
                    Text("Gündelik").tag("casual")
                }
                Picker("API adımı başına çıktı sınırı", selection: $length) {
                    Text("Kısa · 3000 token").tag("short")
                    Text("Dengeli · 8000 token").tag("balanced")
                    Text("Uzun · 12000 token").tag("long")
                }
                Text("Her ana model çağrısında bu azami değer istenir; düşünme tokenları da dahil olabilir. Bir araç döngüsünün toplamı daha yüksek olabilir. Sağlayıcı kendi sınırlarını uygular.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Geçmiş") {
                Picker("Yakın geçmiş bütçesi", selection: $size) {
                    Text("Ekonomik · 30 bin").tag(30_000)
                    Text("Dengeli · 90 bin").tag(90_000)
                    Text("Geniş · 180 bin").tag(180_000)
                    Text("Çok geniş · 320 bin").tag(320_000)
                }
                Text("Yaklaşık karakter bütçesi. Ekler de yer tutar. Daha geniş geçmiş daha fazla ücret doğurabilir ve modelin sınırını aşabilir.").font(.caption).foregroundStyle(.secondary)
                Toggle("Uzun sohbetten ilgili eski mesajları getir", isOn: $recall)
                Toggle("Aynı projedeki diğer sohbetlerden otomatik bağlam getir", isOn: $projectRecall)
                Text("Açılırsa ilgili eski kullanıcı sözleri seçili model sağlayıcısına gönderilir. Başka projeler ve kişisel bağlamı kapalı sohbetler otomatik aramaya dahil edilmez. Sohbet üstündeki beyin simgesi o sohbetin profil ve bellek kullanımını kapatır; sohbet kaydı veya API paylaşımının tamamı kapanmaz.").font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle("Bağlam ve iletişim")
    }
}

struct CapabilityDashboard: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var app: AppState
    @State private var report = ""
    var body: some View {
        List {
            Section("Etkin araçlar") {
                Text(report).font(.footnote).textSelection(.enabled)
                Button("Yenile") { refresh() }
            }
            Section("Durum") {
                Text("Bu liste cihaz ayarlarından okunur, canlı dış servis testi değildir. Sistem denetimi yerel örnekleri çalıştırır; gerçek TestFlight, iCloud ve donanım davranışı ayrı test gerektirir.").font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle("Yetenek merkezi").onAppear { refresh() }
    }
    private func refresh() {
        var conv: Conversation?
        if case .chat(let id)? = app.route { conv = library.conversation(id) }
        let p = conv?.projectID
        var names = AssistantTools.definitions(settings: ToolSettings.current, hasFiles: !(conv?.files.isEmpty ?? true), inProject: p != nil && library.chats(in: p).count > 1, folders: FolderStore.shared.folders.map(\.name)).map(\.name)
        if conv?.personalContext == false { names.removeAll { $0.hasPrefix("memory_") || ["search_chats","search_all_chats","media_search","media_read"].contains($0) } }
        report = CapabilityCore.report(names: names, model: AssistantAI.engine.model, memory: conv?.personalContext == false ? "Bu sohbette kapalı" : MemoryStore.status)
    }
}
