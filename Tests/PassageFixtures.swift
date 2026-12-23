import Foundation

@main struct PassageFixtures {
    static func main() {
        let text = "Özet\r\n\r\n📌 Ölçüm 1\nÖLÇÜM 2\nölçüm 3"
        let hits = PassageCore.find(text,query:"  ölçüm ",limit:2)
        precondition(hits.map(\.line) == [3,4])
        precondition(hits.first?.snippet == "📌 Ölçüm 1")
        precondition(PassageCore.find(text,query:"   ").isEmpty)
        precondition(PassageCore.find(text,query:"olmayan").isEmpty)
        precondition(PassageCore.find(text,query:String(repeating:"x",count:201)).isEmpty)
        let edge = String(repeating:"🚀",count:300)
        let hit = PassageCore.find(edge+"Kimya"+edge,query:"kimya")
        precondition(hit.count == 1 && hit[0].snippet.count == 277)
        precondition(!ComparisonCore.validQuestion("  "))
        precondition(!ComparisonCore.validQuestion(String(repeating:"🧪",count:6001)))
        precondition(ComparisonCore.review(question:"soru",answers:["bir"]) == nil)
        precondition(ComparisonCore.review(question:"soru",answers:["bir",""]) == nil)
        let review = ComparisonCore.review(question:"soru",answers:["bir",String(repeating:"a",count:23999)+"🧪"])!
        precondition(review.hasPrefix("soru\n\nYanıt 1\nbir\n\nYanıt 2\n"))
        precondition(review.hasSuffix("[Yanıt kısaltıldı]") && !review.contains("�"))
        print("Passage and comparison fixtures passed")
    }
}
