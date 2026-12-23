import Foundation

@main enum MediaDeletionFixtures {
    static func main() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        for name in ["Photos", "Analysis", "Index", "files"] {
            try fm.createDirectory(at: dir.appendingPathComponent(name), withIntermediateDirectories: false)
        }
        let id = UUID(), stem = id.uuidString
        let bytes = Data("unit".utf8)
        let targets = ["Photos/\(stem).jpg", "Index/\(stem).json", "Analysis/\(stem)-ocr.txt",
                       "Analysis/\(stem)-report-a.json", "Analysis/\(stem)-frame-a.jpg"]
        let others = ["files/\(stem).jpg", "Analysis/\(UUID().uuidString)-ocr.txt", "Analysis/\(stem)2-ocr.txt"]
        func url(_ path: String) -> URL { dir.appendingPathComponent(path) }
        func exists(_ path: String) -> Bool { fm.fileExists(atPath: url(path).path) }
        for path in targets + others { try bytes.write(to: url(path)) }
        func remove(_ file: String, matches: Bool = true) throws {
            try MediaDeletion.remove(in: dir, id: id, category: "Photos", file: file, expectedSize: bytes.count) {
                matches && $0 == bytes
            }
        }
        let name = stem + ".jpg"
        do { try remove(name, matches: false); fatalError("stale entry") } catch MediaDeletion.Failure.changed {}
        do { try remove("../files/" + name); fatalError("bad path") } catch MediaDeletion.Failure.unsafe {}
        let link = url("Analysis/\(stem)-shortcut")
        try fm.createSymbolicLink(at: link, withDestinationURL: url(others[0]))
        do { try remove(name); fatalError("unsafe link") } catch MediaDeletion.Failure.unsafe {}
        precondition((targets + others).allSatisfy(exists))
        try fm.removeItem(at: link)
        try remove(name)
        precondition(!targets.contains(where: exists) && others.allSatisfy(exists))
        print("Media deletion fixtures passed")
    }
}
