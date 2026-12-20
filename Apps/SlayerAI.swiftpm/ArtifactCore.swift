import Foundation

enum ArtifactCore {
    static let limit = 1_000_000

    static func validName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 160 && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
        && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\")
        && name.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
        && !(name as NSString).pathExtension.isEmpty
    }

    static func revision(_ original: Data, content: String, append: Bool) -> Data? {
        guard original.count <= limit, String(data: original, encoding: .utf8) != nil else { return nil }
        let addition = Data(content.utf8)
        guard addition.count <= limit else { return nil }
        var result = append ? original : Data()
        // Exact append: whitespace and separators are chosen by the caller.
        result.append(addition)
        return result.count <= limit ? result : nil
    }
}
