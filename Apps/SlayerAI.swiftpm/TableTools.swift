import Foundation
import SlayerKit

/// Delimited text analysis. Never executes spreadsheet formulae or infers locale.
enum TableTools {
    static let definition = AITool(name: "analyze_table", description: "Bağlı klasördeki CSV/TSV (Numbers dışa aktarımı) dosyasını doğrudan cihazda analiz eder. Önce x olmadan sütunları ve satır sayısını gör, sonra 1 tabanlı x ve isteğe bağlı y sütunuyla istatistik/regresyon hesapla. Ondalık ayracı ve ayraç açık seçilir; formül çalıştırılmaz, eksik/geçersiz satırlar raporlanır. En çok 8 MB, 10000 veri satırı, 128 sütun. Native .numbers desteklenmez.", schema: #"{"type":"object","properties":{"folder":{"type":"string"},"path":{"type":"string"},"delimiter":{"type":"string","enum":["comma","semicolon","tab"]},"decimal":{"type":"string","enum":["dot","comma"]},"header":{"type":"boolean"},"x":{"type":"integer","minimum":1,"maximum":128},"y":{"type":"integer","minimum":1,"maximum":128}},"required":["folder","path","delimiter","decimal","header"]}"#)
    struct TableError: Error { let message: String }
    static let maxBytes = 8_000_000

    static func parse(_ input: String, delimiter: Character) throws -> [[String]] {
        guard input.utf8.count <= maxBytes else { throw TableError(message: "Dosya 8 MB sınırını aşıyor.") }
        var text = input
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var rows: [[String]] = [], row: [String] = [], field = ""
        var quoted = false, closed = false, touched = false
        func addField() throws {
            guard row.count < 128 else { throw TableError(message: "128 sütun sınırı aşıldı.") }
            row.append(field); field = ""; closed = false
        }
        func addRow() throws {
            try addField()
            guard rows.count < 10001 else { throw TableError(message: "10000 veri satırı sınırı aşıldı.") }
            rows.append(row); row = []; touched = false
        }
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            let next = text.index(after: i)
            if quoted {
                if c == "\"" {
                    if next < text.endIndex, text[next] == "\"" {
                        field.append("\""); i = text.index(after: next); continue
                    }
                    quoted = false; closed = true
                } else { field.append(c) }
            } else if c == delimiter {
                try addField(); touched = true
            } else if c == "\n" {
                try addRow()
            } else if closed {
                throw TableError(message: "Kapanan tırnaktan sonra geçersiz karakter; satır \(rows.count + 1).")
            } else if c == "\"" {
                guard field.isEmpty else { throw TableError(message: "Geçersiz tırnak; satır \(rows.count + 1).") }
                quoted = true; touched = true
            } else { field.append(c); touched = true }
            i = next
        }
        guard !quoted else { throw TableError(message: "Kapanmamış tırnak.") }
        if touched || !row.isEmpty || !field.isEmpty || closed { try addRow() }
        guard let first = rows.first, !first.isEmpty else { throw TableError(message: "Boş tablo.") }
        for (idx, r) in rows.enumerated() where r.count != first.count {
            throw TableError(message: "Satır \(idx + 1): \(r.count) sütun; beklenen \(first.count). Ayraç ve dışa aktarımı kontrol et.")
        }
        return rows
    }

    static func number(_ field: String, decimalComma: Bool) -> Double? {
        let raw = field.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = decimalComma ? #"^[+-]?(?:[0-9]+(?:,[0-9]*)?|,[0-9]+)(?:[eE][+-]?[0-9]+)?$"# : #"^[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"#
        guard raw.range(of: pattern, options: .regularExpression) != nil,
              let value = Double(decimalComma ? raw.replacingOccurrences(of: ",", with: ".") : raw),
              value.isFinite, abs(value) <= 1e100 else { return nil }
        return value
    }
    static func analyze(_ text: String, _ args: [String: Any]) -> String {
        let d: Character
        switch args["delimiter"] as? String {
        case "comma": d = ","
        case "semicolon": d = ";"
        case "tab": d = "\t"
        default: return "HATA: Geçerli ayraç seç."
        }
        guard let decimal = args["decimal"] as? String, ["dot","comma"].contains(decimal),
              let header = args["header"] as? Bool else { return "HATA: decimal ve header gerekli." }
        do {
            let rows = try parse(text, delimiter: d)
            let width = rows[0].count
            let data = header ? rows.dropFirst() : rows[...]
            guard data.count <= 10000 else { return "HATA: 10000 veri satırı sınırı aşıldı." }
            let labels = header ? rows[0] : (1...width).map { "Sütun \($0)" }
            var result = "TABLO · \(data.count) veri satırı · \(width) sütun · başlık=\(header) · ondalık=\(decimal)\n"
            if args["x"] == nil {
                guard args["y"] == nil else { return "HATA: y ile birlikte x gerekli." }
                let columns = labels.enumerated().map { idx, label in
                    let safe = label.replacingOccurrences(of: "\n", with: " ")
                    return "\(idx + 1): \(safe.prefix(80))"
                }.joined(separator: "\n")
                return result + columns + "\nİstatistik için x; eşleştirilmiş regresyon için x ve y seç."
            }
            guard let xi = args["x"] as? Int, (1...width).contains(xi) else { return "HATA: x sütunu geçersiz." }
            let yi = args["y"] as? Int
            if args["y"] != nil {
                guard let yi, (1...width).contains(yi), yi != xi else { return "HATA: y sütunu geçersiz veya x ile aynı." }
            }
            var x: [Double] = [], y: [Double] = []
            var xMissing = 0, xInvalid = 0, yMissing = 0, yInvalid = 0
            for row in data {
                let rawX = row[xi - 1]
                let a = number(rawX, decimalComma: decimal == "comma")
                if a == nil {
                    if rawX.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { xMissing += 1 } else { xInvalid += 1 }
                }
                if let yi {
                    let rawY = row[yi - 1], b = number(rawY, decimalComma: decimal == "comma")
                    if b == nil {
                        if rawY.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { yMissing += 1 } else { yInvalid += 1 }
                    }
                    if let a, let b { x.append(a); y.append(b) }
                } else if let a { x.append(a) }
            }
            result += "x=\(xi), eksik=\(xMissing), sayısal olmayan/geçersiz=\(xInvalid)"
            if let yi { result += "\ny=\(yi), eksik=\(yMissing), sayısal olmayan/geçersiz=\(yInvalid)" }
            result += "\nKullanılan satır=\(x.count), dışlanan satır=\(data.count - x.count). Çift sütunda yalnız ikisi de sayısal olan aynı satırlar kullanılır. Binlik ayraç, tarih ve formül yorumlanmaz.\n"
            guard !x.isEmpty else { return result + "Hesaplanabilir satır yok." }
            var values: [String: Any] = ["x": x]
            if yi != nil { values["y"] = y }
            return result + ScientificTools.run(values)
        } catch let e as TableError { return "HATA: " + e.message }
        catch { return "HATA: Tablo işlenemedi." }
    }
}
