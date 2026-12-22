import Foundation

extension DocumentEngine {
    static func presentation(_ content: String) throws -> [String: String] {
        guard let slides = try json(content)["slides"] as? [[String: Any]], (1...30).contains(slides.count) else {
            throw DocumentError.invalid("PowerPoint için 1–30 slides nesnesi gerekli")
        }
        let ns = "xmlns:p=\"\(pNS)\" xmlns:a=\"\(aNS)\" xmlns:r=\"\(relNS)\""
        let root = "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>"
        let mapping = "<p:clrMap accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" bg1=\"lt1\" bg2=\"lt2\" folHlink=\"folHlink\" hlink=\"hlink\" tx1=\"dk1\" tx2=\"dk2\"/>"
        let override = "<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>"
        let background = "<p:bg><p:bgPr><a:solidFill><a:srgbClr val=\"FFFFFF\"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>"
        var entries: [String: String] = [
            "_rels/.rels": rels([("rId1","officeDocument","ppt/presentation.xml")]),
            "ppt/slideMasters/slideMaster1.xml": xml + "<p:sldMaster \(ns)><p:cSld>\(background)<p:spTree>\(root)</p:spTree></p:cSld>\(mapping)<p:sldLayoutIdLst><p:sldLayoutId id=\"2147483649\" r:id=\"rId1\"/></p:sldLayoutIdLst></p:sldMaster>",
            "ppt/slideMasters/_rels/slideMaster1.xml.rels": rels([("rId1","slideLayout","../slideLayouts/slideLayout1.xml"),("rId2","theme","../theme/theme1.xml")]),
            "ppt/slideLayouts/slideLayout1.xml": xml + "<p:sldLayout \(ns) type=\"blank\" preserve=\"1\"><p:cSld name=\"Blank\"><p:spTree>\(root)</p:spTree></p:cSld>\(override)</p:sldLayout>",
            "ppt/slideLayouts/_rels/slideLayout1.xml.rels": rels([("rId1","slideMaster","../slideMasters/slideMaster1.xml")]),
            "ppt/theme/theme1.xml": slideTheme()
        ]
        var typesList = [("ppt/presentation.xml","presentationml.presentation.main+xml"),("ppt/slideMasters/slideMaster1.xml","presentationml.slideMaster+xml"),("ppt/slideLayouts/slideLayout1.xml","presentationml.slideLayout+xml"),("ppt/theme/theme1.xml","theme+xml")]
        var relationships = [("rIdMaster","slideMaster","slideMasters/slideMaster1.xml")]
        var idTags = ""
        for (i, slide) in slides.enumerated() {
            guard let title = slide["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  title.count <= 100, validXML(title), !title.contains("\n"), !title.contains("\r"),
                  let bullets = slide["bullets"] as? [String], bullets.count <= 6,
                  bullets.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 130 && validXML($0) && !$0.contains("\n") && !$0.contains("\r") }) else {
                throw DocumentError.invalid("Slayt \(i + 1): başlık 100, en çok 6 madde ve madde başına 130 karakter; tek satırlı girdi")
            }
            let num = i + 1, path = "ppt/slides/slide\(num).xml"
            var shapes = slideBox(id: 2, label: "Title", text: title, x: 600_000, y: 410_000, w: 10_950_000, h: 1_380_000, size: 3200, color: "12263A", bold: true)
            for (bi,bullet) in bullets.enumerated() {
                shapes += slideBox(id: bi + 3, label: "Bullet \(bi + 1)", text: "•  " + bullet, x: 720_000, y: 1_900_000 + bi * 765_000, w: 10_700_000, h: 730_000, size: 2100, color: "263449", bold: false)
            }
            if let footer = slide["footer"] {
                guard let value = footer as? String, value.count <= 90, validXML(value),
                      value.rangeOfCharacter(from: .newlines) == nil else { throw DocumentError.invalid("Alt bilgi tek satır, en çok 90 karakter.") }
                shapes += slideBox(id: 10, label: "Source", text: value, x: 720_000, y: 6_505_000, w: 10_700_000, h: 320_000, size: 1100, color: "46596A", bold: false)
            }
            entries[path] = xml + "<p:sld \(ns)><p:cSld>\(background)<p:spTree>\(root)\(shapes)</p:spTree></p:cSld>\(override)</p:sld>"
            entries["ppt/slides/_rels/slide\(num).xml.rels"] = rels([("rId1","slideLayout","../slideLayouts/slideLayout1.xml")])
            typesList.append((path,"presentationml.slide+xml"))
            relationships.append(("rId\(num)","slide","slides/slide\(num).xml"))
            idTags += "<p:sldId id=\"\(255 + num)\" r:id=\"rId\(num)\"/>"
        }
        entries["ppt/presentation.xml"] = xml + "<p:presentation \(ns)><p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rIdMaster\"/></p:sldMasterIdLst><p:sldIdLst>\(idTags)</p:sldIdLst><p:sldSz cx=\"12192000\" cy=\"6858000\" type=\"screen16x9\"/><p:notesSz cx=\"6858000\" cy=\"9144000\"/></p:presentation>"
        entries["ppt/_rels/presentation.xml.rels"] = rels(relationships)
        entries["[Content_Types].xml"] = types(typesList)
        return entries
    }

    private static func slideBox(id: Int, label: String, text: String, x: Int, y: Int, w: Int, h: Int, size: Int, color: String, bold: Bool) -> String {
        """
        <p:sp><p:nvSpPr><p:cNvPr id="\(id)" name="\(escape(label))"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="\(x)" y="\(y)"/><a:ext cx="\(w)" cy="\(h)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/><a:ln><a:noFill/></a:ln></p:spPr><p:txBody><a:bodyPr wrap="square" lIns="0" rIns="0" tIns="0" bIns="0" anchor="t"><a:normAutofit/></a:bodyPr><a:lstStyle/><a:p><a:r><a:rPr lang="tr-TR" sz="\(size)" b="\(bold ? 1 : 0)"><a:solidFill><a:srgbClr val="\(color)"/></a:solidFill><a:latin typeface="Calibri"/></a:rPr><a:t>\(escape(text))</a:t></a:r><a:endParaRPr lang="tr-TR"/></a:p></p:txBody></p:sp>
        """
    }

    private static func slideTheme() -> String {
        let colors = [("dk1","12263A"),("lt1","FFFFFF"),("dk2","263449"),("lt2","EDF2F6"),("accent1","126B80"),("accent2","3A8290"),("accent3","C78B3E"),("accent4","6C7491"),("accent5","427E66"),("accent6","975F73"),("hlink","126B80"),("folHlink","6C7491")]
        let scheme = colors.map { "<a:\($0.0)><a:srgbClr val=\"\($0.1)\"/></a:\($0.0)>" }.joined()
        let font = "<a:latin typeface=\"Calibri\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/>"
        let solid = "<a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill>"
        let fills = String(repeating: solid, count: 3)
        let lines = [6350,12700,19050].map { "<a:ln w=\"\($0)\" cap=\"flat\" cmpd=\"sng\" algn=\"ctr\">\(solid)<a:prstDash val=\"solid\"/><a:miter lim=\"800000\"/></a:ln>" }.joined()
        return xml + "<a:theme xmlns:a=\"\(aNS)\" name=\"SlayerAI\"><a:themeElements><a:clrScheme name=\"SlayerAI\">\(scheme)</a:clrScheme><a:fontScheme name=\"Calibri\"><a:majorFont>\(font)</a:majorFont><a:minorFont>\(font)</a:minorFont></a:fontScheme><a:fmtScheme name=\"SlayerAI\"><a:fillStyleLst>\(fills)</a:fillStyleLst><a:lnStyleLst>\(lines)</a:lnStyleLst><a:effectStyleLst>\(String(repeating: "<a:effectStyle><a:effectLst/></a:effectStyle>", count: 3))</a:effectStyleLst><a:bgFillStyleLst>\(fills)</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>"
    }
}
