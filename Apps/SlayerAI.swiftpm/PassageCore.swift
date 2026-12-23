import Foundation

enum PassageCore {
    struct Hit: Identifiable, Equatable, Sendable {
        let line: Int
        let snippet: String
        var id: Int { line }
    }
    static func find(_ text:String, query:String, limit:Int = 6) -> [Hit] {
        let needle = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !needle.isEmpty, needle.count <= 200, limit > 0 else { return [] }
        var result: [Hit] = []
        var line = 0
        text.enumerateLines { row,stop in
            line += 1
            if Task.isCancelled { stop = true; return }
            guard let r = row.range(of:needle,options:[.caseInsensitive,.diacriticInsensitive]) else { return }
            let lo = row.index(r.lowerBound,offsetBy:-110,limitedBy:row.startIndex) ?? row.startIndex
            let hi = row.index(r.upperBound,offsetBy:160,limitedBy:row.endIndex) ?? row.endIndex
            let snippet = (lo == row.startIndex ? "" : "…") + String(row[lo..<hi]) + (hi == row.endIndex ? "" : "…")
            result.append(Hit(line:line,snippet:snippet))
            stop = result.count >= limit
        }
        return result
    }
}
