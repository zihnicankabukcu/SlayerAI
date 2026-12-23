import Foundation

@main struct OmniCoreFixtures {
    static func main() throws {
        func eq(_ input: String, _ target: Double, degrees: Bool = false) throws {
            let actual = try ScientificExpression.evaluate(input, degrees: degrees)
            precondition(abs(actual - target) < 1e-9, input)
        }
        try eq("2^3^2", 512); try eq("-2^2", -4); try eq("sin(30)", 0.5, degrees: true)
        try eq("sqrt(16)+1e-3", 4.001); try eq("2*(-3+4)", 2)
        for input in ["1/0","sqrt(-1)","1 2","shell(1)","2+","2(3)"] {
            precondition((try? ScientificExpression.evaluate(input)) == nil, input)
        }
        precondition(ContextCore.excerpt(String(repeating: "x", count: 100), limit: 20).count == 20)
        precondition(ContextCore.budgeted(["abc","def"], budget: 5, maxRows: 2) == ["abc"])
        precondition(StudioPages.parse("3, 1-2", count: 3) == [2,0,1])
        for bad in ["", "0", "1,1", "3-2", "1-", "1-101", "201", "1,,2", "-5"] {
            precondition(StudioPages.parse(bad, count: 200) == nil)
        }
        precondition(CapabilityCore.recurringFailures(["web", "web", "git", "old", "old"], enabled: ["web", "git"]) == ["web"])
        let inventory = CapabilityCore.inventory(["create_image", "new_tool", "create_image", "memory_search"])
        precondition(inventory.flatMap { $0.active }.sorted() == ["create_image", "memory_search", "new_tool"])
        precondition(CapabilityCore.inventory([]).allSatisfy { $0.active.isEmpty })
        for name in ["memory_delete", "memory_write", "memory_search", "media_read", "media_search", "search_chats", "search_all_chats"] {
            precondition(!CapabilityCore.allowed(name, personal: false))
            precondition(CapabilityCore.allowed(name, personal: true))
        }
        precondition(CapabilityCore.allowed("chat_search_current", personal: false))
        let caps = CapabilityCore.report(names: ["scientific_calculate"], model: "test", memory: "off")
        precondition(caps.contains("scientific_calculate") && caps.contains("KAPALI"))
        let fixture = """
        [{"id":"example","title":"Sample","current_node":"b","mapping":{
          "root":{"parent":null,"message":{"author":{"role":"system"},"content":{"parts":["ignore me"]}}},
          "a":{"parent":"root","message":{"author":{"role":"user"},"content":{"parts":["hello"]}}},
          "b":{"parent":"a","message":{"author":{"role":"assistant"},"content":{"parts":["reply",{"asset":"missing"}]}}},
          "other":{"parent":"a","message":{"author":{"role":"assistant"},"content":{"parts":["other branch"]}}}
        }},{"id":"cycle","current_node":"x","mapping":{"x":{"parent":"x"}}}]
        """
        let archive = try ChatImportCore.parse(Data(fixture.utf8))
        precondition(archive.chats.count == 1 && archive.skipped == 1 && archive.omittedContent == 1)
        precondition(archive.chats[0].messages.map(\.text) == ["hello","reply"])
        precondition(archive.chats[0].messages.map(\.role) == ["USER","AI"])
        print("Omni core fixtures passed")
    }
}
