import Foundation
import SlayerKit

/// Local, read-only fixtures. No account access, uploads, private data or API calls.
enum SelfCheck {
    struct Check {
        let name: String
        let passed: Bool
    }
    static let definitions = [
        AITool(name: "self_check", description: "Gerçek yerel tanı testlerini çalıştırır; geçen/kalan testler ve denenmeyen entegrasyonları bildirir. Ağ ve kişisel veri yok.", schema: #"{"type":"object","properties":{}}"#),
        AITool(name: "audit_current_run", description: "Bu yanıtın önceki araç çağrılarının sonuç durumunu gösterir. Sonuç dönmesi dış işlemin başarı kanıtı değildir. Geçmiş sohbetleri veya arka plan işlerini taramaz.", schema: #"{"type":"object","properties":{}}"#)
    ]
    static func run() -> [Check] {
        let regression = ScientificTools.run(["x": [1.0, 2.0, 3.0], "y": [3.0, 5.0, 7.0]])
        let table = TableTools.analyze("x;y\n1,5;3\n2,5;5\n;8\nabc;9", ["delimiter":"semicolon", "decimal":"comma", "header":true, "x":1, "y":2])
        let badTable = TableTools.analyze("x,y\n1", ["delimiter":"comma", "decimal":"dot", "header":true])
        let random = LocalAgentTools.random(["min":7, "max":7, "count":3])
        var delta = AIUsageDelta()
        delta.input = 10; delta.cached = 5; delta.output = 3
        delta.inputReported = true; delta.outputReported = true
        let anthropic = AIUsageEvent(delta: delta, provider: .anthropic, model: "fixture")
        let openai = AIUsageEvent(delta: delta, provider: .openai, model: "fixture")
        return [
            Check(name:"API kullanım normalizasyonu", passed: anthropic.input == 15 && openai.input == 10 && AIUsageEvent.report([anthropic]).contains("toplam 18")),
            Check(name:"Dosya içi arama ve Unicode offset", passed: FileSearchCore.search("İlk alfa ALFA", query: "alfa").contains("offset=4") && !FileSearchCore.search("İlk alfa ALFA", query: "alfa", offset: 8).contains("offset=4")),
            Check(name:"Büyük tam sayı çarpımı", passed: LocalAgentTools.calculate("1564981561966815", "1519651651616", "multiply") == "2378226815391457864133123040"),
            Check(name:"İşaretli toplama/çıkarma", passed: LocalAgentTools.calculate("-100", "35", "add") == "-65" && LocalAgentTools.calculate("2", "9", "subtract") == "-7"),
            Check(name:"Geçersiz sayı reddi", passed: LocalAgentTools.calculate("1.2", "2", "add").hasPrefix("HATA:")),
            Check(name:"İstatistik ve regresyon", passed: regression.contains("mean=2.0") && regression.contains("slope=2.0") && regression.contains("intercept=1.0")),
            Check(name:"Eşleşmeyen örnek reddi", passed: ScientificTools.run(["x":[1.0,2.0],"y":[1.0]]).hasPrefix("HATA:")),
            Check(name:"CSV ondalık ve eksik kayıt", passed: table.contains("Kullanılan satır=2, dışlanan satır=2") && table.contains("mean=2.0") && table.contains("slope=2.0")),
            Check(name:"Hatalı tablo reddi", passed: badTable.hasPrefix("HATA:")),
            Check(name:"RNG sabit aralık ve geçersiz sınır", passed: random == "VERIFIED · cihaz RNG · 7, 7, 7" && LocalAgentTools.random(["min":8,"max":7]).hasPrefix("HATA:")),
            Check(name:"Asistan bellek kategorisi", passed: MemoryStore.Category.infer("assistant-method") == .assistant && MemoryStore.Category.assistant.folder == "assistant"),
            Check(name:"Bellek gizli anahtar filtresi", passed: MemoryStore.containsSecret("api_key: fixture-only") && !MemoryStore.containsSecret("Bilimsel yanıtları kaynakla doğrula.")),
            Check(name:"Araç sonucu/hata ayrımı", passed: ToolAudit.status("  HATA: örnek") == .error && ToolAudit.status("") == .unknown && ToolAudit.status("TestFlight derlemesi istendi: örnek", tool:"github_testflight_dispatch") == .pending && ToolAudit.status("42") == .returned)
        ]
    }
    static func report(_ checks: [Check]) -> String {
        let passed = checks.filter(\.passed).count
        return "YEREL DENETİM · \(passed)/\(checks.count) PASS\n" + checks.map { "\($0.passed ? "PASS" : "FAIL") · \($0.name)" }.joined(separator: "\n") +
        "\n\nNOT TESTED · Canlı model API, internet, GitHub yazma, TestFlight, gerçek bellek dosyasına yazma ve iCloud eşitleme, HealthKit, Python sunucusu ve arka plan sürekliliği. RNG testi dağılım kalitesini ispatlamaz. Bu rapor yalnız mevcut yerel örnekleri kapsar."
    }
}

/// Conservative classification: a tool returning text does not prove success.
enum ToolAudit {
    enum Status: String { case returned = "RESULT_RETURNED", error = "ERROR", pending = "PENDING", unknown = "UNKNOWN" }
    static func status(_ result: String, tool: String = "") -> Status {
        let value = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return .unknown }
        if value.hasPrefix("HATA") { return .error }
        if tool == "github_testflight_dispatch" && value.hasPrefix("TestFlight derlemesi istendi:") { return .pending }
        if tool == "github_testflight_status" && (value.contains("henüz görünmüyor") || value.contains("Yükleme henüz doğrulanmadı")) { return .unknown }
        if ["python_run", "python_status"].contains(tool) {
            // These results can represent asynchronous jobs; never infer a completed execution.
            return .unknown
        }
        return .returned
    }
}
