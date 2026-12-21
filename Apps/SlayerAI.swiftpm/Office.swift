import Foundation
import Compression
import PDFKit

/// Küçük, salt-okunur ZIP okuyucu (docx/xlsx için). Yalnız "stored" ve "deflate" girdilerini açar.
struct ZipArchive {
    struct Entry { var method: Int; var compressed: Int; var size: Int; var offset: Int }

    private let bytes: [UInt8]
    private(set) var entries: [String: Entry] = [:]

    private func u16(_ o: Int) -> Int { Int(bytes[o]) | Int(bytes[o + 1]) << 8 }
    private func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }

    init?(data: Data) {
        bytes = [UInt8](data)
        guard bytes.count > 22 else { return nil }
        var eocd = -1
        var i = bytes.count - 22
        let lower = max(0, bytes.count - 22 - 65_535)
        while i >= lower {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4b, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { return nil }
        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        for _ in 0..<count {
            guard p + 46 <= bytes.count, u32(p) == 0x02014b50 else { break }
            let nameLength = u16(p + 28), extra = u16(p + 30), comment = u16(p + 32)
            guard p + 46 + nameLength <= bytes.count else { break }
            let name = String(decoding: bytes[(p + 46)..<(p + 46 + nameLength)], as: UTF8.self)
            entries[name] = Entry(method: u16(p + 10), compressed: u32(p + 20), size: u32(p + 24), offset: u32(p + 42))
            p += 46 + nameLength + extra + comment
        }
        guard !entries.isEmpty else { return nil }
    }

    func data(for name: String) -> Data? {
        guard let e = entries[name], e.offset + 30 <= bytes.count, u32(e.offset) == 0x04034b50 else { return nil }
        let start = e.offset + 30 + u16(e.offset + 26) + u16(e.offset + 28)
        guard start + e.compressed <= bytes.count, e.size <= 60_000_000 else { return nil }
        let packed = Data(bytes[start..<(start + e.compressed)])
        if e.method == 0 { return packed }
        guard e.method == 8, e.size > 0, !packed.isEmpty else { return e.size == 0 ? Data() : nil }
        var out = [UInt8](repeating: 0, count: e.size)
        let written = packed.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
            out.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, e.size,
                                          src.bindMemory(to: UInt8.self).baseAddress!, packed.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        return written > 0 ? Data(out.prefix(written)) : nil
    }
}

private final class AttributeCollector: NSObject, XMLParserDelegate {
    let name: String
    var found: [[String: String]] = []
    init(name: String) { self.name = name }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == name { found.append(attributeDict) }
    }
}

private final class DocxParser: NSObject, XMLParserDelegate {
    var out = ""
    private var inText = false
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "w:t": inText = true
        case "w:tab": out += "\t"
        case "w:br": out += "\n"
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if inText { out += string } }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "w:t" { inText = false } else if elementName == "w:p" { out += "\n" }
    }
}

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var current = ""
    private var inSI = false, inT = false, inPhonetic = false
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "si": inSI = true; current = ""
        case "rPh": inPhonetic = true
        case "t": inT = true
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if inSI && inT && !inPhonetic { current += string } }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "si": strings.append(current); inSI = false
        case "rPh": inPhonetic = false
        case "t": inT = false
        default: break
        }
    }
}

private final class SheetParser: NSObject, XMLParserDelegate {
    let shared: [String]
    var rows: [[Int: String]] = []
    private var row: [Int: String] = [:]
    private var rowNumber = 0
    var rowNumbers: [Int] = []
    private var column = 0, type = "", value = "", inline = ""
    private var inV = false, inT = false

    init(shared: [String]) { self.shared = shared }

    private static func columnIndex(_ ref: String) -> Int {
        var n = 0
        for ch in ref.uppercased().unicodeScalars where ch.value >= 65 && ch.value <= 90 { n = n * 26 + Int(ch.value - 64) }
        return max(0, n - 1)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "row": row = [:]; rowNumber = Int(attributeDict["r"] ?? "") ?? (rowNumber + 1)
        case "c":
            column = Self.columnIndex(attributeDict["r"] ?? "")
            type = attributeDict["t"] ?? ""
            value = ""; inline = ""
        case "v": inV = true
        case "t": inT = true
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inV { value += string } else if inT { inline += string }
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "v": inV = false
        case "t": inT = false
        case "c":
            var text = value
            if type == "s", let i = Int(value), shared.indices.contains(i) { text = shared[i] }
            else if type == "inlineStr" { text = inline }
            else if type == "b" { text = value == "1" ? "DOĞRU" : "YANLIŞ" }
            if !text.isEmpty { row[column] = text }
        case "row":
            rows.append(row)
            rowNumbers.append(rowNumber)
        default: break
        }
    }
}

private final class SlideTextParser: NSObject, XMLParserDelegate {
    var text = ""
    private var inText = false
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        if elementName == "a:t" { inText = true }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if inText { text += string } }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "a:t" { inText = false }
        if elementName == "a:p" { text += "\n" }
    }
}

