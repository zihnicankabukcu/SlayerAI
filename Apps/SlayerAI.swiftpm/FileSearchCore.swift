import Foundation

enum FileSearchCore {
    static func search(_ text: String, query: String, offset: Int = 0) -> String {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, q.count <= 200 else { return "HATA: Geçersiz sorgu." }
        let start = text.index(text.startIndex, offsetBy: max(0, offset), limitedBy: text.endIndex) ?? text.endIndex
        var cursor = start
        var pos = text.distance(from: text.startIndex, to: start)
        var results: [String] = []
        while cursor < text.endIndex, results.count < 12,
              let r = text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive], range: cursor..<text.endIndex) {
            let hit = pos + text.distance(from: cursor, to: r.lowerBound)
            let lo = text.index(r.lowerBound, offsetBy: -150, limitedBy: text.startIndex) ?? text.startIndex
            let hi = text.index(r.upperBound, offsetBy: 150, limitedBy: text.endIndex) ?? text.endIndex
            results.append("offset=\(hit): " + String(text[lo..<hi]))
            pos = hit + text.distance(from: r.lowerBound, to: r.upperBound)
            cursor = r.upperBound
        }
        guard !results.isEmpty else { return "Bu konumdan sonra eşleşme yok." }
        return results.joined(separator: "\n\n") + (results.count == 12 && cursor < text.endIndex ? "\n\nDevam: offset=\(pos)" : "")
    }
}
