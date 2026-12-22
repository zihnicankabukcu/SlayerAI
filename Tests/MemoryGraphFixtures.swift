import Foundation

@main struct MemoryGraphFixtures {
    static func main() {
        let order = MemoryGraphCore.recallOrder(matches: [1,2,3,4,5], profile: [6,7,8,9], assistant: [10])
        precondition(order == [1,2,3,4,6,7,8,10,5,9])
        precondition(MemoryGraphCore.recallOrder(matches: [], profile: Array(1...12), assistant: []).count == 6)
        let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
        func r(_ id: UUID, _ time: Double, _ parents: [UUID]?) -> MemoryGraphCore.Revision {
            .init(id: id, date: Date(timeIntervalSince1970: time), predecessors: parents)
        }
        func check(_ name: String, _ revisions: [MemoryGraphCore.Revision], _ expected: Set<UUID>) {
            precondition(Set(MemoryGraphCore.heads(revisions)) == expected, name)
            print("PASS: " + name)
        }
        check("empty", [], [])
        check("legacy archive", [r(a, 1, nil), r(b, 2, nil)], [b])
        check("first modern update", [r(a, 1, nil), r(b, 2, [a])], [b])
        check("concurrent fork", [r(a, 1, nil), r(b, 2, [a]), r(c, 3, [a])], [b,c])
        check("manual resolution", [r(a, 1, nil), r(b, 2,[a]), r(c, 3,[a]), r(d,4,[b,c])], [d])
        check("late sync branch survives", [r(a,1,nil),r(b,2,[a]),r(c,3,[a]),r(d,4,[b,c]),r(e,2.5,[a])], [d,e])
        check("legacy client later write", [r(a,1,nil),r(b,2,[a]),r(c,3,nil)], [b,c])
        check("clock skew cannot resurrect parent", [r(a,5,[]),r(b,2,[a])], [b])
        check("out-of-order arrival", [r(b,2,[a])], [b])
        print("MemoryGraph fixtures passed")
    }
}
