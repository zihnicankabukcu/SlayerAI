import Foundation
import CoreFoundation

enum DocumentError: LocalizedError {
    case invalid(String)
    var errorDescription: String? {
        if case .invalid(let detail) = self { return "Belge üretimi: " + detail }
        return nil
    }
}

/// Native, macro-free editable Office packages. User text is XML-escaped; it is never XML markup.
enum DocumentEngine {
    static let extensions: Set<String> = ["docx", "xlsx", "pptx"]
    static let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
    static let relNS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    static let packageNS = "http://schemas.openxmlformats.org/package/2006/relationships"
    static let typeNS = "http://schemas.openxmlformats.org/package/2006/content-types"
    static let mime = "application/vnd.openxmlformats-officedocument."
    static let wordNS = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    static let sheetNS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    static let pNS = "http://schemas.openxmlformats.org/presentationml/2006/main"
    static let aNS = "http://schemas.openxmlformats.org/drawingml/2006/main"

    static func create(ext: String, content: String) throws -> Data {
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, content.utf8.count <= 1_000_000,
              validXML(content) else { throw DocumentError.invalid("Boş, geçersiz karakterli veya 1 MB üstü girdi") }
        switch ext {
        case "docx": return try DocumentZip.make(word(content))
        case "xlsx": return try DocumentZip.make(workbook(content))
        case "pptx": return try DocumentZip.make(presentation(content))
        default: throw DocumentError.invalid("Bilinmeyen biçim")
        }
    }

