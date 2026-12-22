import Foundation

@main struct ExpertFixtures {
    static func main() throws {
        let valid = ExpertCore.Request(role: "science", task: "Check units", evidence: "x = 2")
        precondition(valid != nil)
        precondition(ExpertCore.Role.allCases.count == 7)
        precondition(ExpertCore.Request(role: "unknown", task: "Test", evidence: "") == nil)
        precondition(ExpertCore.Request(role: "data", task: " \n ", evidence: "") == nil)
        precondition(ExpertCore.Request(role: "data", task: String(repeating: "é", count: 2001), evidence: "") == nil)
        precondition(ExpertCore.Request(role: "data", task: "Test", evidence: String(repeating: "a", count: 20001)) == nil)
        var pair = ExpertCore.Budget(deep: false)
        let reviewer = ExpertCore.Request(role: "reviewer", task: "Check units", evidence: "x = 2")!
        precondition(!pair.reservePair(valid!, valid!) && pair.used == 0)
        precondition(pair.reservePair(valid!, reviewer))
        let extra = ExpertCore.Request(role: "software", task: "test", evidence: "")!
        precondition(!pair.reservePair(extra, reviewer))
        precondition(pair.used == 2 && pair.reserve(extra))
        var normal = ExpertCore.Budget(deep: false)
        precondition(normal.reserve(valid!))
        precondition(!normal.reserve(valid!))
        precondition(normal.used == 1)
        precondition(normal.reserve(ExpertCore.Request(role: "software", task: "Check code", evidence: "")!))
        precondition(normal.reserve(ExpertCore.Request(role: "reviewer", task: "Review", evidence: "")!))
        precondition(!normal.reserve(ExpertCore.Request(role: "data", task: "Check numbers", evidence: "")!))
        var deep = ExpertCore.Budget(deep: true)
        for i in 0..<6 {
            precondition(deep.reserve(ExpertCore.Request(role: "data", task: "Task \(i)", evidence: "")!))
        }
        precondition(!deep.reserve(ExpertCore.Request(role: "data", task: "Task 7", evidence: "")!))
        var recorded = ExpertCore.Record(messageID: UUID(), role: .research, model: "fixture", provider: "fixture")
        precondition(recorded.state == .started)
        recorded.state = .returned
        recorded.finished = Date()
        recorded.resultCharacters = 35
        let bytes = try JSONEncoder().encode(recorded)
        let restored = try JSONDecoder().decode(ExpertCore.Record.self, from: bytes)
        precondition(restored.id == recorded.id && restored.state == .returned && restored.resultCharacters == 35)
        print("PASS: role, UTF-8 boundaries, per-turn budget, deduplication, record round-trip. Live API and iCloud not tested.")
    }
}
