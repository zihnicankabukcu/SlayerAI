import Foundation
import PDFKit
import SlayerKit

/// Araç anahtarları (ayarlardan ve sohbet menüsünden açılıp kapanır).
struct ToolSettings {
    static let webKey = "tool.web"
    static let filesKey = "tool.files"
    static let foldersKey = "tool.folders"
    var web: Bool
    var files: Bool
    var folders: Bool

    static var current: ToolSettings {
        let d = UserDefaults.standard
        return ToolSettings(web: d.object(forKey: webKey) as? Bool ?? true,
                            files: d.object(forKey: filesKey) as? Bool ?? true,
                            folders: d.object(forKey: foldersKey) as? Bool ?? true)
    }
}

struct ScopedFile {
    var scope: String          // "Proje", "Sohbet" ya da "Mesaj eki"
    var file: Attachment
}

struct ToolContext {
    var files: [ScopedFile]
    var chats: [Conversation]  // aynı projedeki diğer sohbetler (proje dışı sohbette boş)
    var folders: [FolderRef] = []
    var memorySource = ""
    var conversationID: UUID? = nil
    var projectID: UUID? = nil
    var currentChat: Conversation? = nil
    var allChats: [Conversation] = []
    var githubRepository = GitHubConnection.repository
    var runnerConfig = RunnerConnection.config
}

/// Asistanın çağırabildiği araçlar. Hepsi cihazda çalışır; sonuçlar modele metin olarak geri verilir.
enum AssistantTools {
    private static let emptySchema = #"{"type":"object","properties":{}}"#

