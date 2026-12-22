import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// On-device relevance search. No embeddings or private text are sent to a provider.
enum RelevanceSearch {
    private static let stop: Set<String> = ["bir","ve","ile","icin","olan","olarak","bana","beni","benim","bunu","sunu","nasil","nedir","daha","miydi","midir","misin","gibi","the","and","for","what","how","with","this","that"]
    private static let concepts: [[String]] = [
        ["antrenman","egzersiz","spor","training","workout","fitness"],
        ["beslenme","yemek","nutrition","kalori","meal","makro"],
        ["uyku","sleep","vardiya","sleeping"],
        ["hafiza","bellek","memory","hatira","hatirla","hatirliyor"],
        ["fotograf","gorsel","resim","photo","image"],
        ["tablo","numbers","spreadsheet","csv","xlsx"],
        ["kimya","kimyager","chemistry","chemist","laboratuvar","laboratory"],
        ["istatistik","statistics","regresyon","korelasyon"],
        ["yazilim","kod","software","code","github"],
        ["oyun","rpg","game","kampanya"],
        ["saglik","health","tahlil","labtest"],
        ["kitap","roman","book","reading"],
        ["tercih","preference","uslup","style","format"],
        ["duzeltme","düzelt","correction","revision","surum"],
        ["hedef","amac","goal","objective"],
        ["icloud","senkron","esitleme","sync"],
        ["model","yapay","zeka","assistant","agent"]
    ]
    static func normalize(_ value: String) -> String {
        value.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "tr_TR"))
            .replacingOccurrences(of: "ı", with: "i").lowercased()
    }
    static func tokens(_ text: String) -> Set<String> {
        Set(normalize(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            .filter { $0.count >= 3 && !stop.contains($0) })
    }
    private static func matches(_ a: String, _ b: String) -> Bool {
        a == b || (min(a.count,b.count) >= 5 && (a.hasPrefix(b) || b.hasPrefix(a)))
    }
    /// Choose a contiguous passage before ranking. Keep original indices and
    /// characters, including Turkish accents. Never embed the entire archive.
    static func passage(_ text: String, terms: Set<String>, limit: Int) -> String {
        guard limit >= 32, !terms.isEmpty else { return ContextCore.excerpt(text, limit: limit) }
        guard text.index(text.startIndex, offsetBy: limit, limitedBy: text.endIndex) != nil,
              text.count > limit else { return text }
        let width = limit - 4
        let overlap = width / 4
        var start = text.startIndex
        var best: Range<String.Index>?
        var bestScore = 0
        while start < text.endIndex {
            let end = text.index(start, offsetBy: width, limitedBy: text.endIndex) ?? text.endIndex
            let words = tokens(String(text[start..<end]))
            var score = 0
            for term in terms {
                if words.contains(term) { score += 3 }
                else if words.contains(where: { matches(term, $0) }) { score += 2 }
            }
            if score > bestScore {
                best = start..<end
                bestScore = score
                if score == terms.count * 3 { break }
            }
            if end == text.endIndex { break }
            start = text.index(end, offsetBy: -overlap)
        }
        guard let best else { return ContextCore.excerpt(text, limit: limit) }
        return (best.lowerBound == text.startIndex ? "" : "… ")
            + String(text[best]) + (best.upperBound == text.endIndex ? "" : " …")
    }

    static func rank(query: String, texts: [String], semantic: Bool = false) -> [Int] {
        let q = String(query.prefix(2000)).trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return Array(texts.indices) }
        let terms = tokens(q)
        guard !terms.isEmpty else { return [] }
        let phrase = normalize(q)
        let aliases = concepts.filter { group in group.contains { word in terms.contains { matches($0,word) } } }
        var ranked: [(index: Int, score: Double)] = []
        let docs = texts.map { tokens(String($0.prefix(16000))) }
        // Prefer distinctive matches, rather than common terms repeated in many notes.
        var weights: [String: Double] = [:]
        for term in terms {
            let count = docs.filter { words in words.contains { matches(term, $0) } }.count
            weights[term] = semantic ? 1 + log((Double(texts.count) + 1) / (Double(count) + 1)) : 1
        }
        // Sentence embedding only if system provides it for the detected language.
        // Bounded to small memory searches; a nil model uses lexical ranking.
        #if canImport(NaturalLanguage)
        let language = NLLanguageRecognizer.dominantLanguage(for: q)
        let embedding: NLEmbedding? = semantic && texts.count <= 120 && terms.count >= 2 ? language.flatMap { NLEmbedding.sentenceEmbedding(for: $0) } : nil
        #endif
        for (i, raw) in texts.enumerated() {
            let doc = String(raw.prefix(16000))
            let words = docs[i]
            var score = terms.filter { t in words.contains { matches(t,$0) } }.reduce(0.0) { $0 + 5 * (weights[$1] ?? 1) }
            if normalize(doc).contains(phrase) { score += 8 }
            for group in aliases where group.contains(where: { alias in words.contains { matches(alias,$0) } }) { score += 1.5 }
            #if canImport(NaturalLanguage)
            if let embedding, language == NLLanguageRecognizer.dominantLanguage(for: String(doc.prefix(500))) {
                let d = embedding.distance(between: q, and: String(doc.prefix(500)), distanceType: .cosine)
                if d.isFinite && d >= 0 && d < 0.35 { score += (0.35 - d) * 12 }
            }
            #endif
            if score > 0 { ranked.append((i,score)) }
        }
        return ranked.sorted { a,b in a.score == b.score ? a.index < b.index : a.score > b.score }.map { $0.index }
    }
}
