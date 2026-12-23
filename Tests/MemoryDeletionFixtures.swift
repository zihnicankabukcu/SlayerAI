import Foundation

@main enum MemoryDeletionFixtures {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try WorkspacePathGuard.ensureLayout(in: root, memoryFolders: MemoryStore.Category.allCases.map(\.folder))
        let dir = root.appendingPathComponent("memory", isDirectory: true)
        let project = UUID()
        let key = "preference-answer-style"
        func add(_ key: String, _ folder: String, _ projectID: UUID? = nil) throws -> URL {
            let note = MemoryStore.Note(key: key, value: "Example", date: Date(), id: UUID(), source: "test", projectID: projectID)
            let url = dir.appendingPathComponent(folder + note.id.uuidString + ".json")
            try JSONEncoder().encode(note).write(to: url)
            return url
        }
        func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }
        func mustFail(_ block: () throws -> Void) {
            do { try block(); fatalError("An invalid deletion succeeded") } catch {}
        }
        let flat = try add(key, "")
        let recent = try add(key, "preferences/")
        let local = try add(key, "projects/", project)
        let other = try add(key, "history/", UUID())
        let sibling = try add("unrelated", "general/")
        let chat = root.appendingPathComponent("conversations/sample.json")
        try Data("{}".utf8).write(to: chat)
        mustFail { _ = try MemoryDeletion.Target.forChat(key: key, scope: "project", project: nil) }
        mustFail { _ = try MemoryDeletion.Target.forChat(key: "*", scope: "global", project: project) }
        mustFail { _ = try MemoryDeletion.Target.forChat(key: key, scope: "all", project: project) }
        let selection = try MemoryDeletion.Target.forChat(key: key, scope: "project", project: project)
        let stale = try MemoryDeletion.prepare(selection, in: root)
        let confirmation = stale.message(projectName: { $0 == project ? "Test A" : nil })
        precondition(confirmation.contains("Test A") && confirmation.contains(key) && confirmation.contains(String(project.uuidString.prefix(8))))
        let newer = try add(key, "projects/", project)
        mustFail { try stale.commit() }
        precondition(exists(local) && exists(newer))
        try MemoryDeletion.prepare(selection, in: root).commit()
        precondition(!exists(local) && !exists(newer) && exists(flat) && exists(recent) && exists(other))
        let global = try MemoryDeletion.Target.forChat(key: key, scope: "global", project: project)
        try MemoryDeletion.prepare(global, in: root).commit()
        precondition(!exists(flat) && !exists(recent) && exists(other) && exists(sibling))
        mustFail { _ = try MemoryDeletion.prepare(global, in: root) }
        let link = dir.appendingPathComponent("fake.json")
        try fm.createSymbolicLink(at: link, withDestinationURL: chat)
        mustFail { _ = try MemoryDeletion.prepare(.all, in: root) }
        try fm.removeItem(at: link)
        let all = try MemoryDeletion.prepare(.all, in: root)
        try (Data(contentsOf: other) + Data(" ".utf8)).write(to: other)
        mustFail { try all.commit() }
        precondition(exists(other) && exists(sibling))
        try MemoryDeletion.prepare(.all, in: root).commit()
        precondition(!exists(other) && !exists(sibling) && exists(chat))
        print("Memory deletion fixtures passed")
    }
}
