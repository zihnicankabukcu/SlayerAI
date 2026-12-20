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
            Section("Yetkiler") {
                Text("Sadece seçtiğin depo: Contents Read and write, Pull requests Read and write; Actions Read-only (isteğe bağlı). Token iCloud veya modele gönderilmez. Kod yazma ayrı slayer-ai/ dalında ve her işlem için onayla yapılır. Ana dala yazma ve merge yok.")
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
        AITool(name: "github_ci", description: "GitHub Actions son çalıştırmalarını ve sonuçlarını kontrol et.", schema: #"{"type":"object","properties":{"branch":{"type":"string"}}}"#)
    ]
    static let writes: Set<String> = ["github_create_branch", "github_write", "github_open_pr"]
    private static func branchOK(_ b: String) -> Bool {
        b.range(of: #"^slayer-ai/[a-zA-Z0-9_-]{1,80}$"#, options: .regularExpression) != nil
    }
    private static func pathOK(_ p: String) -> Bool {
        !p.hasPrefix("/") && !p.contains("\\") && !p.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0 == "." || $0 == ".." || $0.isEmpty })
    }
    private static func encode(_ p: String) -> String {
        p.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? "" }.joined(separator: "/")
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
            case "github_ci":
                var items = [URLQueryItem(name: "per_page", value: "20")]
                if !branch.isEmpty { items.append(URLQueryItem(name: "branch", value: branch)) }
                let result = try await request(token, root + "/actions/runs", query: items) as? [String: Any]
                let runs = result?["workflow_runs"] as? [[String: Any]] ?? []
                return runs.isEmpty ? "Çalıştırma yok." : runs.map { "\($0["name"] ?? "?") · \($0["status"] ?? "?") · \($0["conclusion"] ?? "?") · \($0["html_url"] ?? "?")" }.joined(separator: "\n")
            default: return "HATA: Bilinmeyen GitHub aracı."
            }
        } catch let failure as Failure { return "HATA: " + failure.text }
        catch { return "HATA: GitHub işlemi tamamlanamadı. Ağ/iptal/yanıt sorunu; yazma sonucu belirsizse dalı kontrol et." }
    }
}
