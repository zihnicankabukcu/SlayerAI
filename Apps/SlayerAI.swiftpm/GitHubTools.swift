import Foundation
import Security
import SwiftUI
import SlayerKit

enum GitHubConnection {
    static let repositoryKey = "github.repository"
    static let enabledKey = "github.enabled"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var repository: String { UserDefaults.standard.string(forKey: repositoryKey) ?? "zihnicankabukcu/SlayerAI" }
    private static var key: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "SlayerAI.GitHub", kSecAttrAccount as String: "repository-token"] }
    static func token() -> String? {
        var q = key
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ token: String) -> Bool {
        var q = key
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        if status == errSecDuplicateItem {
            return SecItemUpdate(key as CFDictionary, [kSecValueData as String: Data(token.utf8)] as CFDictionary) == errSecSuccess
        }
        return status == errSecSuccess
    }
    static func remove() { SecItemDelete(key as CFDictionary) }
    static func validRepo(_ s: String) -> Bool {
        s.range(of: #"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil &&
        !s.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
    }
}

struct GitHubSettingsView: View {
    @AppStorage(GitHubConnection.enabledKey) private var enabled = true
    @State private var repo = GitHubConnection.repository
    @State private var secret = ""
    @State private var status = ""
    var body: some View {
        Form {
            Toggle("GitHub araçları", isOn: $enabled)
            Section("Bağlantı") {
                TextField("owner/repository", text: $repo).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Fine-grained access token", text: $secret).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Bağlantıyı kaydet") {
                    guard GitHubConnection.validRepo(repo), !secret.isEmpty else { status = "Depo adı ve yeni token gerekli."; return }
                    if GitHubConnection.save(secret) {
                        UserDefaults.standard.set(repo, forKey: GitHubConnection.repositoryKey)
                        secret = ""; status = "Cihazda kaydedildi. Bağlantıyı test et."
                    } else { status = "Keychain kaydı başarısız." }
                }
                Button("Bağlantıyı test et") {
                    Task { status = await GitHubTools.run("github_status", [:], repository: GitHubConnection.repository) }
                }
                Button("Bağlantıyı kaldır", role: .destructive) { GitHubConnection.remove(); secret = ""; status = "Token silindi." }
                Text(status).font(.footnote)
                Link("GitHub token ayarları", destination: URL(string: "https://github.com/settings/personal-access-tokens/new")!)
            }
            Section("TestFlight") {
                NavigationLink { TestFlightSettingsView() } label: { Label("TestFlight yayın merkezi", systemImage: "airplane") }
            }
            Section("Yetkiler") {
                Text("Sadece seçtiğin depo: Contents Read and write, Pull requests Read and write; Actions Read and write (TestFlight için). Token iCloud veya modele gönderilmez. Kod yazma ayrı slayer-ai/ dalında ve her işlem için onayla yapılır. Ana dala sadece incelenmiş PR ve ayrı onayla merge yapılır; TestFlight yalnız ana daldan çalışır.")
            }
        }.navigationTitle("GitHub")
    }
}

private final class GitHubNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

