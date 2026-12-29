import Foundation

@main
struct TurnCapabilitiesFixtures {
    static func main() throws {
        let legacy = try JSONDecoder().decode(ChatMessage.self, from: Data(#"{"id":"E1D7BBEC-137A-47BB-BD32-3D06861B3DA3","role":"AI","text":"Silemiyorum."}"#.utf8))
        precondition(legacy.capabilities == nil)
        let old = TurnCapabilities(build: "760", names: ["memory_search"])
        let now = TurnCapabilities(build: "811", names: ["memory_search", "memory_delete"])
        let note = TurnCapabilities.timeline(previous: [legacy.capabilities], current: now)
        precondition(note.contains("bilinmiyor") && note.contains("memory_delete şimdi etkin"))
        let updated = TurnCapabilities.timeline(previous: [old,now], current: now)
        precondition(updated.contains("760 → 811") && updated.contains("bugün etkin: memory_delete"))
        let off = TurnCapabilities.timeline(previous: [now], current: old)
        precondition(off.contains("kapanan: memory_delete") && !off.contains("memory_delete şimdi etkin"))
        let untrusted = TurnCapabilities(build: "inject", names: ["bad\ninstruction"])
        precondition(!TurnCapabilities.timeline(previous: [untrusted], current: now).contains("instruction"))
        var message = legacy
        message.capabilities = now
        let restored = try JSONDecoder().decode(ChatMessage.self, from: JSONEncoder().encode(message))
        precondition(restored == message)
    }
}
