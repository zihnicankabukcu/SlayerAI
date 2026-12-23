import Foundation
@main struct BackupFixtures {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let active = root.appendingPathComponent("active")
        let copies = root.appendingPathComponent("copies")
        let target = root.appendingPathComponent("target")
        for item in [active,copies,target] { try fm.createDirectory(at:item,withIntermediateDirectories:true) }
        let original = Data("abc".utf8)
        try original.write(to:active.appendingPathComponent("profile.txt"))
        _ = try WorkspaceBackup.create(source:active,target:copies)
        let backup = try fm.contentsOfDirectory(at:copies,includingPropertiesForKeys:nil)[0]
        func restore(_ dest: URL) throws { _ = try WorkspaceBackup.restore(source:backup,target:dest,active:active) }
        precondition((try? restore(active)) == nil)
        try restore(target)
        let folder = try fm.contentsOfDirectory(at:target,includingPropertiesForKeys:nil)[0]
        let recovered = try Data(contentsOf:folder.appendingPathComponent("SlayerAI/profile.txt"))
        precondition(recovered == original && fm.fileExists(atPath:folder.appendingPathComponent("SlayerAI/workspace.json").path))
        try Data("xyz".utf8).write(to:backup.appendingPathComponent("profile.txt"))
        precondition((try? restore(target)) == nil)
        let after = try fm.contentsOfDirectory(atPath:target.path)
        let live = try Data(contentsOf:active.appendingPathComponent("profile.txt"))
        precondition(after.count == 1 && live == original)
        print("Backup fixtures passed")
    }
}
