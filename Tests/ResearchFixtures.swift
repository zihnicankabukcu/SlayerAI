import Foundation
struct AITool {
    var name: String
    var description: String
    var schema: String
}
@main struct ResearchFixtures {
    static func main() throws {
        let c = Data(#"{"message":{"items":[{"title":["Example"],"DOI":"10.1234/test","published":{"date-parts":[[2025,6]]},"author":[{"given":"A","family":"B"}],"container-title":["Journal"],"type":"journal-article"},{"title":[]}]}}"#.utf8)
        let records = try ResearchTools.crossref(c)
        precondition(records.count == 1 && records[0].year == "2025" && records[0].url == "https://doi.org/10.1234/test" && records[0].authors == "A B")
        let e = Data(#"{"resultList":{"result":[{"title":"Example 2","source":"MED","id":"123","abstractText":"<p>Study</p>","pubYear":"2024","journalInfo":{"journal":{"title":"Journal 2"}}},{"title":"Unsafe ID","source":"MED","id":"../../bad"}]}}"#.utf8)
        let papers = try ResearchTools.europePMC(e)
        precondition(papers.count == 2 && papers[0].url == "https://europepmc.org/article/MED/123" && papers[0].abstract?.contains("<p>") == false && papers[1].url == nil)
        var other = papers[0]
        other.doi = "10.1234/TEST"
        let merged = ResearchTools.uniquePapers([.init(source: "a", papers: records), .init(source: "b", papers: [other] + papers)])
        precondition(merged[0].papers[0].abstract == other.abstract && merged[1].papers.count == papers.count)
        do {
            _ = try ResearchTools.crossref(Data("{}".utf8))
            fatalError("Malformed response accepted")
        } catch {}
        print("Research fixtures PASS: Crossref, Europe PMC, malformed response, URL validation.")
    }
}
