import Foundation

/// Bounded exact excerpts, not hallucinated summaries or an additional API call.
enum ContextCore {
    static let styleKey = "slayer.context.style.v2"
    static let lengthKey = "slayer.context.length.v2"
    static let recallKey = "slayer.context.recall.v2"
    static let projectRecallKey = "slayer.context.projectRecall.v2"
    static func style(_ raw: String) -> String {
        switch raw {
        case "scientific": return "Akademik ve teknik: yöntem, kanıt, varsayım ve sınırlılık; gereksiz ders anlatma."
        case "direct": return "Doğrudan: önce sonuç, sonra gerekli gerekçe; boş övgü veya yapay itiraz yok."
        case "casual": return "Doğal gündelik Türkçe, duruma uygun ince mizah; ciddi konularda ciddiyet."
        default: return "Bağlama göre doğal, bilimsel veya gündelik; gerekçeli bağımsız muhakeme."
        }
    }
    static func outputTokens(_ raw: String) -> Int {
        switch raw { case "short": return 3000; case "long": return 12000; default: return 8000 }
    }
    static func excerpt(_ value: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        if value.count <= limit { return value }
        if limit < 8 { return String(value.prefix(limit)) }
        let left = (limit - 3) / 2
        return String(value.prefix(left)) + " … " + String(value.suffix(limit - 3 - left))
    }
    static func budgeted(_ rows: [String], budget: Int, maxRows: Int) -> [String] {
        var result: [String] = []
        var remaining = max(0, budget)
        for row in rows where result.count < maxRows {
            guard remaining >= row.count + 2 else { continue }
            result.append(row); remaining -= row.count + 2
        }
        return result
    }
}