enum GitHubTools {
    static let definitions: [AITool] = [
        AITool(name: "github_status", description: "Seçili GitHub deposuna gerçek erişimi kontrol et. Bağlı değilse Ayarlar > GitHub üzerinden kullanıcı token girmeli; sohbette token isteme.", schema: #"{"type":"object","properties":{}}"#),
        AITool(name: "github_list", description: "Bağlı GitHub deposundaki klasörü listele.", schema: #"{"type":"object","properties":{"path":{"type":"string"},"ref":{"type":"string"}}}"#),
        AITool(name: "github_read", description: "GitHub dosyasını oku; blob SHA döner. Değişiklikten önce oku, offset ile devam et.", schema: #"{"type":"object","properties":{"path":{"type":"string"},"ref":{"type":"string"},"offset":{"type":"integer"}},"required":["path"]}"#),
        AITool(name: "github_create_branch", description: "Varsayılan daldan yeni slayer-ai/ önekli çalışma dalı oluştur; onay gerekli.", schema: #"{"type":"object","properties":{"branch":{"type":"string"}},"required":["branch"]}"#),
        AITool(name: "github_write", description: "Çalışma dalında tek dosyanın tam yeni içeriğini commit et. Mevcut dosya için github_read üzerinden blob SHA zorunlu; yeni dosya için boş sha. Her yazma onaylı. Ana dal ve .github yolları yasak.", schema: #"{"type":"object","properties":{"branch":{"type":"string"},"path":{"type":"string"},"content":{"type":"string"},"sha":{"type":"string"},"message":{"type":"string"}},"required":["branch","path","content","sha","message"]}"#),
        AITool(name: "github_open_pr", description: "Çalışma dalından varsayılan dala pull request aç, merge etme; onay gerekli.", schema: #"{"type":"object","properties":{"branch":{"type":"string"},"title":{"type":"string"},"body":{"type":"string"}},"required":["branch","title"]}"#),
        AITool(name: "github_pr_list", description: "Açık PR numaralarını ve başlıklarını listeler.", schema: #"{"type":"object","properties":{}}"#),
        AITool(name: "github_pr_review", description: "PR başlığı, HEAD SHA, hedef dal, dosya değişiklikleri ve diff göster. Merge öncesi gerçek inceleme.", schema: #"{"type":"object","properties":{"number":{"type":"integer"}},"required":["number"]}"#),
        AITool(name: "github_merge_pr", description: "Yalnız kendi SlayerAI deposunda slayer-ai/ dalından main'e incelenmiş PR'ı, github_pr_review ile alınan tam HEAD SHA ile merge et. Açık kullanıcı isteği ve ayrı onay zorunlu. Otomatik yayın başlatmaz.", schema: #"{"type":"object","properties":{"number":{"type":"integer"},"sha":{"type":"string"}},"required":["number","sha"]}"#),
        AITool(name: "github_testflight_prepare", description: "TestFlight öncesi main dalının güncel commit SHA'sını al ve workflow durumunu kontrol et. Yayın başlatmaz.", schema: #"{"type":"object","properties":{}}"#),
        AITool(name: "github_testflight_dispatch", description: "Kullanıcı açıkça TestFlight'a göndermek istediğinde, önce prepare ile main SHA al, sonra seçilen uygulamayı derle ve yükle. Ayrı onay zorunlu. Sonuç istek kimliği, yükleme tamamlandı demek değil.", schema: #"{"type":"object","properties":{"app":{"type":"string","enum":["SlayerAI","SlayerOrigins","both"]},"sha":{"type":"string"}},"required":["app","sha"]}"#),
        AITool(name: "github_testflight_status", description: "TestFlight gönderim isteği kimliğiyle kesin workflow çalıştırması ve seçili uygulama yükleme adımını kontrol et. Boş id son cihaz isteğini kullanır.", schema: #"{"type":"object","properties":{"request_id":{"type":"string"}}}"#),
        AITool(name: "github_ci", description: "GitHub Actions çalışmalarını kontrol et. Birleştirme öncesi PR head SHA değerini sha ile geçir. run_id ile tek çalışmanın adımlarını denetle.", schema: #"{"type":"object","properties":{"branch":{"type":"string"},"sha":{"type":"string"},"run_id":{"type":"integer"}}}"#)
    ]
    static let writes: Set<String> = ["github_create_branch", "github_write", "github_open_pr", "github_merge_pr", "github_testflight_dispatch"]
    private static func branchOK(_ b: String) -> Bool {
        b.range(of: #"^slayer-ai/[a-zA-Z0-9_-]{1,80}$"#, options: .regularExpression) != nil
    }
    private static func pathOK(_ p: String) -> Bool {
        !p.hasPrefix("/") && !p.contains("\\") && !p.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0 == "." || $0 == ".." || $0.isEmpty })
    }
    private static func encode(_ p: String) -> String {
        p.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? "" }.joined(separator: "/")
    }
    private static func shaOK(_ s: String) -> Bool { s.range(of: #"^[0-9a-f]{40}$"#, options: .regularExpression) != nil }
    private static func releasePathOK(_ p: String) -> Bool {
        pathOK(p) && (p.hasPrefix("Apps/SlayerAI.swiftpm/") || p.hasPrefix("Apps/SlayerOrigins.swiftpm/") || p.hasPrefix("SlayerKit/")) &&
        p.hasSuffix(".swift") && !(p as NSString).lastPathComponent.hasPrefix("Package")
    }
    private static func mainSHA(_ token: String, _ root: String) async throws -> String {
        let object = try await request(token, root + "/git/ref/heads/main") as? [String: Any]
        guard let sha = (object?["object"] as? [String: Any])?["sha"] as? String, shaOK(sha) else { throw Failure(text: "Main commit okunamadı.") }
        return sha
    }
    private struct Failure: Error { let text: String }
    private static func request(_ token: String, _ path: String, method: String = "GET", body: [String: Any]? = nil, query: [URLQueryItem] = []) async throws -> Any {
        guard var c = URLComponents(string: "https://api.github.com/" + path) else { throw Failure(text: "Adres geçersiz.") }
        if !query.isEmpty { c.queryItems = query }
        guard let url = c.url, url.host == "api.github.com" else { throw Failure(text: "Adres geçersiz.") }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = method
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body); req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let session = URLSession(configuration: .ephemeral, delegate: GitHubNoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw Failure(text: "GitHub HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0). Yetki, depo, dal veya SHA kontrol edilmeli; işlem başarılı sayılmadı.")
        }
        if data.isEmpty { return [String: Any]() }
        return try JSONSerialization.jsonObject(with: data)
    }
    static func run(_ name: String, _ a: [String: Any], repository repo: String) async -> String {
        guard GitHubConnection.enabled, GitHubConnection.validRepo(repo), repo == GitHubConnection.repository, let token = GitHubConnection.token() else { return "HATA: GitHub bağlı değil. Ayarlar > GitHub üzerinden seçili depoya erişim tanımla." }
        let root = "repos/" + encode(repo)
        let path = a["path"] as? String ?? ""
        let branch = a["branch"] as? String ?? ""
        let ref = a["ref"] as? String ?? ""
        let query = ref.isEmpty ? [] : [URLQueryItem(name: "ref", value: ref)]
        do {
            try Task.checkCancellation()
            switch name {
            case "github_status":
                let info = try await request(token, root) as? [String: Any] ?? [:]
                return "GitHub erişimi doğrulandı: \(info["full_name"] ?? repo) · varsayılan dal: \(info["default_branch"] ?? "?"). Yazma yetkisi henüz test edilmedi."
            case "github_list", "github_read":
                guard (name == "github_list" && path.isEmpty) || pathOK(path) else { return "HATA: Geçersiz dosya yolu." }
                let result = try await request(token, root + "/contents" + (path.isEmpty ? "" : "/" + encode(path)), query: query)
                if let items = result as? [[String: Any]] {
                    return items.prefix(300).map { "\($0["type"] ?? "?") \($0["path"] ?? "?")" }.joined(separator: "\n") + (items.count > 300 ? "\nListe kısaltıldı." : "")
                }
                guard let item = result as? [String: Any], item["type"] as? String == "file", let base64 = item["content"] as? String, let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters), let content = String(data: data, encoding: .utf8) else { return "HATA: Dosya UTF-8 olarak okunamadı." }
                let offset = max(0, min(content.count, a["offset"] as? Int ?? 0))
                let part = String(content.dropFirst(offset).prefix(16000))
                return "SHA: \(item["sha"] ?? "?") · offset \(offset)/\(content.count)\n" + part + (offset + part.count < content.count ? "\nSonraki offset: \(offset + part.count)" : "")
            case "github_create_branch", "github_open_pr":
                guard branchOK(branch) else { return "HATA: Dal slayer-ai/ önekli olmalı." }
                let info = try await request(token, root) as? [String: Any] ?? [:]
                guard let base = info["default_branch"] as? String, base != branch else { return "HATA: Varsayılan dal geçersiz." }
                if name == "github_create_branch" {
                    let obj = try await request(token, root + "/git/ref/heads/" + encode(base)) as? [String: Any]
                    guard let sha = (obj?["object"] as? [String: Any])?["sha"] as? String else { return "HATA: Kaynak commit bulunamadı." }
                    _ = try await request(token, root + "/git/refs", method: "POST", body: ["ref": "refs/heads/" + branch, "sha": sha])
                    return "Dal oluşturuldu: \(branch) · \(sha)"
                }
                let title = a["title"] as? String ?? ""
                guard !title.isEmpty else { return "HATA: PR başlığı gerekli." }
                let pr = try await request(token, root + "/pulls", method: "POST", body: ["title": title, "head": branch, "base": base, "body": a["body"] as? String ?? ""]) as? [String: Any]
                return "PR açıldı: \(pr?["html_url"] ?? "?")"
            case "github_write":
                guard branchOK(branch), pathOK(path), !path.lowercased().hasPrefix(".github/"), path.lowercased() != ".github", let content = a["content"] as? String, content.utf8.count <= 120000, let sha = a["sha"] as? String, let message = a["message"] as? String, !message.isEmpty else { return "HATA: Dal, yol, içerik, SHA veya mesaj geçersiz." }
                let info = try await request(token, root) as? [String: Any] ?? [:]
                guard let base = info["default_branch"] as? String, branch != base else { return "HATA: Varsayılan dala yazılamaz." }
                var body: [String: Any] = ["message": message, "content": Data(content.utf8).base64EncodedString(), "branch": branch]
                if !sha.isEmpty { body["sha"] = sha }
                let result = try await request(token, root + "/contents/" + encode(path), method: "PUT", body: body) as? [String: Any]
                return "Commit: \((result?["commit"] as? [String: Any])?["sha"] ?? "?") · \(branch)/\(path)"
            case "github_pr_list":
                let prs = try await request(token, root + "/pulls", query: [URLQueryItem(name:"state",value:"open"),URLQueryItem(name:"per_page",value:"50")]) as? [[String: Any]] ?? []
                return prs.isEmpty ? "Açık PR yok." : prs.map { "#\($0["number"] ?? "?") · \($0["title"] ?? "?") · \($0["html_url"] ?? "?")" }.joined(separator: "\n")
            case "github_pr_review", "github_merge_pr":
                guard repo.lowercased() == "zihnicankabukcu/slayerai", let number = a["number"] as? Int, number > 0 else { return "HATA: Bu araç SlayerAI deposunda geçerli PR numarası gerektirir." }
                let pr = try await request(token, root + "/pulls/\(number)") as? [String: Any] ?? [:]
                let head = pr["head"] as? [String: Any] ?? [:]
                let baseInfo = pr["base"] as? [String: Any] ?? [:]
                let sha = head["sha"] as? String ?? ""
                let headBranch = head["ref"] as? String ?? ""
                let baseBranch = baseInfo["ref"] as? String ?? ""
                let sourceRepo = (head["repo"] as? [String: Any])?["full_name"] as? String ?? ""
                let files = try await request(token, root + "/pulls/\(number)/files", query: [URLQueryItem(name: "per_page", value: "100")]) as? [[String: Any]] ?? []
                let count = pr["changed_files"] as? Int ?? -1
                guard count > 0, count == files.count, count <= 100 else { return "HATA: PR dosyalarının tamamı okunamadı veya sınır aşıldı. Küçük PR kullan." }
                if name == "github_pr_review" {
                    UserDefaults.standard.set(sha, forKey: "github.reviewed." + repo.lowercased() + "." + String(number))
                    let diffs = files.map { f in "\(f["filename"] ?? "?") · \(f["status"] ?? "?")\n\(f["patch"] ?? "(metin diff yok)")" }.joined(separator: "\n\n")
                    return "PR #\(number) · \(pr["title"] ?? "?")\n\(headBranch) → \(baseBranch) · HEAD SHA: \(sha)\n" + String(diffs.prefix(35000)) + (diffs.count > 35000 ? "\nDİFF KISALTILDI; merge etmeden dosyaları ayrıca oku." : "")
                }
                guard a["sha"] as? String == sha, UserDefaults.standard.string(forKey: "github.reviewed." + repo.lowercased() + "." + String(number)) == sha, shaOK(sha), branchOK(headBranch), baseBranch == "main", sourceRepo.lowercased() == repo.lowercased(), pr["state"] as? String == "open", pr["draft"] as? Bool == false else { return "HATA: PR veya SHA değişmiş, taslak veya uygun olmayan dal. Yeniden incele." }
                guard files.allSatisfy({ f in
                    guard let path = f["filename"] as? String else { return false }
                    let old = f["previous_filename"] as? String ?? path
                    return releasePathOK(path) && releasePathOK(old)
                }) else { return "HATA: İş akışı, paket, yapılandırma veya izin kapsamı dışında dosya var; bu PR uygulamadan birleştirilemez." }
                let result = try await request(token, root + "/pulls/\(number)/merge", method: "PUT", body: ["sha": sha, "merge_method": "merge"]) as? [String: Any] ?? [:]
                guard result["merged"] as? Bool == true else { return "HATA: GitHub merge işlemini doğrulamadı." }
                return "PR #\(number) birleştirildi · main commit: \(result["sha"] ?? "?"). TestFlight için yeniden prepare çağır."
            case "github_testflight_prepare":
                guard repo.lowercased() == "zihnicankabukcu/slayerai" else { return "HATA: TestFlight yalnız SlayerAI deposunda kullanılabilir." }
                let sha = try await mainSHA(token, root)
                let flow = try await request(token, root + "/actions/workflows/testflight.yml") as? [String: Any] ?? [:]
                guard flow["state"] as? String == "active" else { return "HATA: TestFlight iş akışı aktif değil." }
                return "Main SHA: \(sha) · TestFlight iş akışı aktif. Henüz yayın başlatılmadı."
            case "github_testflight_dispatch":
                guard repo.lowercased() == "zihnicankabukcu/slayerai", let app = a["app"] as? String, ["SlayerAI", "SlayerOrigins", "both"].contains(app), let sha = a["sha"] as? String, shaOK(sha) else { return "HATA: Depo, uygulama veya SHA geçersiz." }
                guard try await mainSHA(token, root) == sha else { return "HATA: Main değişti. Yeni commit'i onaylamadan yayın başlatılamaz." }
                let id = UUID().uuidString.lowercased()
                UserDefaults.standard.set(id, forKey: "testflight.lastRequest")
                UserDefaults.standard.set(app, forKey: "testflight.app." + id)
                UserDefaults.standard.set(sha, forKey: "testflight.sha." + id)
                do {
                    _ = try await request(token, root + "/actions/workflows/testflight.yml/dispatches", method: "POST", body: ["ref":"main", "inputs":["app":app,"request_id":id,"expected_sha":sha]])
                } catch {
                    return "HATA: Gönderim doğrulanamadı. Tekrar dispatch yapmadan github_testflight_status ile kontrol et. İstek: \(id)"
                }
                return "TestFlight derlemesi istendi: \(app) · \(sha)\nİstek: \(id)\nYükleme henüz doğrulanmadı. github_testflight_status ile takip et."
            case "github_testflight_status":
                guard repo.lowercased() == "zihnicankabukcu/slayerai" else { return "HATA: TestFlight deposu uygun değil." }
                let requested = (a["request_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let id = (requested.isEmpty ? UserDefaults.standard.string(forKey: "testflight.lastRequest") ?? "" : requested).lowercased()
                guard UUID(uuidString: id) != nil else { return "HATA: Geçerli istek kimliği yok." }
                let list = try await request(token, root + "/actions/workflows/testflight.yml/runs", query: [URLQueryItem(name:"event",value:"workflow_dispatch"),URLQueryItem(name:"branch",value:"main"),URLQueryItem(name:"per_page",value:"100")]) as? [String: Any] ?? [:]
                let runs = list["workflow_runs"] as? [[String: Any]] ?? []
                guard let run = runs.first(where: { ($0["display_title"] as? String ?? "") == "TestFlight " + id }), let runID = run["id"] as? Int else { return "İstek: \(id) · Çalıştırma henüz görünmüyor. Durumu tekrar kontrol et; yeni gönderim başlatma." }
                let result = try await request(token, root + "/actions/runs/\(runID)/jobs", query: [URLQueryItem(name:"per_page",value:"100")]) as? [String: Any] ?? [:]
                let jobs = result["jobs"] as? [[String: Any]] ?? []
                let expected = UserDefaults.standard.string(forKey: "testflight.sha." + id)
                let actual = run["head_sha"] as? String
                let app = UserDefaults.standard.string(forKey: "testflight.app." + id)
                let relevant = jobs.filter { job in
                    let name = job["name"] as? String ?? ""
                    return app == nil || app == "both" || name.contains(app ?? "")
                }
                let lines = relevant.map { job in
                    let steps = job["steps"] as? [[String: Any]] ?? []
                    let upload = steps.first { ($0["name"] as? String ?? "").hasPrefix("Sign and upload") }
                    return "\(job["name"] ?? "?"): \(job["status"] ?? "?") / \(job["conclusion"] ?? "?") · yükleme adımı: \(upload?["conclusion"] ?? upload?["status"] ?? "bekliyor")"
                }
                let verified = expected != nil && expected == actual && !relevant.isEmpty && relevant.count == (app == "both" ? 2 : 1) && relevant.allSatisfy { job in
                    let steps = job["steps"] as? [[String: Any]] ?? []
                    return job["conclusion"] as? String == "success" && steps.contains { ($0["name"] as? String ?? "").hasPrefix("Sign and upload") && $0["conclusion"] as? String == "success" }
                }
                return "İstek: \(id) · Run #\(run["run_number"] ?? "?") · \(run["status"] ?? "?") / \(run["conclusion"] ?? "?")\nSHA: \(actual ?? "?")\n" + lines.joined(separator:"\n") + "\n" + (verified ? "Yükleme adımı doğrulandı; Apple işleme süreci ayrı." : "Yükleme henüz doğrulanmadı veya başarısız.") + "\n\(run["html_url"] ?? "")"
            case "github_ci":
                let sha = a["sha"] as? String ?? ""
                guard (a["sha"] == nil || shaOK(sha)) else { return "HATA: Tam 40 karakterli SHA gerekli." }
                if a["run_id"] != nil {
                    guard let id = a["run_id"] as? Int, id > 0 else { return "HATA: Geçersiz çalışma numarası." }
                    let route = root + "/actions/runs/" + String(id)
                    guard let run = try await request(token, route) as? [String: Any],
                          let actual = run["head_sha"] as? String, shaOK(actual),
                          sha.isEmpty || actual == sha,
                          branch.isEmpty || run["head_branch"] as? String == branch,
                          let attempt = run["run_attempt"] as? Int, attempt > 0 else {
                        return "HATA: Çalışma, dal veya SHA eşleşmedi."
                    }
                    let path = route + "/attempts/" + String(attempt) + "/jobs"
                    let page = try await request(token, path, query: [URLQueryItem(name: "per_page", value: "100")]) as? [String: Any]
                    guard let jobs = page?["jobs"] as? [[String: Any]], !jobs.isEmpty,
                          jobs.count == (page?["total_count"] as? Int) else { return "HATA: Tüm işler henüz alınamadı." }
                    var lines = ["SHA \(actual) · deneme \(attempt) · \(run["status"] ?? "?") / \(run["conclusion"] ?? "?")"]
                    for job in jobs {
                        lines.append("\(job["name"] ?? "?") · \(job["status"] ?? "?") / \(job["conclusion"] ?? "?")")
                        for step in job["steps"] as? [[String: Any]] ?? [] where step["conclusion"] as? String != "success" {
                            lines.append("  \(step["name"] ?? "?") · \(step["status"] ?? "?") / \(step["conclusion"] ?? "?")")
                        }
                    }
                    return String(lines.joined(separator: "\n").prefix(16000))
                }
                var items = [URLQueryItem(name: "per_page", value: "20")]
                if !sha.isEmpty { items.append(URLQueryItem(name: "head_sha", value: sha)) }
                if !branch.isEmpty { items.append(URLQueryItem(name: "branch", value: branch)) }
                let result = try await request(token, root + "/actions/runs", query: items) as? [String: Any]
                let runs = result?["workflow_runs"] as? [[String: Any]] ?? []
                let matches = runs.filter { sha.isEmpty || $0["head_sha"] as? String == sha }
                return matches.isEmpty ? "Eşleşen çalışma yok. Test başarısı doğrulanmadı." : "Son 20 çalışma içinde:\n" + matches.map { "ID \($0["id"] ?? "?") · \($0["head_sha"] ?? "?") · \($0["name"] ?? "?") · \($0["status"] ?? "?") · \($0["conclusion"] ?? "?") · \($0["html_url"] ?? "?")" }.joined(separator: "\n")
            default: return "HATA: Bilinmeyen GitHub aracı."
            }
        } catch let failure as Failure { return "HATA: " + failure.text }
        catch { return "HATA: GitHub işlemi tamamlanamadı. Ağ/iptal/yanıt sorunu; yazma sonucu belirsizse dalı kontrol et." }
    }
}

struct TestFlightSettingsView: View {
    @State private var app = "SlayerAI"
    @State private var status = ""
    @State private var sha = ""
    @State private var preparedApp = ""
    @State private var confirm = false
    @State private var busy = false
    var body: some View {
        Form {
            Section("Yayın") {
                Picker("Uygulama", selection: $app) {
                    Text("SlayerAI").tag("SlayerAI")
                    Text("SlayerOrigins").tag("SlayerOrigins")
                    Text("İkisi").tag("both")
                }
                Button("Main commit'i kontrol et ve gönder") {
                    busy = true
                    preparedApp = app
                    Task {
                        let result = await GitHubTools.run("github_testflight_prepare", [:], repository: GitHubConnection.repository)
                        status = result
                        if let match = result.range(of: #"[0-9a-f]{40}"#, options: .regularExpression), !result.hasPrefix("HATA") {
                            sha = String(result[match]); confirm = true
                        }
                        busy = false
                    }
                }.disabled(busy)
                Button("Son yayının durumunu yenile") {
                    busy = true
                    Task {
                        status = await GitHubTools.run("github_testflight_status", [:], repository: GitHubConnection.repository)
                        busy = false
                    }
                }.disabled(busy)
                if busy { ProgressView() }
            }
            Section("Sonuç") { Text(status.isEmpty ? "Henüz işlem yok." : status).textSelection(.enabled) }
            Section("Bilgi") { Text("Yayın yalnız main commit'inden yapılır. Apple'ın TestFlight işleme süresi GitHub yükleme sonucundan bağımsızdır. GitHub bağlantısında Actions Read and write yetkisi gerekli.") }
        }
        .navigationTitle("TestFlight")
        .confirmationDialog("TestFlight'a gönder", isPresented: $confirm, titleVisibility: .visible) {
            Button("Derle ve yükle") {
                busy = true
                Task {
                    status = await GitHubTools.run("github_testflight_dispatch", ["app":preparedApp, "sha":sha], repository: GitHubConnection.repository)
                    busy = false
                }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: { Text("\(preparedApp) · main · \(sha)\nBu commit Apple TestFlight'a yüklenmek üzere derlenecek.") }
    }
}
