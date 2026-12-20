import Foundation
import NaturalLanguage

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
        ["kitap","roman","book","reading"]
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
    static func rank(query: String, texts: [String], semantic: Bool = false) -> [Int] {
        let q = String(query.prefix(2000)).trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return Array(texts.indices) }
        let terms = tokens(q)
        guard !terms.isEmpty else { return [] }
        let phrase = normalize(q)
        let aliases = concepts.filter { group in group.contains { word in terms.contains { matches($0,word) } } }
        var ranked: [(index: Int, score: Double)] = []
        // Sentence embedding only if system provides it for the detected language.
        // Bounded to small explicit memory searches; a nil model uses lexical ranking.
        let language = NLLanguageRecognizer.dominantLanguage(for: q)
        let embedding: NLEmbedding? = semantic && texts.count <= 120 && terms.count >= 2 ? language.flatMap { NLEmbedding.sentenceEmbedding(for: $0) } : nil
        for (i, raw) in texts.enumerated() {
            let doc = String(raw.prefix(16000))
            let words = tokens(doc)
            var score = Double(terms.filter { t in words.contains { matches(t,$0) } }.count) * 5
            if normalize(doc).contains(phrase) { score += 8 }
            for group in aliases where group.contains(where: { alias in words.contains { matches(alias,$0) } }) { score += 1.5 }
            if let embedding, language == NLLanguageRecognizer.dominantLanguage(for: String(doc.prefix(500))) {
                let d = embedding.distance(between: q, and: String(doc.prefix(500)), distanceType: .cosine)
                if d.isFinite && d >= 0 && d < 0.35 { score += (0.35 - d) * 12 }
            }
            if score > 0 { ranked.append((i,score)) }
        }
        return ranked.sorted { a,b in a.score == b.score ? a.index < b.index : a.score > b.score }.map { $0.index }
    }
}
