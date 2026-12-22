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
            if line == "---" { return "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>" }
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


    /// Explicit formula objects only. A deliberately limited local A1 grammar excludes
    /// external workbooks, arbitrary functions, URLs, macros and dynamic references.
    static func formula(_ input: String) throws -> String {
        let value = input.hasPrefix("=") ? String(input.dropFirst()) : input
        guard value.utf8.count <= 512, !value.isEmpty,
              value.range(of: #"^[A-Za-z0-9.$+*/^(),: \t-]+$"#, options: .regularExpression) != nil else {
            throw DocumentError.invalid("Formül: yalnız yerel hücre ve temel aritmetik")
        }
        let pattern = #"\$?[A-Z]{1,2}\$?[1-9][0-9]{0,3}|[0-9]+(?:\.[0-9]+)?|[A-Z]+|[+*/^(),:\-]"#
        let upper = value.uppercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\t", with: "")
        let regex = try NSRegularExpression(pattern: pattern)
        let ns = upper as NSString
        let tokens = regex.matches(in: upper, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
        guard tokens.joined() == upper, tokens.count <= 128 else { throw DocumentError.invalid("Geçersiz formül") }
        var i = 0
        func take(_ t: String) -> Bool {
            guard i < tokens.count, tokens[i] == t else { return false }
            i += 1; return true
        }
        func cell() -> Bool {
            guard i < tokens.count else { return false }
            let t = tokens[i].replacingOccurrences(of: "$", with: "")
            let letters = String(t.prefix(while: { $0.isLetter }))
            let digits = String(t.dropFirst(letters.count))
            guard !letters.isEmpty, let row = Int(digits), (1...5000).contains(row) else { return false }
            let col = letters.utf8.reduce(0) { $0 * 26 + Int($1) - 64 }
            guard (1...64).contains(col) else { return false }
            i += 1; return true
        }
        func atom() -> Bool {
            if take("+") || take("-") { return atom() }
            if take("(") { return expression() && take(")") }
            if i < tokens.count, ["SUM","AVERAGE","MIN","MAX","COUNT"].contains(tokens[i]) {
                i += 1
                guard take("(") else { return false }
                repeat {
                    if cell() {
                        if take(":") && !cell() { return false }
                    } else if !expression() { return false }
                } while take(",")
                return take(")")
            }
            if cell() { return true }
            if i < tokens.count, let n = Double(tokens[i]), n.isFinite { i += 1; return true }
            return false
        }
        func expression() -> Bool {
            guard atom() else { return false }
            while i < tokens.count, ["+","-","*","/","^"].contains(tokens[i]) {
                i += 1
                guard atom() else { return false }
            }
            return true
        }
        guard expression(), i == tokens.count else { throw DocumentError.invalid("Formül desteklenmiyor") }
        return upper
    }

    /// One editable chart per worksheet, referring to the actual worksheet cells.
    static func addChart(_ config: Any, rows: [[Any]], name: String, sheet: Int, width: Int,
                         entries: inout [String: String], overrides: inout [(String,String)]) throws -> String {
        guard let c = config as? [String: Any], let kind = c["type"] as? String, ["bar","line"].contains(kind),
              let title = c["title"] as? String, !title.isEmpty, title.count <= 120, validXML(title),
              let cat = c["categoryColumn"] as? Int, let vals = c["valueColumns"] as? [Int],
              (1...width).contains(cat), (1...5).contains(vals.count), Set(vals).count == vals.count,
              vals.allSatisfy({ (1...width).contains($0) && $0 != cat }), (2...501).contains(rows.count)
        else { throw DocumentError.invalid("Grafik: bar/line, başlık, 1 tabanlı kategori/değer sütunları, 1–500 veri satırı") }
        func at(_ r: Int, _ col: Int) -> Any? { rows[r].indices.contains(col - 1) ? rows[r][col - 1] : nil }
        func label(_ value: Any?) -> String? {
            if let s = value as? String, validXML(s), s.count <= 240 { return s }
            if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite { return n.stringValue }
            return nil
        }
        let labels = (1..<rows.count).compactMap { label(at($0, cat)) }
        guard labels.count == rows.count - 1 else { throw DocumentError.invalid("Grafik kategorileri boş/geçersiz") }
        let prefix = "'" + name.replacingOccurrences(of: "'", with: "''") + "'!"
        func range(_ col: Int, _ start: Int, _ end: Int) -> String {
            let letter = column(col - 1)
            return escape(prefix + "$" + letter + "$" + String(start) + ":$" + letter + "$" + String(end))
        }
        let categories = "<c:cat><c:strRef><c:f>\(range(cat,2,rows.count))</c:f><c:strCache><c:ptCount val=\"\(labels.count)\"/>" +
            labels.enumerated().map { "<c:pt idx=\"\($0.offset)\"><c:v>\(escape($0.element))</c:v></c:pt>" }.joined() + "</c:strCache></c:strRef></c:cat>"
        var series = ""
        for (i,col) in vals.enumerated() {
            guard let header = label(at(0,col)), !header.isEmpty else { throw DocumentError.invalid("Grafik seri başlığı eksik") }
            var points = ""
            for r in 1..<rows.count {
                guard let v = at(r,col) else { continue }
                if v is NSNull { continue }
                if let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite {
                    points += "<c:pt idx=\"\(r-1)\"><c:v>\(n.stringValue)</c:v></c:pt>"
                } else if let obj = v as? [String: Any], let raw = obj["formula"] as? String, obj.count == 1 {
                    _ = try formula(raw) // no fabricated cached formula result
                } else { throw DocumentError.invalid("Grafik değerleri sayı, formül veya boş olmalı") }
            }
            let tx = "<c:tx><c:strRef><c:f>\(range(col,1,1))</c:f><c:strCache><c:ptCount val=\"1\"/><c:pt idx=\"0\"><c:v>\(escape(header))</c:v></c:pt></c:strCache></c:strRef></c:tx>"
            let values = "<c:val><c:numRef><c:f>\(range(col,2,rows.count))</c:f><c:numCache><c:formatCode>General</c:formatCode><c:ptCount val=\"\(labels.count)\"/>\(points)</c:numCache></c:numRef></c:val>"
            series += "<c:ser><c:idx val=\"\(i)\"/><c:order val=\"\(i)\"/>\(tx)\(categories)\(values)</c:ser>"
        }
        let axisIDs = "<c:axId val=\"10\"/><c:axId val=\"20\"/>"
        let plot = kind == "bar" ? "<c:barChart><c:barDir val=\"col\"/><c:grouping val=\"clustered\"/>\(series)\(axisIDs)</c:barChart>" : "<c:lineChart><c:grouping val=\"standard\"/>\(series)\(axisIDs)</c:lineChart>"
        let axes = """
        <c:catAx><c:axId val="10"/><c:scaling><c:orientation val="minMax"/></c:scaling><c:axPos val="b"/><c:tickLblPos val="nextTo"/><c:crossAx val="20"/><c:crosses val="autoZero"/><c:auto val="1"/><c:lblAlgn val="ctr"/><c:lblOffset val="100"/></c:catAx><c:valAx><c:axId val="20"/><c:scaling><c:orientation val="minMax"/></c:scaling><c:axPos val="l"/><c:majorGridlines/><c:tickLblPos val="nextTo"/><c:crossAx val="10"/><c:crosses val="autoZero"/><c:crossBetween val="between"/></c:valAx>
        """
        let chartNS = "http://schemas.openxmlformats.org/drawingml/2006/chart"
        let chartPath = "xl/charts/chart\(sheet).xml", drawingPath = "xl/drawings/drawing\(sheet).xml"
        entries[chartPath] = xml + """
        <c:chartSpace xmlns:c="\(chartNS)" xmlns:a="\(aNS)"><c:chart><c:title><c:tx><c:rich><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>\(escape(title))</a:t></a:r></a:p></c:rich></c:tx><c:overlay val="0"/></c:title><c:plotArea><c:layout/>\(plot)\(axes)</c:plotArea><c:legend><c:legendPos val="b"/><c:overlay val="0"/></c:legend><c:plotVisOnly val="1"/><c:dispBlanksAs val="gap"/></c:chart></c:chartSpace>
        """
        let drawNS = "http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing"
        entries[drawingPath] = xml + """
        <xdr:wsDr xmlns:xdr="\(drawNS)" xmlns:a="\(aNS)" xmlns:r="\(relNS)"><xdr:twoCellAnchor><xdr:from><xdr:col>\(width + 1)</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>1</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from><xdr:to><xdr:col>\(width + 10)</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>19</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to><xdr:graphicFrame macro=""><xdr:nvGraphicFramePr><xdr:cNvPr id="1" name="Chart 1"/><xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr><xdr:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/></xdr:xfrm><a:graphic><a:graphicData uri="\(chartNS)"><c:chart xmlns:c="\(chartNS)" r:id="rId1"/></a:graphicData></a:graphic></xdr:graphicFrame><xdr:clientData/></xdr:twoCellAnchor></xdr:wsDr>
        """
        entries["xl/drawings/_rels/drawing\(sheet).xml.rels"] = rels([("rId1","chart","../charts/chart\(sheet).xml")])
        entries["xl/worksheets/_rels/sheet\(sheet).xml.rels"] = rels([("rId1","drawing","../drawings/drawing\(sheet).xml")])
        overrides.append((chartPath,"drawingml.chart+xml"))
        overrides.append((drawingPath,"drawing+xml"))
        return "<drawing r:id=\"rId1\"/>"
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
                    } else if let obj = value as? [String: Any], obj.count == 1, let raw = obj["formula"] as? String {
                        let safe = try formula(raw)
                        cells += "<c r=\"\(ref)\" s=\"\(style)\" t=\"n\"><f>\(escape(safe))</f></c>"
                    } else { throw DocumentError.invalid("Hücre yalnız metin, sayı, boolean, null veya açık formula nesnesi olabilir") }
                }
                rowXML += "<row r=\"\(ri + 1)\">\(cells)</row>"
            }
            let n = i + 1, path = "xl/worksheets/sheet\(n).xml"
            let cols = widths.enumerated().map { "<col min=\"\($0.offset + 1)\" max=\"\($0.offset + 1)\" width=\"\($0.element)\" customWidth=\"1\"/>" }.joined()
            let drawing = try sheet["chart"].map { try addChart($0, rows: rows, name: name, sheet: n, width: width, entries: &entries, overrides: &overrides) } ?? ""
            let filter = sheet["autoFilter"] as? Bool == true && rows.count > 1
                ? "<autoFilter ref=\"A1:\(column(width - 1))\(rows.count)\"/>" : ""
            entries[path] = xml + "<worksheet xmlns=\"\(sheetNS)\" xmlns:r=\"\(relNS)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/><selection pane=\"bottomLeft\" activeCell=\"A2\" sqref=\"A2\"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight=\"15\"/><cols>\(cols)</cols><sheetData>\(rowXML)</sheetData>\(filter)\(drawing)</worksheet>"
            sheetTags += "<sheet name=\"\(escape(name))\" sheetId=\"\(n)\" r:id=\"rId\(n)\"/>"
            relationships.append(("rId\(n)","worksheet","worksheets/sheet\(n).xml"))
            overrides.append((path,"spreadsheetml.worksheet+xml"))
        }
        relationships.append(("rIdStyles","styles","styles.xml"))
        entries["[Content_Types].xml"] = types(overrides)
        entries["_rels/.rels"] = rels([("rId1","officeDocument","xl/workbook.xml")])
        entries["xl/_rels/workbook.xml.rels"] = rels(relationships)
        entries["xl/workbook.xml"] = xml + "<workbook xmlns=\"\(sheetNS)\" xmlns:r=\"\(relNS)\"><bookViews><workbookView/></bookViews><sheets>\(sheetTags)</sheets><calcPr calcId=\"191029\" fullCalcOnLoad=\"1\" forceFullCalc=\"1\"/></workbook>"
        entries["xl/styles.xml"] = xml + """
        <styleSheet xmlns="\(sheetNS)"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF126B80"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>
        """
        return entries
    }
}