    static func definitions(settings: ToolSettings, hasFiles: Bool, inProject: Bool, folders: [String]) -> [AITool] {
        var tools = [AITool(name: "current_datetime", description: "Şu anki yerel tarih, saat ve saat dilimi.", schema: emptySchema)]
        tools.append(ScientificTools.definition)
        tools += AdvancedLocalTools.definitions.filter { settings.files || $0.name != "create_chart" }
        tools.append(AITool(name: "capability_report", description: "Bu sohbetin etkin gerçek araçları, bağlantı durumu ve bilinen sınırlarını listeler. Canlı entegrasyon testi değildir.", schema: emptySchema))
        tools.append(AITool(name: "chat_search_current", description: "Bu sohbetin geçmişinde kaynak mesajları ara; mesaj kimliğini döndürür.", schema: #"{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}"#))
        tools.append(AITool(name: "chat_read_message", description: "Bu sohbetin gerçek mesajını UUID ve karakter offset ile oku.", schema: #"{"type":"object","properties":{"id":{"type":"string"},"offset":{"type":"integer","minimum":0}},"required":["id"]}"#))
        tools.append(AITool(name: "usage_report", description: "Bu sohbetin gerçek sağlayıcı kullanım sayaçlarını, önceki mesajı ve henüz biten çağrıları raporla. Fiyat veya tamamlanmamış yanıt tokenlarını tahmin etme.", schema: emptySchema))
        if CalendarBridge.enabled { tools += CalendarBridge.definitions }
        tools += SelfCheck.definitions
        tools += AutomationCenter.definitions
        tools += TaskJournal.definitions
        if ExpertEngine.enabled { tools += ExpertEngine.definitions }
        if settings.web { tools.append(ResearchTools.definition) }
        if RunnerConnection.config != nil { tools += RunnerTools.definitions }
        tools += LocalAgentTools.definitions.filter { settings.files || !["create_artifact", "revise_artifact"].contains($0.name) }
        if GitHubConnection.enabled { tools += GitHubTools.definitions }
        tools.append(AITool(name: "memory_status", description: "Özel hafıza klasörünün gerçek erişim ve eşzamanlama durumunu öğren. İzin gerekmez.", schema: emptySchema))
        if MemoryStore.enabled {
            tools.append(AITool(name: "memory_search", description: "Kendi kalıcı hafızandaki güncel kayıtları ara. Boş query son kayıtları gösterir; category ile sınırlayabilir, offset ile devam edebilirsin. Kategori all tümü demektir. İzin gerekmez.",
                                schema: #"{"type":"object","properties":{"query":{"type":"string"},"category":{"type":"string","enum":["all","profile","preference","assistant","project","history","knowledge","general"]},"offset":{"type":"integer","minimum":0}},"required":["query"]}"#))
            tools.append(AITool(name: "memory_history", description: "Görünür bir hafıza anahtarının önceki sürümlerini kaynak ve tarihleriyle oku. Önce memory_search ile key bul. Projeler arası erişim yok. Eski sürüm güncel bilgi değildir.", schema: #"{"type":"object","properties":{"key":{"type":"string"},"offset":{"type":"integer","minimum":0}},"required":["key"]}"#))
            tools.append(AITool(name: "memory_related", description: "Bir görünür kayıtla benzer konulu diğer kayıtları getirir. Benzerlik kesin olgu veya bağlantı değildir.", schema: #"{"type":"object","properties":{"key":{"type":"string"}},"required":["key"]}"#))
            tools.append(AITool(name: "memory_conflicts", description: "Aynı anahtardaki çözümlenmemiş eşzamanlı sürümleri listeler. Başka proje veya gizli kayıt yok.", schema: emptySchema))
            tools.append(AITool(name: "memory_delete", description: "Yalnızca kullanıcı açıkça unut veya sil dediğinde, memory_search ile bulduğun tek kaydın tüm sürümlerini silmek için onay iste. Tam key ve arama sonucundaki global veya project kapsamını kullan. Toplu silme yok. Onay reddedilirse tekrar deneme.",
                                schema: #"{"type":"object","properties":{"key":{"type":"string"},"scope":{"type":"string","enum":["global","project"]}},"required":["key","scope"],"additionalProperties":false}"#))
            tools.append(AITool(name: "memory_write", description: "Kalıcı, doğrulanmış kullanıcı bilgisi, tercih, kendi çalışma belleğin (assistant: gerçek çalışma deneyiminden öğrenilen yöntem ve düzeltmeler), proje, ortak geçmiş veya öğrenilmiş bilgiyi kategoriye göre kaydet. Kendi belleğine yazmak için ayrıca izin isteme. Aynı key güncellenir, eski sürüm korunur. Bilgi kaynağını içerikte belirt. Sırları kaydetme; hassas bilgileri açık istek olmadan kaydetme.",
                                schema: #"{"type":"object","properties":{"key":{"type":"string"},"content":{"type":"string"},"category":{"type":"string","enum":["profile","preference","assistant","project","history","knowledge","general"]}},"required":["key","content","category"]}"#))
        }
        if settings.web {
            tools.append(AITool(
                name: "web_search",
                description: "İnternette arama yapar; başlık, adres ve kısa özet döndürür. Güncel bilgi, haber, fiyat, sürüm gibi şeyler için kullan. Ardından ilgili sonucu read_url ile oku.",
                schema: #"{"type":"object","properties":{"query":{"type":"string","description":"Arama sorgusu"}},"required":["query"]}"#))
            tools.append(AITool(
                name: "read_url",
                description: "Verilen web sayfasını (HTML, metin ya da PDF) okur ve düz metnini döndürür. Uzun sayfalarda offset ile devam et.",
                schema: #"{"type":"object","properties":{"url":{"type":"string","description":"http veya https adresi"},"offset":{"type":"integer","description":"Okumaya başlanacak karakter sırası (varsayılan 0)"}},"required":["url"]}"#))
        }
        if settings.files {
            tools.append(AITool(name: "search_all_chats", description: "Kullanıcı açıkça diğer projeleri de aramak isterse tüm eski sohbetlerde arama yap. Her çağrı ayrı izin ister. Sonuçlar gerçek mesaj alıntılarıdır; model yanıtı kanıt değildir.", schema: #"{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}"#))
            tools.append(AITool(name: "media_search", description: "Özel medya arşivinde dosya adı, tür, OCR, transkripsiyon ve önceki analiz metinlerini ara.", schema: #"{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}"#))
            tools.append(AITool(name: "media_read", description: "media_search ile bulunan UUID için arşiv metinlerini ve önceki model yanıtlarını oku; görüntünün kendisi değildir.", schema: #"{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}"#))
            if settings.files {
                tools.append(AITool(name: "search_file", description: "Bu sohbet/projede list_files ile görünen bir metin dosyası UUID içinde sözcük veya ifade ara. Karakter offset ve kısa kaynak parçaları döndürür; uzun dosyayı modele aktarmadan devam eder.", schema: #"{"type":"object","properties":{"id":{"type":"string"},"query":{"type":"string"},"offset":{"type":"integer","minimum":0}},"required":["id","query"]}"#))
                tools.append(AITool(
                    name: "list_files",
                    description: "Bu sohbetin, projenin ve mesajların dosyalarını listeler.",
                    schema: emptySchema))
                tools.append(AITool(
                    name: "read_file",
                    description: "Bir dosyanın metnini okur (metin, kod, CSV, JSON ve PDF metin katmanı). Uzun dosyalarda offset ile devam et.",
                    schema: #"{"type":"object","properties":{"name":{"type":"string","description":"Dosya adı (list_files çıktısındaki gibi)"},"offset":{"type":"integer","description":"Okumaya başlanacak karakter sırası (varsayılan 0)"}},"required":["name"]}"#))
            }
            if inProject {
                tools.append(AITool(
                    name: "search_chats",
                    description: "Aynı projedeki diğer sohbetlerde kelime arar ve eşleşen mesajlardan alıntı döndürür.",
                    schema: #"{"type":"object","properties":{"query":{"type":"string","description":"Aranacak kelimeler"}},"required":["query"]}"#))
            }
        }
        if settings.folders {
            tools.append(TableTools.definition)
            tools.append(AITool(name: "connect_folder", description: "Kullanıcı erişim istiyorsa iPad/iPhone gerçek klasör seçicisini aç. Kullanıcı klasörü seçer, erişim yalnız seçilen klasöre verilir.", schema: emptySchema))
            tools.append(AITool(name: "list_connected_folders", description: "Bağlı klasörlerin adlarını listele.", schema: emptySchema))
            let names = folders.joined(separator: ", ")
            tools.append(AITool(
                name: "list_folder",
                description: "Kullanıcının izin verdiği klasörlerden birinin içeriğini listeler. Klasörler: \(names).",
                schema: #"{"type":"object","properties":{"folder":{"type":"string","description":"Klasör adı"},"path":{"type":"string","description":"Klasör içi alt yol (boş = kök)"}},"required":["folder"]}"#))
            tools.append(AITool(
                name: "read_folder_file",
                description: "İzinli bir klasördeki dosyanın metnini okur (metin, kod, CSV, JSON, PDF, .docx, .xlsx). Native Numbers/Pages dosyaları için Excel/CSV/TSV/PDF dışa aktarımı gerekir. iCloud indirme bekliyorsa bunu açıkça bildir. Uzun dosyalarda offset ile devam et.",
                schema: #"{"type":"object","properties":{"folder":{"type":"string"},"path":{"type":"string","description":"Klasör içi dosya yolu"},"offset":{"type":"integer"}},"required":["folder","path"]}"#))
            tools.append(AITool(
                name: "write_folder_file",
                description: "İzinli bir klasöre metin dosyası yazar (.txt, .md, .csv, .json …). Yeni dosya için seçilen klasöre kalıcı izin verilebilir; mevcut dosyanın üzerine yazma her zaman ayrı onay ister. Tablo için .csv yaz; Numbers ve Excel açabilir. Var olan dosyanın üzerine yazmak için overwrite=true gerekir.",
                schema: #"{"type":"object","properties":{"folder":{"type":"string"},"path":{"type":"string"},"content":{"type":"string"},"overwrite":{"type":"boolean"}},"required":["folder","path","content"]}"#))
        }
        return tools
    }

    static func title(for name: String) -> (label: String, icon: String) {
        switch name {
        case "scientific_calculate": return ("Bilimsel hesap", "function")
        case "create_chart": return ("PDF grafik", "chart.xyaxis.line")
        case "text_inspect": return ("Metin denetimi", "text.magnifyingglass")
        case "capability_report": return ("Etkin yetenekler", "list.bullet.rectangle")
        case "chat_search_current", "chat_read_message": return ("Sohbet geçmişi", "clock.arrow.circlepath")
        case "connect_folder": return ("Klasör bağlantısı", "folder.badge.plus")
        case "list_connected_folders": return ("Bağlı klasörler", "folder")
        case "calculate_integer": return ("Kesin hesap", "number")
        case "python_run", "python_status", "python_cancel": return ("Python sunucusu", "terminal")
        case "analyze_table": return ("Tablo analizi", "tablecells")
        case "memory_history": return ("Hafıza geçmişi", "clock.arrow.circlepath")
        case "memory_related": return ("İlişkili anılar", "point.3.connected.trianglepath.dotted")
        case "memory_conflicts": return ("Bellek çelişkileri", "exclamationmark.triangle")
        case let n where n.hasPrefix("automation_"): return ("Otomasyon", "clock.badge.checkmark")
        case "expert_consult": return ("Uzman ajan", "person.2.wave.2")
        case "expert_read": return ("Uzman yanıtı", "doc.text.magnifyingglass")
        case "expert_history": return ("Uzman günlüğü", "clock.arrow.circlepath")
        case "self_check": return ("Sistem denetimi", "stethoscope")
        case "audit_current_run": return ("Araç denetimi", "checklist")
        case "analyze_numbers": return ("İstatistik / regresyon", "chart.xyaxis.line")
        case "random_integer": return ("Gerçek RNG", "dice")
        case "create_artifact": return ("Dosya üretimi", "doc.badge.plus")
        case "revise_artifact": return ("Dosya yeni sürümü", "doc.badge.ellipsis")
        case let n where n.hasPrefix("github_"): return ("GitHub · " + String(n.dropFirst(7)), "chevron.left.forwardslash.chevron.right")
        case "research_papers": return ("Akademik araştırma", "books.vertical")
        case let n where n.hasPrefix("task_plan_"): return ("Görev planı", "checklist")
        case "web_search": return ("Web araması", "magnifyingglass")
        case "read_url": return ("Sayfa okuma", "globe")
        case "read_file": return ("Dosya okuma", "doc.text")
        case "search_file": return ("Dosya içi arama", "doc.text.magnifyingglass")
        case "usage_report": return ("API kullanım kaydı", "chart.bar")
        case let n where n.hasPrefix("apple_calendar_") || n.hasPrefix("apple_reminder_"): return ("Apple Takvim / Anımsatıcılar", "calendar")
        case "list_files": return ("Dosya listesi", "list.bullet")
        case "search_chats", "search_all_chats": return ("Sohbet arama", "text.magnifyingglass")
        case "memory_status": return ("Hafıza bağlantısı", "brain")
        case "memory_search": return ("Hafıza arama", "brain")
        case "memory_delete": return ("Hafıza kaydını sil", "trash")
        case "memory_write": return ("Hafıza güncelleme", "brain")
        case "media_search", "media_read": return ("Medya arşivi", "photo.on.rectangle.angled")
        case "current_datetime": return ("Tarih ve saat", "clock")
        case "list_folder": return ("Klasör listesi", "folder")
        case "read_folder_file": return ("Klasörden okuma", "doc.text.magnifyingglass")
        case "write_folder_file": return ("Klasöre yazma", "square.and.pencil")
        default: return (name, "wrench.and.screwdriver")
        }
    }

    private static func arguments(_ call: AIToolCall) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(call.input.utf8))) as? [String: Any] ?? [:]
    }

    static func summary(_ call: AIToolCall) -> String {
        let a = arguments(call)
        if call.name == "expert_consult" { return ExpertCore.Role(rawValue: a["role"] as? String ?? "")?.title ?? "Uzman" }
        let v = (a["query"] ?? a["url"] ?? a["name"] ?? a["path"] ?? a["folder"] ?? a["key"]) as? String ?? ""
        return String(v.prefix(80))
    }

    static func run(_ call: AIToolCall, context: ToolContext) async -> String {
        let a = arguments(call)
        let offset = max(0, (a["offset"] as? Int) ?? 0)
        switch call.name {
        case let n where n.hasPrefix("apple_calendar_") || n.hasPrefix("apple_reminder_"):
            return await CalendarBridge.run(n, a)
        case "scientific_calculate": return AdvancedLocalTools.calculate(a)
        case "text_inspect": return AdvancedLocalTools.inspect(a)
        case "chat_search_current":
            guard let c = context.currentChat, let q = a["query"] as? String, !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "HATA: Sorgu ve sohbet gerekli." }
            return searchChats(q, chats: [c])
        case "chat_read_message":
            guard let c = context.currentChat, let id = UUID(uuidString: a["id"] as? String ?? ""), let m = c.messages.first(where: { $0.id == id }) else { return "HATA: Bu sohbet içinde mesaj bulunamadı." }
            return slice(m.text, offset: offset, limit: 12000, header: "Mesaj: \(m.id.uuidString) | \(m.role) | asistan metni bağımsız kanıt değildir.")
        case "connect_folder":
            guard ToolSettings.current.folders else { return "HATA: Klasör araçları kapalı." }
            return await FolderConnectCenter.shared.request()
        case "list_connected_folders":
            return context.folders.isEmpty ? "Bağlı klasör yok. connect_folder ile seçici açılabilir." : context.folders.map(\.name).joined(separator: ", ")
        case "python_run", "python_status", "python_cancel":
            return await RunnerTools.run(call.name,a,config:context.runnerConfig)
        case "analyze_table":
            guard ToolSettings.current.folders, let ref = folder(named: a["folder"] as? String, in: context), let path = a["path"] as? String, !path.isEmpty else { return "HATA: Bağlı klasör ve path gerekli." }
            return FolderTools.analyzeTable(ref, path: path, arguments: a)
        case "automation_list", "automation_create", "automation_cancel", "automation_report":
            guard let owner = context.conversationID else { return "HATA: Sohbet kapsamı yok." }
            return await AutomationCenter.shared.tool(call.name, a, owner: owner)
        case "self_check":
            return SelfCheck.report(SelfCheck.run())
        case "analyze_numbers":
            return ScientificTools.run(a)
        case "research_papers":
            guard ToolSettings.current.web else { return "HATA: Web araçları kapalı." }
            return await ResearchTools.run(a)
        case "task_plan_read", "task_plan_start", "task_plan_update":
            guard let id = context.conversationID else { return "HATA: Sohbet kapsamı yok." }
            return TaskJournal.run(call.name, a, id: id)
        case "calculate_integer":
            return LocalAgentTools.calculate(a["a"] as? String ?? "", a["b"] as? String ?? "", a["operation"] as? String ?? "")
        case "random_integer":
            return LocalAgentTools.random(a)
        case let n where n.hasPrefix("github_"):
            return await GitHubTools.run(n, a, repository: context.githubRepository)
        case "current_datetime":
            return currentDateTime()
        case "memory_status": return MemoryStore.status
        case "memory_search":
            guard MemoryStore.enabled else { return MemoryStore.status }
            let raw = a["category"] as? String ?? "all"
            let category = MemoryStore.Category(rawValue: raw)
            guard raw == "all" || category != nil else { return "HATA: Geçersiz hafıza kategorisi." }
            return MemoryStore.search(a["query"] as? String ?? "", category: category, projectID: context.projectID, offset: offset)
        case "memory_history":
            guard MemoryStore.enabled, let key = a["key"] as? String else { return "HATA: Hafıza veya key yok." }
            return MemoryStore.visibleHistory(key: key, projectID: context.projectID, offset: offset)
        case "memory_related":
            guard MemoryStore.enabled, let key = a["key"] as? String else { return "HATA: Hafıza veya key yok." }
            return MemoryStore.relatedText(key: key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), projectID: context.projectID)
        case "memory_conflicts":
            guard MemoryStore.enabled else { return MemoryStore.status }
            return MemoryStore.conflicts(projectID: context.projectID)
        case "memory_write":
            guard !Task.isCancelled else { return "HATA: İptal edildi." }
            let raw = a["category"] as? String ?? ""
            let category = MemoryStore.Category(rawValue: raw)
            guard raw.isEmpty || category != nil else { return "HATA: Geçersiz hafıza kategorisi." }
            return MemoryStore.write(key: a["key"] as? String ?? "", value: a["content"] as? String ?? "", source: context.memorySource, category: category, projectID: context.projectID)
        case "web_search":
            guard let q = (a["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else { return "HATA: query gerekli." }
            return await webSearch(q)
        case "read_url":
            guard let u = (a["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty else { return "HATA: url gerekli." }
            return await readURL(u, offset: offset)
        case "media_search":
            guard ToolSettings.current.files else { return "HATA: Dosya araçları kapalı." }
            return MediaArchive.search(a["query"] as? String ?? "", allowedIDs: Set(context.files.map { $0.file.id }))
        case "media_read":
            guard ToolSettings.current.files, let id = UUID(uuidString: a["id"] as? String ?? "") else { return "HATA: Medya ID veya izin geçersiz." }
            guard context.files.contains(where: { $0.file.id == id }) else { return "HATA: Medya bu sohbet/proje kapsamında değil. Önce arşivden ekle." }
            return MediaArchive.read(id)
        case "list_files":
            return listFiles(context)
        case "search_file":
            guard ToolSettings.current.files, let id = UUID(uuidString: a["id"] as? String ?? ""), let file = context.files.first(where: { $0.file.id == id })?.file,
                  let q = a["query"] as? String, !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, q.count <= 200 else { return "HATA: Kapsam içi dosya UUID ve 1–200 karakter sorgu gerekli." }
            guard file.kind == .text || file.kind == .pdf, let content = FileStore.extractText(file) else { return "HATA: Metin çıkarılamadı. Taranmış PDF veya desteklenmeyen biçim olabilir." }
            return file.name + "\n" + FileSearchCore.search(content, query: q, offset: offset)
        case "read_file":
            guard ToolSettings.current.files else { return "HATA: Dosya araçları kapalı." }
            guard let n = (a["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return "HATA: name gerekli." }
            return readFile(n, offset: offset, context: context)
        case "search_chats", "search_all_chats":
            guard ToolSettings.current.files else { return "HATA: Dosya araçları kapalı." }
            guard let q = (a["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty else { return "HATA: query gerekli." }
            return searchChats(q, chats: call.name == "search_all_chats" ? context.allChats : context.chats)
        case "list_folder", "read_folder_file", "write_folder_file":
            guard let ref = folder(named: a["folder"] as? String, in: context) else {
                return "HATA: Klasör bulunamadı. Mevcut klasörler: " + context.folders.map(\.name).joined(separator: ", ")
            }
            let path = (a["path"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            switch call.name {
            case "list_folder": return FolderTools.list(ref, path: path)
            case "read_folder_file":
                guard !path.isEmpty else { return "HATA: path gerekli." }
                return FolderTools.read(ref, path: path, offset: offset)
            default:
                guard !path.isEmpty, let content = a["content"] as? String else { return "HATA: path ve content gerekli." }
                return FolderTools.write(ref, path: path, content: content, overwrite: a["overwrite"] as? Bool ?? false)
            }
        default:
            return "HATA: Bilinmeyen araç: \(call.name)"
        }
    }

    private static func folder(named name: String?, in context: ToolContext) -> FolderRef? {
        let n = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if n.isEmpty { return context.folders.count == 1 ? context.folders.first : nil }
        let found = context.folders.filter { $0.name.lowercased() == n }
        return found.count == 1 ? found.first : nil
    }

    // MARK: İzin istekleri

    /// Araç çalışmadan önce kullanıcıya gösterilecek izin isteği; izin gerektirmeyen araçta nil.
    static func approval(for call: AIToolCall, chat: String, context: ToolContext) -> ApprovalRequest? {
        let a = arguments(call)
        switch call.name {
        case let n where n.hasPrefix("apple_calendar_") || n.hasPrefix("apple_reminder_"):
            let details = ["title", "start", "end", "due"].compactMap { key in a[key].map { key + ": " + String(describing: $0) } }.joined(separator: "\n")
            return ApprovalRequest(title: n.hasSuffix("_create") ? "Apple uygulamasına yeni kayıt eklensin mi?" : "Apple uygulamasındaki kayıtlar okunsun mu?", detail: details + "\nVarsayılan takvim/liste kullanılır. Okunan başlıklar ve zamanlar seçili model sağlayıcısına gönderilebilir; onay yalnız bu çağrı için.", chat: chat, icon: "calendar", alwaysKey: nil, alwaysLabel: "")
        case "automation_create", "automation_cancel":
            let details = ["title", "kind", "threshold", "start", "repeat", "notify", "id"].compactMap { k in a[k].map { k + ": " + String(describing: $0) } }.joined(separator: "\n")
            return ApprovalRequest(title: call.name == "automation_create" ? "Bu cihazda otomasyon planlansın mı?" : "Otomasyon durdurulsun mu?", detail: details + "\nHatırlatıcı metni kilit ekranında görünebilir. Denetim için kesin arka plan zamanı garanti değil.", chat: chat, icon:"clock", alwaysKey:nil, alwaysLabel:"")
        case let n where n.hasPrefix("github_"):
            let write = GitHubTools.writes.contains(n)
            let details = ["branch", "path", "ref", "message", "title", "body", "sha", "content", "number", "app", "request_id", "run_id"].compactMap { k in a[k].map { k + ": " + String(describing: $0) } }.joined(separator: "\n")
            return ApprovalRequest(title: n == "github_testflight_dispatch" ? "TestFlight derlemesi ve yükleme başlatılsın mı?" : n == "github_merge_pr" ? "İncelenen PR ana dala birleştirilsin mi?" : write ? "GitHub değişikliği onaylansın mı?" : "GitHub deposu okunsun mu?",
                                   detail: context.githubRepository + "\n" + details, chat: chat, icon: "chevron.left.forwardslash.chevron.right",
                                   alwaysKey: write ? nil : "github:read:" + context.githubRepository, alwaysLabel: "Bu depoyu okumaya hep izin ver")
        case "python_run", "python_status", "python_cancel":
            let endpoint = context.runnerConfig?.endpoint.absoluteString ?? "Bağlı değil"
            let timing = a["delay_seconds"].map { "Sunucu kabulünden \($0) saniye sonra, bir kez" } ?? "Hemen"
            let detail = call.name == "python_run" ? timing + "\n" + (a["code"] as? String ?? "") : (a["id"] as? String ?? "")
            return ApprovalRequest(title: call.name == "python_run" ? "Python kodu sunucuya gönderilsin mi?" : call.name == "python_cancel" ? "Python görevi iptal edilsin mi?" : "Python görevi sonucu okunsun mu?", detail: endpoint + "\n\n" + detail, chat: chat, icon:"terminal", alwaysKey:nil, alwaysLabel:"")
        case "research_papers":
            return ApprovalRequest(title: "Akademik indekslerde aransın mı?", detail: "Sorgu: \(a["query"] as? String ?? "")\n\nBu sorgu Crossref ve Europe PMC hizmetlerine gönderilir; kişisel veri içermemelidir.", chat: chat, icon: "books.vertical", alwaysKey: nil, alwaysLabel: "")
        case "web_search":
            let q = a["query"] as? String ?? ""
            return ApprovalRequest(title: "Web'de arama yapılsın mı?", detail: "Sorgu: \(q)\n\nBu metin DuckDuckGo'ya gönderilir.",
                                   chat: chat, icon: "magnifyingglass", alwaysKey: "web:search", alwaysLabel: "Web aramasına hep izin ver")
        case "read_url":
            let raw = a["url"] as? String ?? ""
            let host = URL(string: raw)?.host?.lowercased() ?? ""
            let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            return ApprovalRequest(title: "Bu sayfa açılsın mı?", detail: raw, chat: chat, icon: "globe",
                                   alwaysKey: site.isEmpty ? nil : "host:" + site, alwaysLabel: "\(site) için hep izin ver")
        case "media_search", "media_read":
            return ApprovalRequest(title: "Medya arşivi okunsun mu?", detail: "Arşiv aramaları ve bulunan analiz metinleri seçilen yapay zekâ sağlayıcısına gönderilebilir.", chat: chat, icon: "photo.on.rectangle.angled", alwaysKey: "media:read", alwaysLabel: "Medya arşivi okumaya hep izin ver")
        case "list_files", "read_file", "search_file":
            let n = a["name"] as? String ?? a["id"] as? String ?? "tüm dosyalar"
            return ApprovalRequest(title: "Sohbet/proje dosyası okunsun mu?", detail: n, chat: chat, icon: "doc.text",
                                   alwaysKey: "files:read", alwaysLabel: "Dosya okumaya hep izin ver")
        case "search_all_chats":
            return ApprovalRequest(title: "Tüm projelerde sohbet aransın mı?", detail: "Aranan: \(a["query"] as? String ?? "")\nEşleşen alıntılar seçilen model sağlayıcısına gönderilebilir.", chat: chat, icon: "text.magnifyingglass", alwaysKey: nil, alwaysLabel: "")
        case "search_chats":
            return ApprovalRequest(title: "Projedeki diğer sohbetlerde aranacak", detail: "Aranan: \(a["query"] as? String ?? "")", chat: chat,
                                   icon: "text.magnifyingglass", alwaysKey: "chats:search", alwaysLabel: "Proje sohbetlerinde aramaya hep izin ver")
        case "list_folder", "read_folder_file", "analyze_table":
            guard let ref = folder(named: a["folder"] as? String, in: context) else { return nil }
            let path = a["path"] as? String ?? ""
            return ApprovalRequest(title: call.name == "analyze_table" ? "Tablo yerel olarak analiz edilsin mi?" : call.name == "list_folder" ? "Klasör listelensin mi?" : "Klasörden dosya okunsun mu?",
                                   detail: "\(ref.name)/\(path)\n" + (call.name == "analyze_table" ? "Sütun başlıkları ve hesap sonuçları model sağlayıcısına iletilebilir; ham veri yerel işlenir." : "Dosya içeriği seçilen model sağlayıcısına iletilebilir."), chat: chat, icon: "folder",
                                   alwaysKey: "folder:read:" + ref.id.uuidString, alwaysLabel: "\(ref.name) klasörünü okumaya hep izin ver")
        case "write_folder_file":
            guard let ref = folder(named: a["folder"] as? String, in: context) else { return nil }
            let path = a["path"] as? String ?? ""
            let content = a["content"] as? String ?? ""
            let exists = FolderTools.exists(ref, path: path)
            let overwrite = a["overwrite"] as? Bool ?? false
            let note = exists ? (overwrite ? "⚠️ Mevcut dosyanın ÜZERİNE YAZILACAK." : "Dosya zaten var; yazılamayacak (overwrite yok).") : "Yeni dosya oluşturulacak."
            return ApprovalRequest(title: "Klasöre dosya yazılsın mı?",
                                   detail: "\(ref.name)/\(path)\n\(note)\n\n" + String(content.prefix(1200)) + (content.count > 1200 ? "\n[…]" : ""),
                                   chat: chat, icon: "square.and.pencil", alwaysKey: (!exists && !overwrite) ? "folder:create:" + ref.id.uuidString : nil,
                                   alwaysLabel: "Bu klasörde yeni dosya oluşturmaya hep izin ver")
        default:
            return nil
        }
    }

    // MARK: Tarih

    private static func currentDateTime() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.dateFormat = "d MMMM yyyy EEEE, HH:mm:ss"
        return "\(f.string(from: Date())) (\(TimeZone.current.identifier), UTC\(TimeZone.current.abbreviation() ?? ""))"
    }

    // MARK: Web

    private static let userAgent = "Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private static func webSearch(_ query: String) async -> String {
        guard var comps = URLComponents(string: "https://html.duckduckgo.com/html/") else { return "HATA: arama adresi kurulamadı." }
        comps.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "kl", value: "tr-tr")]
        guard let url = comps.url else { return "HATA: arama adresi kurulamadı." }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("tr-TR,tr;q=0.9,en;q=0.7", forHTTPHeaderField: "Accept-Language")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                return "HATA: Arama hizmeti \(http.statusCode) döndürdü. Biraz sonra tekrar dene ya da read_url ile doğrudan bir sayfa oku."
            }
            let html = String(decoding: data, as: UTF8.self)
            let results = parseSearch(html)
            if results.isEmpty {
                return "HATA: Arama sonucu alınamadı (hizmet isteği engellemiş olabilir). Sorguyu değiştirip bir kez daha dene ya da bildiğin bir adresi read_url ile oku."
            }
            return results.prefix(8).enumerated().map { i, r in
                "\(i + 1). \(r.title)\n   \(r.url)\n   \(r.snippet)"
            }.joined(separator: "\n")
        } catch {
            return "HATA: Arama yapılamadı: \(error.localizedDescription)"
        }
    }

    private static func parseSearch(_ html: String) -> [(title: String, url: String, snippet: String)] {
        var out: [(String, String, String)] = []
        let chunks = html.components(separatedBy: "result__body").dropFirst()
        for chunk in chunks {
            guard let link = captures(#"<a[^>]*class="result__a"[^>]*href="([^"]+)"[^>]*>(.*?)</a>"#, in: chunk).first else { continue }
            let url = resolveSearchLink(link[0])
            guard !url.isEmpty, !url.contains("duckduckgo.com/y.js") else { continue }
            let snippet = captures(#"class="result__snippet"[^>]*>(.*?)</a>"#, in: chunk).first?.first ?? ""
            out.append((plainText(fromHTML: link[1]), url, plainText(fromHTML: snippet)))
        }
        return out
    }

    private static func resolveSearchLink(_ raw: String) -> String {
        let href = decodeEntities(raw)
        let full = href.hasPrefix("//") ? "https:" + href : href
        if let comps = URLComponents(string: full), let target = comps.queryItems?.first(where: { $0.name == "uddg" })?.value {
            return target
        }
        return full.hasPrefix("http") ? full : ""
    }

    private static func isPrivateHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if h == "localhost" || h.hasSuffix(".local") || h.hasSuffix(".internal") || h == "::1" || h == "[::1]" { return true }
        if h.hasPrefix("127.") || h.hasPrefix("10.") || h.hasPrefix("192.168.") || h.hasPrefix("169.254.") || h.hasPrefix("0.") { return true }
        if h.hasPrefix("172."), let second = h.split(separator: ".").dropFirst().first, let n = Int(second), (16...31).contains(n) { return true }
        return false
    }

    private static func readURL(_ raw: String, offset: Int) async -> String {
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), let host = url.host else {
            return "HATA: Geçerli bir http/https adresi ver."
        }
        guard !isPrivateHost(host) else { return "HATA: Yerel ağ adresleri okunmaz." }
        var req = URLRequest(url: url, timeoutInterval: 25)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("tr-TR,tr;q=0.9,en;q=0.7", forHTTPHeaderField: "Accept-Language")
        do {
            let guardDelegate = RedirectGuard(host: host)
            let (data, response) = try await URLSession.shared.data(for: req, delegate: guardDelegate)
            if let blocked = guardDelegate.blockedTo {
                return "HATA: Sayfa başka bir siteye yönlendiriyor (\(blocked.absoluteString)). Güvenlik için otomatik gidilmez; istersen bu adresi ayrıca read_url ile iste (yeni izin sorulur)."
            }
            let http = response as? HTTPURLResponse
            if let code = http?.statusCode, code >= 400 { return "HATA: Sayfa \(code) döndürdü." }
            let body = data.prefix(6_000_000)
            let mime = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            var text: String
            var heading = url.absoluteString
            if mime.contains("pdf") || url.pathExtension.lowercased() == "pdf" {
                text = PDFDocument(data: Data(body))?.string ?? ""
                if text.isEmpty { return "HATA: PDF'de okunabilir metin katmanı yok." }
            } else {
                let raw = FileStore.decode(Data(body)) ?? String(decoding: body, as: UTF8.self)
                if mime.contains("html") || raw.lowercased().contains("<html") {
                    if let t = captures(#"(?is)<title[^>]*>(.*?)</title>"#, in: raw).first?.first {
                        let t = plainText(fromHTML: t)
                        if !t.isEmpty { heading += "\nBaşlık: " + t }
                    }
                    text = plainText(fromHTML: raw)
                } else {
                    text = raw
                }
            }
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "HATA: Sayfada okunabilir metin bulunamadı (içerik betikle yükleniyor olabilir)." }
            return slice(text, offset: offset, limit: 12_000, header: heading)
        } catch {
            return "HATA: Sayfa açılamadı: \(error.localizedDescription)"
        }
    }

    // MARK: Dosyalar

    private static func listFiles(_ context: ToolContext) -> String {
        guard !context.files.isEmpty else { return "Henüz dosya yok." }
        return context.files.map { s in
            let kind: String
            switch s.file.kind { case .image: kind = "görsel"; case .pdf: kind = "PDF"; case .text: kind = "metin"; case .video: kind = "video"; case .audio: kind = "ses" }
            return "- \(s.file.name) · \(kind) · \(FileStore.sizeText(s.file.size)) · \(s.scope) · ID: \(s.file.id.uuidString)"
        }.joined(separator: "\n")
    }

    private static func readFile(_ name: String, offset: Int, context: ToolContext) -> String {
        let lower = name.lowercased()
        var found = context.files.filter { $0.file.id.uuidString.lowercased() == lower || $0.file.name.lowercased() == lower }
        if found.isEmpty { found = context.files.filter { $0.file.name.lowercased().contains(lower) } }
        guard let first = found.first else { return "HATA: \"\(name)\" adlı dosya yok. list_files ile adları gör." }
        if Set(found.map { $0.file.id }).count > 1 {
            return "HATA: Birden fazla eşleşme var; ID ile seç: " + found.map { $0.file.name + " " + $0.file.id.uuidString }.joined(separator: ", ")
        }
        let file = first.file
        if file.kind == .image || file.kind == .video || file.kind == .audio { return MediaArchive.read(file.id) }
        guard let text = FileStore.extractText(file) else { return "HATA: \(file.name) okunamadı." }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "HATA: \(file.name) içinde metin yok (taranmış PDF olabilir)." }
        return slice(text, offset: offset, limit: 20_000, header: "\(file.name) · \(first.scope)")
    }

    private static func searchChats(_ query: String, chats: [Conversation]) -> String {
        guard !chats.isEmpty else { return "Aranabilecek başka sohbet yok." }
        var rows: [(chat: Conversation, message: ChatMessage)] = []
        for chat in chats.sorted(by: { $0.updatedAt > $1.updatedAt }) {
            for m in chat.messages.reversed() where !m.text.isEmpty { rows.append((chat,m)) }
        }
        let ranked = RelevanceSearch.rank(query: query, texts: rows.map { $0.chat.title + " " + $0.message.text })
        guard !ranked.isEmpty else { return "Eşleşme bulunamadı." }
        let tokens = RelevanceSearch.tokens(query).sorted()
        return ranked.prefix(10).map { i in
            let row = rows[i], m = row.message
            let token = tokens.first { m.text.range(of: $0, options: [.caseInsensitive,.diacriticInsensitive]) != nil } ?? ""
            let snippet = excerpt(m.text, around: token)
            let date = m.date.map { ISO8601DateFormatter().string(from: $0) } ?? "tarih bilinmiyor"
            return "[\(row.chat.title) | \(row.chat.id.uuidString) | \(m.id.uuidString) | \(date) | \(m.role == "USER" ? "kullanıcı" : "asistan (yorum)")] \(snippet)"
        }.joined(separator: "\n\n")
    }

    private static func excerpt(_ text: String, around token: String) -> String {
        guard !token.isEmpty, let r = text.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) else { return String(text.prefix(500)) }
        let lo = text.index(r.lowerBound, offsetBy: -230, limitedBy: text.startIndex) ?? text.startIndex
        let hi = text.index(r.upperBound, offsetBy: 230, limitedBy: text.endIndex) ?? text.endIndex
        return "…" + text[lo..<hi].replacingOccurrences(of: "\n", with: " ") + "…"
    }

    // MARK: Yardımcılar

    static func slice(_ text: String, offset: Int, limit: Int, header: String) -> String {
        let total = text.count
        let start = min(max(0, offset), total)
        let s = text.index(text.startIndex, offsetBy: start)
        let end = min(total, start + limit)
        let e = text.index(text.startIndex, offsetBy: end)
        var out = "\(header)\n[karakter \(start)–\(end) / \(total)]\n\n" + text[s..<e]
        if end < total { out += "\n\n[Devamı var: offset=\(end) ile tekrar oku.]" }
        return out
    }

    private static func captures(_ pattern: String, in s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (1..<max(1, m.numberOfRanges)).map { i in
                m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i))
            }
        }
    }

    static func plainText(fromHTML html: String) -> String {
        var s = html
        let removals = ["(?is)<head[^>]*>.*?</head>", "(?is)<script[^>]*>.*?</script>", "(?is)<style[^>]*>.*?</style>",
                        "(?is)<noscript[^>]*>.*?</noscript>", "(?is)<svg[^>]*>.*?</svg>", "(?s)<!--.*?-->"]
        for p in removals { s = s.replacingOccurrences(of: p, with: " ", options: .regularExpression) }
        s = s.replacingOccurrences(of: "(?i)</(p|div|li|h[1-6]|tr|section|article|blockquote|pre)>|<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = decodeEntities(s)
        s = s.replacingOccurrences(of: "[ \\t\\u{00A0}]+", with: " ", options: .regularExpression)
        let lines = s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    private static func decodeEntities(_ input: String) -> String {
        var s = input
        if let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            let ns = s as NSString
            var out = ""
            var last = 0
            for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let hex = ns.substring(with: m.range(at: 1)) == "x"
                if let v = UInt32(ns.substring(with: m.range(at: 2)), radix: hex ? 16 : 10), let u = Unicode.Scalar(v) {
                    out.unicodeScalars.append(u)
                }
                last = m.range.location + m.range.length
            }
            out += ns.substring(from: last)
            s = out
        }
        let named = ["&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&nbsp;": " ", "&ndash;": "–", "&mdash;": "—",
                     "&hellip;": "…", "&laquo;": "«", "&raquo;": "»"]
        for (k, v) in named { s = s.replacingOccurrences(of: k, with: v) }
        return s.replacingOccurrences(of: "&amp;", with: "&")   // en son: "&amp;lt;" iki kez çözülmesin
    }
}


/// Farklı siteye yönlendirmeyi engeller; hedef için ayrı izin gerekir. "www." farkı aynı site sayılır.
final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let origin: String
    private let lock = NSLock()
    private var _blocked: URL?
    var blockedTo: URL? { lock.lock(); defer { lock.unlock() }; return _blocked }

    init(host: String) { origin = Self.base(host) }
    private static func base(_ h: String) -> String { let l = h.lowercased(); return l.hasPrefix("www.") ? String(l.dropFirst(4)) : l }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        if let h = request.url?.host, Self.base(h) == origin { completionHandler(request); return }
        lock.lock(); _blocked = request.url; lock.unlock()
        completionHandler(nil)
    }
}
