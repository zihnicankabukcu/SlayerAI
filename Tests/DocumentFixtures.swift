import Foundation

@main struct DocumentFixtures {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { fatalError("output folder missing") }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        func write(_ ext: String, _ content: String) throws {
            let data = try DocumentEngine.create(ext: ext, content: content)
            precondition(data.prefix(4) == Data([0x50,0x4b,0x03,0x04]))
            try data.write(to: root.appendingPathComponent("fixture." + ext))
        }
        try write("docx", "# Kimya & Ölçüm\n## Sonuç\n- Numune <A> \"Türkçe\"\n---\nEk")
        try write("xlsx", #"{"sheets":[{"name":"Ölçüm","autoFilter":true,"rows":[["Numune","Au (ppm)","Geçerli","Not","Hesap"],["A",12.75,true,"=1+1",{"formula":"B2*2"}],["B",0,false,null,{"formula":"SUM(B2:B3)"}]],"chart":{"type":"bar","title":"Altın & ölçüm","categoryColumn":1,"valueColumns":[2,5]}},{"name":"İkinci","rows":[["A","B"],[42,10],[43,12]],"chart":{"type":"line","title":"Trend","categoryColumn":1,"valueColumns":[2]}}]}"#)
        try write("pptx", #"{"slides":[{"title":"Kimya & analiz","footer":"Kaynak A","bullets":["Numune <A>","Sonuç 12,75 ppm"]},{"title":"Sonuç","bullets":["Tekrar ölçüm"]}]}"#)
        func rejects(_ ext: String, _ content: String) {
            do { _ = try DocumentEngine.create(ext: ext, content: content); fatalError("invalid input accepted: " + ext) }
            catch {}
        }
        rejects("docx", "")
        rejects("docx", "\u{0}")
        rejects("xlsx", #"{"sheets":[{"name":"a/b","rows":[[1]]}]}"#)
        rejects("xlsx", #"{"sheets":[{"name":"A","rows":[[1]]},{"name":"a","rows":[[2]]}]}"#)
        rejects("xlsx", #"{"sheets":[{"name":"A","rows":[[{"formula":"WEBSERVICE(1)"}]]}]}"#)
        rejects("xlsx", #"{"sheets":[{"name":"A","rows":[[{"formula":"[other.xlsx]A1"}]]}]}"#)
        rejects("xlsx", #"{"sheets":[{"name":"A","rows":[[{"formula":"SUM(A1:"}]]}]}"#)
        rejects("xlsx", #"{"sheets":[{"name":"A","rows":[["A","B"],["a","text"]],"chart":{"type":"bar","title":"Invalid","categoryColumn":1,"valueColumns":[2]}}]}"#)
        precondition(try! DocumentEngine.formula("=AVERAGE($A$1:B2)+3") == "AVERAGE($A$1:B2)+3")
        rejects("pptx", #"{"slides":[{"title":"A","bullets":["1","2","3","4","5","6","7"]}]}"#)
        rejects("pptx", #"{"slides":[{"title":"","bullets":[]}]}"#)
        precondition(DocumentEngine.column(0) == "A" && DocumentEngine.column(25) == "Z" && DocumentEngine.column(26) == "AA" && DocumentEngine.column(63) == "BL")
        precondition(DocumentZip.crc(Data("123456789".utf8)) == 0xcbf43926)
        print("Office document fixtures created")
    }
}
