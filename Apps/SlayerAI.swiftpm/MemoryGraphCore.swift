import Foundation

/// Immutable revision DAG. Legacy files had no parents and remain a linear archive.
enum MemoryGraphCore {
    struct Revision {
        let id: UUID
        let date: Date
        let predecessors: [UUID]?
    }

    static func heads(_ revisions: [Revision]) -> [UUID] {
        let sorted = revisions.sorted { $0.date == $1.date ? $0.id.uuidString > $1.id.uuidString : $0.date > $1.date }
        let modern = sorted.filter { $0.predecessors != nil }
        guard !modern.isEmpty else { return sorted.first.map { [$0.id] } ?? [] }
        let referenced = Set(modern.flatMap { $0.predecessors ?? [] })
        var active = modern.filter { !referenced.contains($0.id) }
        // A legacy client may have added a later update while another device was offline.
        if let legacy = sorted.first(where: { $0.predecessors == nil }),
           !referenced.contains(legacy.id), let newest = modern.first, legacy.date >= newest.date {
            active.append(legacy)
        }
        // Malformed cyclic metadata must not hide all records.
        if active.isEmpty { return modern.map(\.id) }
        return active.map(\.id)
    }
}
