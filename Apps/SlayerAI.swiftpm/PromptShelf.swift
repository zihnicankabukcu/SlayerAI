import Foundation

actor PromptShelf {
    static let shared = PromptShelf()
    struct Item: Identifiable {
        let book: StudioBook
        let bytes: Data
        var id: UUID { book.id }
    }
    private func folder() throws -> URL {
        if let e = WorkspaceStore.shared.error { throw WorkspaceError(e) }
        return try WorkspacePathGuard.ensureChild("Prompts", in: WorkspaceStore.shared.root)
    }
    func list() throws -> ([Item], Int) {
        let urls = try FileManager.default.contentsOfDirectory(at:folder(),includingPropertiesForKeys:nil)
        var items = [Item]()
        var pending = 0
        for url in urls {
            if url.lastPathComponent.hasSuffix(".json.icloud") {
                try? FileManager.default.startDownloadingUbiquitousItem(at:url)
                pending += 1
                continue
            }
            guard url.pathExtension == "json", let id = UUID(uuidString:url.deletingPathExtension().lastPathComponent) else { continue }
            do {
                let info = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true else { pending += 1; continue }
                let bytes = try WorkspaceStore.read(url)
                let book = try JSONDecoder().decode(StudioBook.self,from:bytes)
                guard book.id == id, !book.versions.isEmpty, Set(book.versions.map(\.id)).count == book.versions.count else { pending += 1; continue }
                items.append(Item(book:book,bytes:bytes))
            } catch { pending += 1 }
        }
        return (items.sorted { ($0.book.versions.last?.date ?? .distantPast) > ($1.book.versions.last?.date ?? .distantPast) }, pending)
    }
    func save(_ draft: StudioDraft, over old: Item?) throws -> Item {
        var book = old?.book ?? StudioBook()
        guard book.append(draft) else { throw WorkspaceError("Kaydedilecek değişiklik yok.") }
        let file = try folder().appendingPathComponent(book.id.uuidString + ".json")
        let bytes = try JSONEncoder().encode(book)
        try WorkspaceStore.write(bytes,to:file,expected:old?.bytes,compare:true)
        return Item(book:book,bytes:bytes)
    }
}
