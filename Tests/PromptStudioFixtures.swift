import Foundation

@main
struct PromptStudioFixtures {
    static func main() throws {
        var draft = StudioDraft()
        var book = StudioBook()
        precondition(!book.append(draft) && draft.request(.write) == nil)
        draft.goal = "Araştırma"
        precondition(draft.request(.ask) != nil && draft.request(.audit) == nil)
        draft.text = "Ölçüm 0.35 g"
        draft.questions = "Birim?"
        draft.answers = "gram"
        precondition(!draft.request(.ask)!.input.contains("gram"))
        precondition(draft.request(.write)!.input.contains("gram"))
        precondition(book.append(draft) && !book.append(draft))
        let original = draft
        draft.text = "Yeni metin"
        precondition(book.append(draft) && book.matches("metin"))
        precondition(book.append(original))
        let copy = try JSONDecoder().decode(StudioBook.self, from:JSONEncoder().encode(book))
        precondition(copy.versions.count == 3 && copy.latest == original && copy.versions[1].draft == draft)
        precondition(Set(copy.versions.map(\.id)).count == 3)
        precondition(Set(PromptTarget.allCases.map(\.guide)).count == PromptTarget.allCases.count)
        draft.text = String(repeating:"ş",count:48000)
        precondition(draft.request(.trim) == nil)
    }
}
