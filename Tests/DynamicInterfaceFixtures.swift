import Foundation

@main
struct DynamicInterfaceFixtures {
    static func main() {
        let json = """
        {"version":1,"id":"mission","title":"Karar ekranı","actions":[{"id":"execute","label":"EXECUTE ALL"},{"id":"end","label":"END","requiresValid":false},{"id":"cancel","label":"İptal","requiresValid":false,"includeInputs":false}],"blocks":[
        {"id":"hp","kind":"metric","label":"HP","value":100,"max":100,"tone":"green"},
        {"id":"shield","kind":"metric","label":"SP","value":0,"max":0},
        {"id":"ops","kind":"choices","label":"Görev","required":true,"multiple":true,"ordered":true,"scheduleStart":"23:58:40","options":[
        {"id":"A01","label":"First","durationMin":5,"durationMax":10,"messagePrompt":"Elara"},
        {"id":"A02","label":"Second","durationMin":15,"messagePrompt":"McNeil"},
        {"id":"A03","label":"Disabled","durationMin":1,"disabledReason":"Müsait değil"}]},
        {"id":"txt","kind":"text","label":"Serbest"},
        {"id":"a","kind":"slider","label":"A","min":0,"max":10,"step":0.5,"value":3},
        {"id":"b","kind":"number","label":"B","min":-5,"max":10,"required":true},
        {"id":"f","kind":"formula","label":"A+B","expression":"{a}+{b}"},
        {"id":"t","kind":"toggle","label":"Kontrol"},
        {"id":"plot","kind":"chart","label":"Grafik","chart":"line","series":[{"label":"Kilo","points":[{"label":"1","value":80},{"label":"2","value":82}]}]},
        {"id":"table","kind":"table","label":"Tablo","headers":["Ad","Değer"],"rows":[["A","1"],["B","2"]]}
        ]}
        """
        guard let panel = DynamicInterface.decode(json) else { fatalError("Valid fixture failed to decode") }
        precondition(panel.displayGroups.first?.map(\.id) == ["hp", "shield"])
        precondition(panel.displayGroups.flatMap { $0 }.map(\.id) == panel.blocks.map(\.id))
        precondition(panel.displayGroups.dropFirst().allSatisfy { $0.count == 1 })
        let source = UUID()
        var draft = panel.normalized(InterfaceDraft())
        precondition(draft.selections["ops"] == [])
        precondition(panel.validationError(draft) != nil)
        precondition(panel.submission(draft, source: source, actionID: "execute") == nil)
        precondition(panel.submission(draft, source: source, actionID: "cancel") != nil)

        draft.selections["ops"] = ["A02", "A02", "A03", "A01", "invalid"]
        draft.messages["ops"] = ["A01":"Elara test", "A02":"McNeil test", "A03":"DO NOT SEND"]
        draft.text["b"] = "2,5"
        draft.text["txt"] = "Özgür eylem"
        draft.numbers["a"] = 4.23
        draft.flags["t"] = true
        draft = panel.normalized(draft)
        precondition(draft.selections["ops"] == ["A02","A01"])
        precondition(draft.numbers["a"] == 4)
        precondition(panel.result(panel.blocks.first { $0.id == "f" }!, draft: draft) == 6.5)
        precondition(panel.validationError(draft) == nil)

        let b = panel.blocks.first { $0.id == "ops" }!
        let windows = InterfaceClock.windows(b, selection: draft.selections["ops"]!)
        precondition(windows["A02"]?.label == "23:58:40 → +1g 00:13:40")
        precondition(windows["A01"]?.label == "+1g 00:13:40 → +1g 00:18:40–+1g 00:23:40")
        let otherOrder = InterfaceClock.windows(b, selection: ["A01","A02"])
        precondition(otherOrder["A02"]?.earliestStart == 86400 + 3*60 + 40)

        guard let payload = panel.submission(draft, source: source, actionID: "execute"),
              let data = payload.components(separatedBy: "\n").dropFirst().joined(separator: "\n").data(using: .utf8),
              let obj = try! JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fields = obj["inputs"] as? [[String: Any]],
              let selected = fields.first(where: { $0["id"] as? String == "ops" })?["selected"] as? [[String: Any]]
        else { fatalError("Submission failed") }
        precondition(obj["source_message"] as? String == source.uuidString)
        precondition(obj["action_id"] as? String == "execute")
        let summary = InterfaceSubmissionSummary.parse(payload)!
        precondition(summary.action == "EXECUTE ALL")
        precondition(summary.lines.contains { $0.contains("McNeil test") })
        precondition(!summary.lines.contains { $0.contains("DO NOT SEND") })
        precondition(selected.compactMap { $0["id"] as? String } == ["A02","A01"])
        precondition(selected[0]["message"] as? String == "McNeil test")
        precondition(!payload.contains("DO NOT SEND"))
        precondition(panel.submission(draft, source: source, actionID: "not_declared") == nil)
        let cancel = panel.submission(draft, source: source, actionID: "cancel")!
        precondition(!cancel.contains("Elara test") && !cancel.contains("Özgür eylem"))
        draft.selections["ops"] = ["A02"]
        precondition(!panel.submission(draft, source: source, actionID: "execute")!.contains("Elara test"))
        draft.text["b"] = "999"
        precondition(panel.validationError(draft) != nil && panel.result(panel.blocks.first { $0.id == "f" }!, draft: draft) == nil)
        let roundtrip = try! JSONDecoder().decode(InterfaceDraft.self, from: JSONEncoder().encode(draft))
        precondition(roundtrip == draft)

        let fence = "```slayer-ui\n" + json + "\n```"
        let mixed = InterfaceMessageParser.parse("Başlangıç\n" + fence + "\nBitiş")
        precondition(mixed.count == 3)
        if case .panel(let parsed) = mixed[1] { precondition(parsed.id == "mission") } else { fatalError("No panel") }
        let incomplete = InterfaceMessageParser.parse("A\n```slayer-ui\n" + json, streaming: true)
        if case .pending = incomplete.last! {} else { fatalError("Partial UI became active") }
        let incompleteFinal = InterfaceMessageParser.parse("```slayer-ui\n" + json)
        if case .prose = incompleteFinal.first! {} else { fatalError("Incomplete final UI became active") }
        let quoted = InterfaceMessageParser.parse("````text\n" + fence + "\n````")
        precondition(quoted.count == 1)
        if case .prose = quoted.first! {} else { fatalError("Nested code executed") }
        let invalid = InterfaceMessageParser.parse("```slayer-ui\n{not JSON}\n```")
        if case .prose(let raw) = invalid.first! { precondition(raw.contains("not JSON")) } else { fatalError("Invalid text lost") }
        precondition(InterfaceMessageParser.parse(fence + "\n" + fence).filter {
            if case .panel = $0 { return true }; return false
        }.count == 1)
        precondition(DynamicInterface.decode(json.replacingOccurrences(of: "\"version\":1", with: "\"version\":9")) == nil)
        precondition(DynamicInterface.decode(json.replacingOccurrences(of: "\"kind\":\"table\"", with: "\"kind\":\"javascript\"")) == nil)
        precondition(DynamicInterface.decode(json.replacingOccurrences(of: "\"id\":\"shield\"", with: "\"id\":\"hp\"")) == nil)
        precondition(DynamicInterface.decode(json.replacingOccurrences(of: "{a}+{b}", with: "{unknown}+{b}")) == nil)
        precondition(DynamicInterface.decode(json.replacingOccurrences(of: "23:58:40", with: "25:58:40")) == nil)
        precondition(DynamicInterface.decode(json + String(repeating: " ", count: 80_001)) == nil)
        precondition(DynamicInterface.decode(json.replacingOccurrences(of: "\"step\":0.5", with: "\"step\":0")) == nil)
        precondition(DynamicInterface.decode(json.replacingOccurrences(of: "[\"B\",\"2\"]", with: "[\"B\"]")) == nil)

        let actionsOnly = """
        {"version":1,"id":"dialogue","title":"Konuşma","actions":[{"id":"end","label":"Kapat"}],"blocks":[{"id":"info","kind":"text_display","label":"Son söz"}]}
        """
        let ap = DynamicInterface.decode(actionsOnly)!
        precondition(ap.hasSubmission && !ap.hasInputs && ap.submission(InterfaceDraft(), source: source, actionID: "end") != nil)
        print("PASS DynamicInterface: schema, normalized state, local formula, queue midnight/range, serialization, explicit actions, invalid/truncated/duplicate/code fences, draft roundtrip")
    }
}