enum Office {
    /// Presentation-order text boxes only; embedded images, charts and notes are not extracted.
    static func pptxText(_ data: Data) -> String? {
        guard let zip = ZipArchive(data: data), let main = zip.data(for: "ppt/presentation.xml"),
              let rel = zip.data(for: "ppt/_rels/presentation.xml.rels") else { return nil }
        func attributes(_ data: Data, _ name: String) -> [[String: String]]? {
            let c = AttributeCollector(name: name), parser = XMLParser(data: data)
            parser.delegate = c
            return parser.parse() ? c.found : nil
        }
        guard let ids = attributes(main, "p:sldId"), !ids.isEmpty, let rs = attributes(rel, "Relationship") else { return nil }
        var targets: [String: String] = [:]
        for r in rs {
            if let id = r["Id"], let target = r["Target"], r["Type"]?.hasSuffix("/slide") == true {
                let path = target.hasPrefix("/") ? String(target.dropFirst()) : "ppt/" + target
                if path.hasPrefix("ppt/slides/"), !path.contains("..") { targets[id] = path }
            }
        }
        var out: [String] = []
        for (i, row) in ids.prefix(200).enumerated() {
            guard let id = row["r:id"], let path = targets[id], let bytes = zip.data(for: path) else { return nil }
            let c = SlideTextParser(), parser = XMLParser(data: bytes)
            parser.delegate = c
            guard parser.parse() else { return nil }
            out.append("## Slayt \(i + 1)\n" + c.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if ids.count > 200 { out.append("[\(ids.count - 200) slayt daha; metin çıkarımı sınırlandı]") }
        return out.joined(separator: "\n\n")
    }

    static func text(_ data: Data, ext: String) -> String? {
        switch ext {
        case "docx": return docxText(data)
        case "xlsx": return xlsxText(data)
        case "pptx": return pptxText(data)
        default: return nil
        }
    }
    static func docxText(_ data: Data) -> String? {
        guard let zip = ZipArchive(data: data), let xml = zip.data(for: "word/document.xml") else { return nil }
        let delegate = DocxParser()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        return delegate.out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Her sayfa "## Sayfa adı" başlığı altında, sekmeyle ayrılmış satırlar olarak döner.
    static func xlsxText(_ data: Data) -> String? {
        guard let zip = ZipArchive(data: data) else { return nil }

        var shared: [String] = []
        if let d = zip.data(for: "xl/sharedStrings.xml") {
            let p = SharedStringsParser()
            let parser = XMLParser(data: d)
            parser.delegate = p
            parser.parse()
            shared = p.strings
        }

        func elements(_ file: String, _ name: String) -> [[String: String]] {
            guard let d = zip.data(for: file) else { return [] }
            let c = AttributeCollector(name: name)
            let parser = XMLParser(data: d)
            parser.delegate = c
            parser.parse()
            return c.found
        }

        var targets: [String: String] = [:]
        for r in elements("xl/_rels/workbook.xml.rels", "Relationship") {
            if let id = r["Id"], let t = r["Target"] { targets[id] = t.hasPrefix("/") ? String(t.dropFirst()) : "xl/" + t }
        }
        var sheets: [(name: String, path: String)] = []
        for s in elements("xl/workbook.xml", "sheet") {
            if let name = s["name"], let rid = s["r:id"], let path = targets[rid] { sheets.append((name, path)) }
        }
        if sheets.isEmpty {
            let files = zip.entries.keys.filter { $0.hasPrefix("xl/worksheets/sheet") && $0.hasSuffix(".xml") }.sorted()
            sheets = files.enumerated().map { ("Sayfa \($0.offset + 1)", $0.element) }
        }
        guard !sheets.isEmpty else { return nil }

        var out: [String] = []
        for sheet in sheets {
            guard let d = zip.data(for: sheet.path) else { out.append("## \(sheet.name) [Sayfa çıkarılamadı: ZIP okuma veya açılmış öğe boyutu sınırı.]"); continue }
            let p = SheetParser(shared: shared)
            let parser = XMLParser(data: d)
            parser.delegate = p
            guard parser.parse() else { return nil }
            out.append("## \(sheet.name) (R = kaynak satır numarası; formüller varsa saklanan değerler)")
            for (index, row) in p.rows.prefix(20000).enumerated() {
                let actualWidth = (row.keys.max() ?? -1) + 1
                let width = min(actualWidth, 1024)
                let line = (0..<width).map { row[$0] ?? "" }.joined(separator: "\t")
                out.append("R\(p.rowNumbers[index])\t" + line + (actualWidth > width ? "\t[ek sütunlar kesildi]" : ""))
            }
            if p.rows.count > 20000 { out.append("[… \(p.rows.count - 20000) satır daha]") }
        }
        return out.joined(separator: "\n")
    }
}

/// Dosya adına göre düz metin çıkarır; desteklenmeyen biçimlerde nil.
enum TextExtractor {
    static let unreadable: Set<String> = ["numbers", "pages", "key", "xls", "doc", "ppt", "odt", "ods", "rtf"]

    static func hint(for ext: String) -> String? {
        guard unreadable.contains(ext.lowercased()) else { return nil }
        switch ext.lowercased() {
        case "numbers": return "Numbers dosyası doğrudan okunamaz. Numbers'ta Dosya › Dışa Aktar › Excel (.xlsx) ya da CSV yapıp onu ver."
        case "pages", "key": return "Bu Apple belgesi doğrudan okunamaz. Dışa aktarıp PDF ya da Word (.docx) olarak ver."
        default: return "Bu biçim okunamaz; .xlsx, .docx, PDF, CSV ya da düz metin olarak dışa aktar."
        }
    }

    static func extract(url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return PDFDocument(url: url)?.string }
        guard let data = try? Data(contentsOf: url) else { return nil }
        switch ext {
        case "docx": return Office.docxText(data)
        case "xlsx": return Office.xlsxText(data)
        case "pptx": return Office.pptxText(data)
        default: return FileStore.decode(data)
        }
    }
}
