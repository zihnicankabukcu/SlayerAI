import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Validate real directory entries rather than comparing resolved URL strings.
/// File Providers may use aliased ancestors and a not-yet-created child has no
/// canonical filesystem identity. Only ordinary directories are accepted; a
/// symlink (including a dangling one) or a regular file is never followed or replaced.
enum WorkspacePathGuard {
    // Preserve the original installation, including existing iCloud bookmarks.
    static func workspaceName(bundleID: String) -> String {
        bundleID.lowercased() == "com.zihnicankabukcu.slayerai" ? "SlayerAI" : "Workspace-" + bundleID
    }

    enum Failure: LocalizedError {
        case invalidName(String), unsafeParent, unsafeEntry(String), inaccessible(String, Int32)
        var errorDescription: String? {
            switch self {
            case .invalidName(let name): return "Geçersiz klasör adı: \(name)"
            case .unsafeParent: return "Üst klasör erişilebilir bir gerçek klasör değil."
            case .unsafeEntry(let name): return "Klasör güvenli değil (bağlantı veya dosya): \(name). Mevcut veri değiştirilmedi."
            case .inaccessible(let name, let code): return "Klasör erişilemedi: \(name) (\(code))."
            }
        }
    }

    private enum Entry: Equatable { case missing, directory, other }

    private static func entry(_ url: URL) throws -> Entry {
        // lstat must receive a path without a trailing slash: otherwise a
        // symlink to a directory could be dereferenced by the kernel.
        var path = url.path
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        var info = stat()
        let result = path.withCString { lstat($0, &info) }
        if result == 0 {
            return (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) ? .directory : .other
        }
        let code = errno
        if code == ENOENT { return .missing }
        throw Failure.inaccessible(url.lastPathComponent, code)
    }

    private static func childURL(_ name: String, in parent: URL) throws -> URL {
        guard !name.isEmpty, name != ".", name != "..",
              !name.contains("/"), !name.contains("\\"), !name.contains("\u{0}") else {
            throw Failure.invalidName(name)
        }
        guard try entry(parent) == .directory else { throw Failure.unsafeParent }
        return parent.appendingPathComponent(name, isDirectory: true)
    }

    static func existingChild(_ name: String, in parent: URL) -> URL? {
        guard let child = try? childURL(name, in: parent),
              (try? entry(child)) == .directory else { return nil }
        return child
    }

    @discardableResult
    static func ensureChild(_ name: String, in parent: URL) throws -> URL {
        let child = try childURL(name, in: parent)
        switch try entry(child) {
        case .directory: return child
        case .other: throw Failure.unsafeEntry(name)
        case .missing:
            do {
                try FileManager.default.createDirectory(at: child, withIntermediateDirectories: false)
            } catch {
                // Another device/provider may have created it while we waited.
                // Reuse only a real directory, never a link or a regular file.
                guard (try? entry(child)) == .directory else { throw error }
            }
            guard try entry(child) == .directory else { throw Failure.unsafeEntry(name) }
            return child
        }
    }

    static func ensureLayout(in root: URL, memoryFolders: [String]) throws {
        for name in ["conversations", "files", "Media", "Agents"] {
            try ensureChild(name, in: root)
        }
        let memory = try ensureChild("memory", in: root)
        for name in memoryFolders { try ensureChild(name, in: memory) }
    }
}
