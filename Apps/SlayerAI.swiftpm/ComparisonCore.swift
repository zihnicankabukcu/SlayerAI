import Foundation

enum ComparisonCore {
    static let budget = 24_000
    static func validQuestion(_ value: String) -> Bool {
        value.utf8.count <= budget && !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }

    /// The review contains only the visible prompt and two explicit answers.
    static func review(question: String, answers: [String]) -> String? {
        guard validQuestion(question),answers.count == 2,answers.allSatisfy({!$0.isEmpty}) else { return nil }
        var body = question
        for (index,answer) in answers.enumerated() {
            var clipped = ""
            var size = 0
            for character in answer {
                let width = character.utf8.count
                if size + width > budget { break }
                clipped.append(character)
                size += width
            }
            guard !clipped.isEmpty else { return nil }
            body += "\n\nYanıt \(index+1)\n" + clipped
            if size < answer.utf8.count { body += "\n[Yanıt kısaltıldı]" }
        }
        return body
    }
}
