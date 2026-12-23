import Foundation
import SwiftUI
import Security
import SlayerKit

struct RunnerConfig {
    let endpoint: URL
    let token: String
}
enum RunnerConnection {
    private static let endpointKey = "slayer.runner.endpoint"
    private static let service = "com.zihnicankabukcu.slayerai.runner"
    static var endpointText: String { UserDefaults.standard.string(forKey: endpointKey) ?? "" }
    private static var key: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "token"]
    }
    static func validatedURL(_ raw: String) -> URL? {
        guard let c = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https", let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path.isEmpty || c.path == "/" else { return nil }
        return c.url
    }
    static var config: RunnerConfig? {
        guard let url = validatedURL(endpointText) else { return nil }
        var q = key
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var raw: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &raw) == errSecSuccess,
              let data = raw as? Data, let token = String(data: data, encoding: .utf8), token.utf8.count >= 32 else { return nil }
        return RunnerConfig(endpoint: url, token: token)
    }
    static func save(endpoint: String, token: String) throws {
        guard let url = validatedURL(endpoint), (32...512).contains(token.utf8.count),
              token.utf8.allSatisfy({ $0 >= 33 && $0 <= 126 }) else { throw RunnerError("HTTPS kök adresi ve 32–512 ASCII karakterli token gerekli.") }
        let data = Data(token.utf8)
        let status = SecItemUpdate(key as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = key
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw RunnerError("Token Keychain'e yazılamadı.") }
        } else if status != errSecSuccess { throw RunnerError("Token Keychain'e yazılamadı.") }
        UserDefaults.standard.set(url.absoluteString, forKey: endpointKey)
    }
    static func disconnect() {
        UserDefaults.standard.removeObject(forKey: endpointKey)
        SecItemDelete(key as CFDictionary)
    }
}
struct RunnerError: LocalizedError {
    let text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}
final class RunnerNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
struct RunnerJob: Codable, Identifiable {
    let id: String
    let state: String
    let created: Double
    let not_before: Double?
    let updated: Double
    let output: String?
    let exit_code: Int?
    var label: String {
        switch state {
        case "queued": return "Sırada"
        case "running": return "Çalışıyor"
        case "succeeded": return "Tamamlandı"
        case "failed": return "Başarısız"
        case "interrupted": return "Kesildi"
        case "cancelled": return "İptal edildi"
        case "timed_out": return "Zaman aşımı"
        default: return state
        }
    }
    var settled: Bool { ["succeeded","failed","cancelled","interrupted","timed_out"].contains(state) }
}
private struct RunnerJobList: Codable { let jobs: [RunnerJob] }
private struct RunnerHealth: Codable { let ready: Bool; let `protocol`: Int; let timeout_seconds: Int }

