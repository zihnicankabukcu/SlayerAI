import Foundation

@main struct AgentRunFixtures {
    static func main() throws {
        let a = AgentRunCore.fingerprint(tool: "github_write", input: #"{"b":2,"a":1}"#)
        let b = AgentRunCore.fingerprint(tool: "github_write", input: #"{"a":1,"b":2}"#)
        precondition(a == b && a.count == 64)
        precondition(a != AgentRunCore.fingerprint(tool: "github_write", input: #"{"a":2,"b":2}"#))
        precondition(a != AgentRunCore.fingerprint(tool: "github_open_pr", input: #"{"b":2,"a":1}"#))
        var receipt = AgentReceipt(tool: "github_write", fingerprint: a, mutation: true)
        for state in ["STARTED", "UNKNOWN", "PENDING", "ERROR"] {
            receipt.state = state
            precondition(AgentRunCore.blocked([receipt], tool: "github_write", fingerprint: b))
        }
        receipt.state = "RESULT_RETURNED"
        precondition(!receipt.unresolved)
        receipt.state = "STARTED"
        receipt.acknowledged = Date()
        precondition(!receipt.unresolved)
        receipt.acknowledged = nil
        var full = Array(repeating: receipt, count: AgentRunCore.limit)
        precondition(!AgentRunCore.room(&full))
        full[1].state = "RESULT_RETURNED"
        precondition(AgentRunCore.room(&full) && full.count == AgentRunCore.limit - 1 && full.allSatisfy(\.unresolved))
        let roundtrip = try JSONDecoder().decode(AgentReceipt.self, from: JSONEncoder().encode(receipt))
        precondition(roundtrip.id == receipt.id && roundtrip.unresolved)
        precondition(AgentRunCore.mutations.contains("github_testflight_dispatch"))
        precondition(!AgentRunCore.mutations.contains("github_testflight_status"))
        print("Agent receipt fixtures passed")
    }
}
