import Foundation
import CryptoKit
import SlayerKit

enum AdvancedLocalTools {
    static let definitions = [
        AITool(name: "scientific_calculate", description: "Gerçek yerel Double bilimsel hesap. ASCII ifade: + - * / ^, parantez, e/ pi, sqrt, abs, ln, log10, exp, sin cos tan. Trigonometri degree veya radian. Tam büyük tamsayı için calculate_integer.", schema: #"{"type":"object","properties":{"expression":{"type":"string"},"angle":{"type":"string","enum":["radian","degree"]}},"required":["expression"]}"#),
        AITool(name: "text_inspect", description: "Verilen metnin yerel sözcük, satır, karakter, UTF-8 bayt ve SHA256 değerini, isteğe bağlı tam alt dizge sayısını hesapla. Dosyanın ham bayt hash'i değildir.", schema: #"{"type":"object","properties":{"text":{"type":"string"},"find":{"type":"string"}},"required":["text"]}"#),
        AITool(name: "create_chart", description: "Verilen gerçek sayısal değerlerden yerel vektör PDF çizgi veya sütun grafiği oluştur. name .pdf, labels ile values eşit uzunlukta (2–100), başlık ve birim açık olmalı; değer uydurma.", schema: #"{"type":"object","properties":{"name":{"type":"string"},"title":{"type":"string"},"kind":{"type":"string","enum":["line","bar"]},"unit":{"type":"string"},"labels":{"type":"array","items":{"type":"string"}},"values":{"type":"array","items":{"type":"number"}}},"required":["name","title","kind","unit","labels","values"]}"#)
    ]
    static func calculate(_ a: [String: Any]) -> String {
        guard let text = a["expression"] as? String else { return "HATA: expression gerekli." }
        let angle = a["angle"] as? String ?? "radian"
        guard ["radian","degree"].contains(angle), let value = try? ScientificExpression.evaluate(text, degrees: angle == "degree") else { return "HATA: Geçersiz ifade, tanımsız işlem veya sonlu olmayan sonuç." }
        return "Yerel Double hesap (yaklaşık) · \(angle)\n\(text) = \(String(format: "%.15g", value))"
    }
    static func inspect(_ a: [String: Any]) -> String {
        guard let text = a["text"] as? String, text.utf8.count <= 256_000 else { return "HATA: Metin gerekli; 256 KB sınırı." }
        let bytes = Data(text.utf8)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).count
        let lines = text.isEmpty ? 0 : text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines).count
        var result = "Karakter=\(text.count) | UTF8 bayt=\(bytes.count) | Sözcük=\(words) | Satır=\(lines)\nUTF8 SHA256=\(digest)"
        if let find = a["find"] as? String, !find.isEmpty {
            result += "\nBirebir örtüşmeyen eşleşme=\(text.components(separatedBy: find).count - 1)"
        }
        return result
    }
}