    static func validXML(_ s: String) -> Bool {
        s.unicodeScalars.allSatisfy { u in
            let v = u.value
            return v == 9 || v == 10 || v == 13 || (0x20...0xd7ff).contains(v) || (0xe000...0xfffd).contains(v) || (0x10000...0x10ffff).contains(v)
        }
    }
    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;").replacingOccurrences(of: "\r", with: "&#13;")
    }
    static func types(_ overrides: [(String, String)]) -> String {
        xml + "<Types xmlns=\"\(typeNS)\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
        overrides.map { "<Override PartName=\"/\($0.0)\" ContentType=\"\(mime)\($0.1)\"/>" }.joined() + "</Types>"
    }
    static func rels(_ relations: [(String, String, String)]) -> String {
        xml + "<Relationships xmlns=\"\(packageNS)\">" + relations.map {
            "<Relationship Id=\"\($0.0)\" Type=\"\(relNS)/\($0.1)\" Target=\"\($0.2)\"/>"
        }.joined() + "</Relationships>"
    }

    private static func word(_ content: String) throws -> [String: String] {
        let lines = content.components(separatedBy: .newlines)
        guard lines.count <= 15_000 else { throw DocumentError.invalid("Word satır sınırı") }
        let body = lines.map { line -> String in
            var text = line, style = "Normal"
            if line.hasPrefix("# ") { style = "Title"; text = String(line.dropFirst(2)) }
            else if line.hasPrefix("## ") { style = "Heading1"; text = String(line.dropFirst(3)) }
            else if line.hasPrefix("### ") { style = "Heading2"; text = String(line.dropFirst(4)) }
            else if line.hasPrefix("- ") || line.hasPrefix("* ") { style = "Bullet"; text = "• " + String(line.dropFirst(2)) }
            let runs = text.components(separatedBy: "\t").map { "<w:t xml:space=\"preserve\">\(escape($0))</w:t>" }.joined(separator: "<w:tab/>")
            return "<w:p><w:pPr><w:pStyle w:val=\"\(style)\"/></w:pPr><w:r>\(runs)</w:r></w:p>"
        }.joined()
        func style(_ id: String, _ name: String, _ size: Int, _ color: String, _ bold: Bool, _ spacing: String, _ indent: String = "") -> String {
            "<w:style w:type=\"paragraph\" w:styleId=\"\(id)\"><w:name w:val=\"\(name)\"/><w:pPr>\(spacing)\(indent)</w:pPr><w:rPr><w:rFonts w:ascii=\"Calibri\" w:hAnsi=\"Calibri\"/><w:color w:val=\"\(color)\"/><w:sz w:val=\"\(size)\"/>\(bold ? "<w:b/>" : "")</w:rPr></w:style>"
        }
        let normal = style("Normal", "Normal", 23, "263449", false, "<w:spacing w:after=\"120\" w:line=\"300\" w:lineRule=\"auto\"/>")
        let title = style("Title", "Title", 46, "12263A", true, "<w:keepNext/><w:spacing w:before=\"100\" w:after=\"240\"/>")
        let h1 = style("Heading1", "heading 1", 32, "126B80", true, "<w:keepNext/><w:spacing w:before=\"240\" w:after=\"120\"/>")
        let h2 = style("Heading2", "heading 2", 27, "263449", true, "<w:keepNext/><w:spacing w:before=\"180\" w:after=\"80\"/>")
        let bullet = style("Bullet", "Bullet", 23, "263449", false, "<w:spacing w:after=\"80\"/>", "<w:ind w:left=\"360\"/>")
        let styles = xml + "<w:styles xmlns:w=\"\(wordNS)\">" + normal + title + h1 + h2 + bullet + "</w:styles>"
        return [
            "[Content_Types].xml": types([("word/document.xml","wordprocessingml.document.main+xml"),("word/styles.xml","wordprocessingml.styles+xml")]),
            "_rels/.rels": rels([("rId1","officeDocument","word/document.xml")]),
            "word/_rels/document.xml.rels": rels([("rId1","styles","styles.xml")]),
            "word/styles.xml": styles,
            "word/document.xml": xml + "<w:document xmlns:w=\"\(wordNS)\"><w:body>\(body)<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"1200\" w:right=\"1200\" w:bottom=\"1200\" w:left=\"1200\" w:header=\"500\" w:footer=\"500\" w:gutter=\"0\"/></w:sectPr></w:body></w:document>"
        ]
    }

    static func json(_ content: String) throws -> [String: Any] {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(content.utf8)), let root = obj as? [String: Any] else {
            throw DocumentError.invalid("Geçerli JSON nesnesi gerekli")
        }
        return root
    }
    static func column(_ index: Int) -> String {
        var n = index + 1, result = ""
        while n > 0 {
            let digit = (n - 1) % 26
            result = String(UnicodeScalar(65 + digit)!) + result
            n = (n - 1) / 26
        }
        return result
    }

    private static func workbook(_ content: String) throws -> [String: String] {
        guard let sheets = try json(content)["sheets"] as? [[String: Any]], (1...20).contains(sheets.count) else {
            throw DocumentError.invalid("Excel için 1–20 sheets nesnesi gerekli")
        }
        var entries: [String: String] = [:], names = Set<String>(), sheetTags = "", relationships: [(String,String,String)] = []
        var overrides = [("xl/workbook.xml","spreadsheetml.sheet.main+xml"),("xl/styles.xml","spreadsheetml.styles+xml")]
        var count = 0
        for (i,sheet) in sheets.enumerated() {
            guard let name = sheet["name"] as? String, !name.isEmpty, name.utf16.count <= 31, validXML(name),
                  name == name.trimmingCharacters(in: .whitespacesAndNewlines), !name.hasPrefix("'"), !name.hasSuffix("'"),
                  name.rangeOfCharacter(from: CharacterSet(charactersIn: "[]:*?/\\").union(.controlCharacters)) == nil,
                  names.insert(name.lowercased()).inserted, let rows = sheet["rows"] as? [[Any]], (1...5000).contains(rows.count),
                  rows.allSatisfy({ $0.count <= 64 }) else { throw DocumentError.invalid("Geçersiz sayfa adı/satır; 5000 satır, 64 sütun") }
            let width = rows.map(\.count).max() ?? 0
            guard width > 0 else { throw DocumentError.invalid("Boş çalışma sayfası") }
            count += rows.reduce(0) { $0 + $1.count }
            guard count <= 50_000 else { throw DocumentError.invalid("Toplam 50000 hücre sınırı") }
            var widths = Array(repeating: 12, count: width), rowXML = ""
            for (ri,row) in rows.enumerated() {
                var cells = ""
                for (ci, value) in row.enumerated() {
                    let ref = column(ci) + String(ri + 1), style = ri == 0 ? "1" : "0"
                    if value is NSNull { continue }
                    if let s = value as? String {
                        guard validXML(s), s.utf16.count <= 32767 else { throw DocumentError.invalid("Hücre metni geçersiz/çok uzun") }
                        widths[ci] = max(widths[ci], min(48, s.count + 3))
                        cells += "<c r=\"\(ref)\" s=\"\(style)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escape(s))</t></is></c>"
                    } else if let n = value as? NSNumber {
                        guard n.doubleValue.isFinite else { throw DocumentError.invalid("Sonlu olmayan sayı") }
                        let isBool = CFGetTypeID(n) == CFBooleanGetTypeID()
                        let text = isBool ? (n.boolValue ? "1" : "0") : n.stringValue
                        cells += "<c r=\"\(ref)\" s=\"\(style)\" t=\"\(isBool ? "b" : "n")\"><v>\(text)</v></c>"
                    } else { throw DocumentError.invalid("Hücre yalnız metin, sayı, boolean veya null olabilir") }
                }
                rowXML += "<row r=\"\(ri + 1)\">\(cells)</row>"
            }
            let n = i + 1, path = "xl/worksheets/sheet\(n).xml"
            let cols = widths.enumerated().map { "<col min=\"\($0.offset + 1)\" max=\"\($0.offset + 1)\" width=\"\($0.element)\" customWidth=\"1\"/>" }.joined()
            entries[path] = xml + "<worksheet xmlns=\"\(sheetNS)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/><selection pane=\"bottomLeft\" activeCell=\"A2\" sqref=\"A2\"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight=\"15\"/><cols>\(cols)</cols><sheetData>\(rowXML)</sheetData></worksheet>"
            sheetTags += "<sheet name=\"\(escape(name))\" sheetId=\"\(n)\" r:id=\"rId\(n)\"/>"
            relationships.append(("rId\(n)","worksheet","worksheets/sheet\(n).xml"))
            overrides.append((path,"spreadsheetml.worksheet+xml"))
        }
        relationships.append(("rIdStyles","styles","styles.xml"))
        entries["[Content_Types].xml"] = types(overrides)
        entries["_rels/.rels"] = rels([("rId1","officeDocument","xl/workbook.xml")])
        entries["xl/_rels/workbook.xml.rels"] = rels(relationships)
        entries["xl/workbook.xml"] = xml + "<workbook xmlns=\"\(sheetNS)\" xmlns:r=\"\(relNS)\"><bookViews><workbookView/></bookViews><sheets>\(sheetTags)</sheets></workbook>"
        entries["xl/styles.xml"] = xml + """
        <styleSheet xmlns="\(sheetNS)"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF126B80"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>
        """
        return entries
    }
}
