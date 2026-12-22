import Foundation

@main
struct WorkspacePathFixtures {
    private static func require(_ condition: Bool, _ reason: String) {
        precondition(condition, reason)
    }
    private static func reject(_ work: () throws -> Void, _ reason: String) {
        do { try work(); fatalError("Unexpected acceptance: \(reason)") }
        catch { print("Rejected: \(reason)") }
    }

    static func main() throws {
        let original = WorkspacePathGuard.workspaceName(bundleID: "com.zihnicankabukcu.slayerai")
        let copy = WorkspacePathGuard.workspaceName(bundleID: "org.example.second")
        require(original == "SlayerAI", "Existing workspace must survive an upgrade")
        require(copy != original && copy != WorkspacePathGuard.workspaceName(bundleID: "org.example.third"), "Distinct workspaces")
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("slayer-path-test-\(UUID())", isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let physical = base.appendingPathComponent("physical", isDirectory: true)
        try fm.createDirectory(at: physical, withIntermediateDirectories: false)
        // Emulate legitimate provider/system aliases of an ancestor, not a
        // symlink at the workspace or memory directory entry itself.
        let alias = base.appendingPathComponent("provider", isDirectory: true)
        try fm.createSymbolicLink(at: alias, withDestinationURL: physical)
        let root = alias.appendingPathComponent("SlayerAI", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        let groups = ["profile", "preferences", "assistant", "projects", "history", "knowledge", "general"]
        let memory = root.appendingPathComponent("memory", isDirectory: true)
        // Reproduce an existing cloud marker from an interrupted initial setup.
        let marker = root.appendingPathComponent("workspace.json")
        let markerData = Data("{\"version\":1}".utf8)
        try markerData.write(to: marker)
        try fm.createDirectory(at: memory, withIntermediateDirectories: false)
        let old = memory.appendingPathComponent("old.json")
        let oldData = Data("prior memory".utf8)
        try oldData.write(to: old)
        require(WorkspacePathGuard.existingChild("profile", in: memory) == nil, "Profile must begin missing")
        try WorkspacePathGuard.ensureLayout(in: root, memoryFolders: groups)
        for group in groups {
            require(WorkspacePathGuard.existingChild(group, in: memory) != nil, "Missing group \(group)")
        }
        let chats = try WorkspacePathGuard.ensureChild("conversations", in: root)
        let saved = chats.appendingPathComponent("existing.json")
        let savedData = Data("saved chat".utf8)
        try savedData.write(to: saved)
        let profile = try WorkspacePathGuard.ensureChild("profile", in: memory)
        let note = profile.appendingPathComponent("existing.json")
        let noteData = Data("saved profile".utf8)
        try noteData.write(to: note)
        try WorkspacePathGuard.ensureLayout(in: root, memoryFolders: groups)
        let kept = try [Data(contentsOf: marker), Data(contentsOf: old), Data(contentsOf: saved), Data(contentsOf: note)]
        require(kept == [markerData, oldData, savedData, noteData], "Idempotent setup changed user data")

        let link = memory.appendingPathComponent("link", isDirectory: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: physical)
        require(WorkspacePathGuard.existingChild("link", in: memory) == nil, "Followed directory link")
        reject({ _ = try WorkspacePathGuard.ensureChild("link", in: memory) }, "directory symlink")
        let dangling = memory.appendingPathComponent("dangling", isDirectory: true)
        try fm.createSymbolicLink(at: dangling, withDestinationURL: base.appendingPathComponent("missing"))
        reject({ _ = try WorkspacePathGuard.ensureChild("dangling", in: memory) }, "dangling symlink")
        let file = memory.appendingPathComponent("plain")
        let bytes = Data("keep".utf8)
        try bytes.write(to: file)
        reject({ _ = try WorkspacePathGuard.ensureChild("plain", in: memory) }, "ordinary file")
        require(try Data(contentsOf: file) == bytes, "Replaced ordinary file")
        for invalid in ["", ".", "..", "../escape", "inner/child", "inner\\child"] {
            reject({ _ = try WorkspacePathGuard.ensureChild(invalid, in: memory) }, "invalid name \(invalid)")
        }
        reject({ _ = try WorkspacePathGuard.ensureChild("escape", in: link) }, "symlink parent")
        require(!fm.fileExists(atPath: physical.appendingPathComponent("escape").path), "Escaped workspace")
        print("PASS Workspace path fixtures: missing categories, provider alias, interrupted setup, retained bytes, repeat setup, symlink/file/traversal rejection")
    }
}
