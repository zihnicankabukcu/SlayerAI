import Foundation
import CryptoKit

/// Only a receipt of an attempted tool call, never a proof of external success.
struct AgentReceipt: Codable, Identifiable {
    var id = UUID()
    var tool: String
    var fingerprint: String
    var mutation: Bool
    var started = Date()
    var finished: Date? = nil
    var state = "STARTED"
    var acknowledged: Date? = nil

    var unresolved: Bool {
        mutation && acknowledged == nil && ["STARTED", "UNKNOWN", "PENDING", "ERROR"].contains(state)
    }
}

enum AgentRunCore {
    static let limit = 250
    static let mutations: Set<String> = [
        "create_artifact", "revise_artifact", "write_folder_file", "connect_folder", "memory_write",
        "github_create_branch", "github_write", "github_open_pr", "github_merge_pr", "github_testflight_dispatch",
        "python_run", "python_cancel", "automation_create", "automation_cancel"
    ]

    static func fingerprint(tool: String, input: String) -> String {
        var bytes = Data(input.utf8)
        if let obj = try? JSONSerialization.jsonObject(with: bytes),
           let canonical = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) {
            bytes = canonical
        }
        return SHA256.hash(data: Data((tool + "\n").utf8) + bytes).map { String(format: "%02x", $0) }.joined()
    }

    static func blocked(_ entries: [AgentReceipt], tool: String, fingerprint: String) -> Bool {
        entries.contains { $0.tool == tool && $0.fingerprint == fingerprint && $0.unresolved }
    }

    /// Keep unresolved mutations even when older than the rolling history.
    static func room(_ entries: inout [AgentReceipt]) -> Bool {
        while entries.count >= limit {
            guard let index = entries.firstIndex(where: { !$0.unresolved }) else { return false }
            entries.remove(at: index)
        }
        return true
    }
}