enum RunnerAPI {
    static func validID(_ id: String) -> Bool {
        id.utf8.count == 32 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    static func request(_ config: RunnerConfig, path: String, method: String = "GET", body: [String: String]? = nil) async throws -> Data {
        let url = path.split(separator: "/").reduce(config.endpoint.appendingPathComponent("v1")) { $0.appendingPathComponent(String($1)) }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("Bearer " + config.token, forHTTPHeaderField: "Authorization")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let conf = URLSessionConfiguration.ephemeral
        conf.timeoutIntervalForRequest = 20
        conf.timeoutIntervalForResource = 30
        let session = URLSession(configuration: conf, delegate: RunnerNoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count <= 1_000_000 else {
            throw RunnerError("Sunucu isteği başarısız: HTTP " + String((response as? HTTPURLResponse)?.statusCode ?? 0))
        }
        return data
    }
    static func check(_ config: RunnerConfig) async throws -> String {
        let h = try JSONDecoder().decode(RunnerHealth.self, from: await request(config,path: "health"))
        guard h.`protocol` == 1, h.ready else { throw RunnerError("Sunucuda Docker çalışma ortamı hazır değil veya protokol uyumsuz.") }
        return "Python sunucusu hazır · süre sınırı \(h.timeout_seconds) sn"
    }
    static func jobs(_ config: RunnerConfig) async throws -> [RunnerJob] {
        try JSONDecoder().decode(RunnerJobList.self, from: await request(config,path: "jobs")).jobs
    }
    static func job(_ config: RunnerConfig, id: String, cancel: Bool = false) async throws -> RunnerJob {
        guard validID(id) else { throw RunnerError("Geçersiz görev ID.") }
        return try JSONDecoder().decode(RunnerJob.self, from: await request(config,path:"jobs/"+id+(cancel ? "/cancel" : ""),method:cancel ? "POST" : "GET"))
    }
    static func delete(_ config: RunnerConfig,id: String) async throws {
        guard validID(id) else { throw RunnerError("Geçersiz görev ID.") }
        _ = try await request(config,path:"jobs/"+id,method:"DELETE")
    }
    static func submit(_ config: RunnerConfig,code: String,id: String,delay: Int = 0) async throws -> RunnerJob {
        guard validID(id), !code.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,code.utf8.count <= 32768 else { throw RunnerError("Python kodu 1–32768 bayt olmalı.") }
        var payload = ["code": code, "request_id": id]
        if delay > 0 { payload["delay_seconds"] = String(delay) }
        let bytes = try await request(config, path: delay > 0 ? "scheduled" : "jobs", method: "POST", body: payload)
        let job = try JSONDecoder().decode(RunnerJob.self, from: bytes)
        guard job.id == id, delay == 0 || (job.not_before ?? 0) > 0 else { throw RunnerError("Görev kaydı doğrulanamadı.") }
        return job
    }
    static func schedule(_ job: RunnerJob) -> String {
        guard let date = job.not_before, date > 0, job.state == "queued" else { return "" }
        return " · En erken " + Date(timeIntervalSince1970: date).formatted(date: .abbreviated, time: .standard)
    }
    static func describe(_ job: RunnerJob) -> String {
        "Görev ID: \(job.id) · durum: \(job.state)\(schedule(job)) · exit: \(job.exit_code.map { String($0) } ?? "-")\n" + String((job.output ?? "").prefix(30000))
    }
}

enum RunnerTools {
    static let definitions: [AITool] = [
        AITool(name:"python_run",description:"Onaylı Python 3.12 kodunu özel bağlı sunucuda izole görev olarak başlatır. Sadece standard library, ağ/dosya paylaşımı yok. Kod sunucuya gönderilir. Görev ID döner; sonucu python_status ile kontrol et; queued/running tamamlandı demek değil.",schema:#"{"type":"object","properties":{"delay_seconds":{"type":"integer","minimum":1,"maximum":604800,"description":"Yalnız açık geciktirme talebinde. Sunucu kabulünden itibaren saniye. Eski sunucuda anında tekrar gönderme."},"code":{"type":"string","description":"Tam Python kaynak kodu, en çok 32768 UTF-8 bayt"}},"required":["code"]}"#),
        AITool(name:"python_status",description:"Önceki Python görevinin gerçek durumunu ve çıktısını ID ile getir. Kullanıcı sonucu istediğinde çağır.",schema:#"{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}"#),
        AITool(name:"python_cancel",description:"Kullanıcı isterse bekleyen/çalışan Python görevinin iptalini iste.",schema:#"{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}"#)
    ]
    static func run(_ name:String,_ args:[String:Any],config:RunnerConfig?) async -> String {
        guard let config else { return "HATA: Python sunucusu bağlı değil. Ayarlar > Python sunucusu." }
        if name == "python_run" {
            let id = UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
            do {
                var delay = 0
                if let raw = args["delay_seconds"] {
                    guard let seconds = Int(String(describing: raw)), (1...604800).contains(seconds) else { return "HATA: Geçersiz gecikme." }
                    delay = seconds
                }
                let job = try await RunnerAPI.submit(config,code:args["code"] as? String ?? "",id:id,delay:delay)
                if delay > 0 { return RunnerAPI.describe(job) }
                // Small bounded poll; server continues independently after app stops.
                if job.settled { return RunnerAPI.describe(job) }
                for _ in 0..<3 {
                    try await Task.sleep(nanoseconds:1_000_000_000)
                    let latest = try await RunnerAPI.job(config,id:id)
                    if latest.settled { return RunnerAPI.describe(latest) }
                }
                return "Görev sunucuda kabul edildi: \(id). Henüz tamamlanmadı; gerektiğinde python_status kullan veya Ayarlar > Python sunucusundan izle."
            } catch { return "HATA: \(error.localizedDescription). Görev ID \(id); teslim belirsizse durumunu kontrol et, yeniden başlatma." }
        }
        do {
            let job = try await RunnerAPI.job(config,id:args["id"] as? String ?? "",cancel:name == "python_cancel")
            return RunnerAPI.describe(job)
        } catch { return "HATA: " + error.localizedDescription }
    }
}

struct RunnerSettingsView: View {
    @Environment(\.scenePhase) private var phase
    @State private var monitor = false
    @State private var refreshed: Date?
    @State private var endpoint = RunnerConnection.endpointText
    @State private var token = ""
    @State private var status = ""
    @State private var jobs: [RunnerJob] = []
    @State private var selected: RunnerJob?
    @State private var connected = RunnerConnection.config != nil
    @State private var busy = false
    var body: some View {
        Form {
            Section("Özel HTTPS bağlantısı") {
                TextField("https://runner.example.com",text:$endpoint).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Yeni sunucu tokenı",text:$token).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Bağlantıyı kaydet") {
                    do { try RunnerConnection.save(endpoint:endpoint,token:token); token=""; monitor=false; refreshed=nil; connected=true; jobs=[]; status="Kaydedildi; bağlantıyı test et." }
                    catch { status=error.localizedDescription }
                }.disabled(token.isEmpty || busy)
                Button("Bağlantıyı test et ve görevleri yenile") { refresh() }.disabled(!connected || busy)
                Button("Bağlantıyı kaldır",role:.destructive) {
                    RunnerConnection.disconnect(); connected=false; monitor=false; refreshed=nil; jobs=[]; status="Bağlantı kaldırıldı. Sunucudaki işler silinmedi."
                }.disabled(!connected || busy)
                Text(status).font(.footnote)
            }
            Section("Sunucu görevleri") {
                if connected {
                    Toggle("Ekran açıkken takip et",isOn:$monitor)
                    if let refreshed {
                        Text("\(jobs.filter { !$0.settled }.count) bekleyen · Son kontrol \(refreshed.formatted(date:.omitted,time:.standard))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("Takip açıkken her 15 saniyede bir kayıtlı sunucudan durum alınır. Yeni görev başlatılmaz.").font(.caption).foregroundStyle(.secondary)
                }
                if jobs.isEmpty { Text("Görev yok veya henüz liste yüklenmedi.").foregroundStyle(.secondary) }
                ForEach(jobs) { item in
                    Button { detail(item) } label: {
                        VStack(alignment:.leading) {
                            Label(item.label,systemImage:item.settled ? (item.state == "succeeded" ? "checkmark.circle" : "exclamationmark.circle") : "clock")
                                .font(.headline)
                            Text(item.id).font(.caption.monospaced())
                            Text(Date(timeIntervalSince1970:item.created).formatted()).font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(busy)
                }
            }
            Section { Text("Bu özellik ayrı bir Python sunucusu gerektirir. Kod yalnız açık onayla gönderilir. iPad kapalıyken görev sunucu çalıştığı sürece devam eder. Dosyaların veya iCloud arşivin kendiliğinden sunucuya aktarılmaz.") }
        }
        .navigationTitle("Python sunucusu")
        .task(id:monitor && phase == .active && selected == nil) {
            while monitor && phase == .active && selected == nil && !Task.isCancelled {
                if !busy,let config = RunnerConnection.config {
                    busy = true
                    do {
                        let response = try await RunnerAPI.jobs(config)
                        if !Task.isCancelled { jobs = response; refreshed = Date(); status = "Görevler güncel." }
                    } catch {
                        if !Task.isCancelled { status = error.localizedDescription; monitor = false }
                    }
                    busy = false
                }
                do { try await Task.sleep(for:.seconds(15)) } catch { return }
            }
        }
        .sheet(item:$selected) { job in
            RunnerJobScreen(job:job, follow:monitor) { update in
                if let update {
                    if let index = jobs.firstIndex(where:{ $0.id == update.id }) { jobs[index] = update }
                } else { jobs.removeAll { $0.id == job.id } }
            }
        }
    }
    private func refresh() {
        guard let c=RunnerConnection.config else { return }
        busy=true
        Task { defer { busy=false }; do { status=try await RunnerAPI.check(c); jobs=try await RunnerAPI.jobs(c); refreshed = Date() } catch { status=error.localizedDescription } }
    }
    private func detail(_ job:RunnerJob) {
        guard let c=RunnerConnection.config else { return }
        busy=true
        Task { defer { busy=false }; do {
            let response = try await RunnerAPI.job(c,id:job.id)
            guard response.id == job.id else { throw RunnerError("Görev kimliği eşleşmedi.") }
            selected=response
        } catch { status=error.localizedDescription } }
    }
}

private struct RunnerJobScreen: View {
    @State var job: RunnerJob
    @State var follow: Bool
    let changed: (RunnerJob?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var busy = false
    @State private var failure = ""
    @State private var deleting = false
    @State private var stopping = false
    @State private var server = RunnerConnection.endpointText

    var body: some View {
        NavigationStack {
            Form {
                Section("Görev") {
                    Text(job.id).font(.caption.monospaced()).textSelection(.enabled)
                    Text(job.label + RunnerAPI.schedule(job))
                    if let code = job.exit_code { LabeledContent("Çıkış kodu",value:String(code)) }
                    Text("Son değişiklik · " + Date(timeIntervalSince1970:job.updated).formatted()).font(.caption)
                    if !job.settled { Toggle("15 saniyede bir yenile",isOn:$follow) }
                    if !failure.isEmpty { Text(failure).foregroundStyle(.orange) }
                }
                Section("Çıktı") {
                    Text(job.output ?? "Henüz çıktı yok.").font(.callout.monospaced()).textSelection(.enabled)
                    if let output = job.output,!output.isEmpty { ShareLink(item:output) }
                }
                Section {
                    Button("Durumu yenile") { Task { await update() } }
                    if job.settled { Button("Sonucu kalıcı sil",role:.destructive) { deleting = true } }
                    else { Button("İptal iste",role:.destructive) { stopping = true } }
                }.disabled(busy)
            }
            .navigationTitle("Python görevi")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Kapat") { dismiss() } } }
            .confirmationDialog("Sunucudaki bu sonuç kalıcı olarak silinsin mi?",isPresented:$deleting,titleVisibility:.visible) {
                Button("Kalıcı sil",role:.destructive) { Task { await update(delete:true) } }
            }
            .confirmationDialog("Sunucu görevi durdurulsun mu?",isPresented:$stopping,titleVisibility:.visible) {
                Button("İptal iste",role:.destructive) { Task { await update(cancel:true) } }
            }
            .task(id:follow && !job.settled && phase == .active) {
                while follow && !job.settled && phase == .active && !Task.isCancelled {
                    do { try await Task.sleep(for:.seconds(15)) } catch { return }
                    if !deleting && !stopping { await update() }
                }
            }
        }
    }
    @MainActor private func update(cancel:Bool = false,delete:Bool = false) async {
        guard !busy,!Task.isCancelled else { return }
        guard let config = RunnerConnection.config, server == RunnerConnection.endpointText else {
            failure = "Sunucu bağlantısı değişti. Görevleri yeniden aç."; follow = false; return
        }
        busy = true; defer { busy = false }
        do {
            if delete {
                guard job.settled else { return }
                try await RunnerAPI.delete(config,id:job.id)
                changed(nil); dismiss(); return
            }
            let result = try await RunnerAPI.job(config,id:job.id,cancel:cancel)
            guard job.id == result.id else { throw RunnerError("Sunucu farklı görev döndürdü.") }
            job = result; failure = ""; changed(result)
        } catch { if !Task.isCancelled { failure = error.localizedDescription; follow = false } }
    }
}
