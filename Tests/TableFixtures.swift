import Foundation
struct AITool { let name: String; let description: String; let schema: String }
@main struct TableFixtures {
    static func main() throws {
        let rows = try TableTools.parse("\u{FEFF}time;name;value\r\n1;\"a;\"\"b\"\"\";1,25\r\n2;\"line\nbreak\";2,50\r\n", delimiter: ";")
        precondition(rows.count == 3 && rows[1][1] == "a;\"b\"" && rows[2][1] == "line\nbreak")
        precondition(TableTools.number("1,25", decimalComma: true) == 1.25)
        precondition(TableTools.number("1.25", decimalComma: true) == nil)
        precondition(TableTools.number("1,000.25", decimalComma: false) == nil)
        precondition(TableTools.number("=1+2", decimalComma: false) == nil)
        precondition(TableTools.number("NaN", decimalComma: false) == nil)
        let args: [String: Any] = ["delimiter":"tab","decimal":"dot","header":true,"x":1,"y":2]
        let report = TableTools.analyze("X\tY\n1\t2\n2\t4\n\t5\n4\tbad\n3\t6", args)
        precondition(report.contains("Kullanılan satır=3") && report.contains("dışlanan satır=2") && report.contains("slope=2.0") && report.contains("eksik=1"))
        precondition(TableTools.analyze("a\tb\n1", args).hasPrefix("HATA:"))
        precondition(TableTools.analyze("a\tb\n\"1\t2", args).hasPrefix("HATA:"))
        precondition(TableTools.analyze("a\tb\n\"1\"x\t2", args).hasPrefix("HATA:"))
        precondition(TableTools.analyze("a\tb\n1\t2", ["delimiter":"tab","decimal":"dot","header":true]).contains("2: b"))
        precondition(TableTools.analyze("1\t2\n2\t4", ["delimiter":"tab","decimal":"dot","header":false,"x":1]).contains("mean=1.5"))
        print("PASS: CSV/TSV quoting, CRLF, explicit locale, missing pairs, invalid format, actual regression")
    }
}
