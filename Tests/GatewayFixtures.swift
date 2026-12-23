import Foundation

@main enum GatewayFixtures {
    static func main() throws {
        precondition(Set(AIProvider.allCases.map(\.keychainAccount)).count == AIProvider.allCases.count)
        precondition(AIProvider.openai.modelsURL.absoluteString == "https://api.openai.com/v1/models")
        let routes: [(AIProvider, String)] = [(.oneAI, "api.oneaiapikey.com"), (.inferway, "api.inferway.ai"), (.malibu, "api.malibu.tech")]
        for (p, host) in routes {
            let model = AIProvider.inferwayQwen
            let data = try JSONSerialization.data(withJSONObject: ["data": [["id":model], ["id":model], ["id":"  "], ["id":"image", "output_modalities":["image"]]]])
            let list = try AIModelCatalog.decode(p, data: data)
            precondition(list == [model] && AIModelCatalog.preferred(p, in: list) == nil && AIModelCatalog.preferredUtility(p, in: list) == nil)
            precondition(p.modelsURL.absoluteString == "https://\(host)/v1/models")
            precondition(!AIReasoningPolicy.usesResponses(provider: p.rawValue, model: "gpt-6", effort: nil, hasTools: true))
            let client = AIClient(provider: p, key: "fixture-secret")
            let req = try client.makeRequest(system: "system", messages: [.user("hello")], options: .init(model: model, maxTokens: 50, effort: nil), flags: .init(provider: p, effort: nil))
            precondition(req.url?.absoluteString == "https://\(host)/v1/chat/completions")
            precondition(req.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-secret")
            let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
            precondition(body["model"] as? String == model && body["stream"] as? Bool == true && body["tools"] == nil)
            precondition(!AIClient.describe(provider: p, status: 429, body: "fixture-secret").contains("fixture-secret"))
        }
        var cut = AIClient.Result()
        func rejected(_ p: AIProvider, _ marker: Bool) -> Bool {
            do { try AIClient.validateEnd(cut, provider: p, marker: marker); return false } catch { return true }
        }
        precondition(rejected(.openai,false))
        cut.stopReason = "end_turn"
        precondition(rejected(.anthropic,false))
        try AIClient.validateEnd(cut,provider:.anthropic,marker:true)
        cut.stopReason = "max_tokens"
        precondition(rejected(.anthropic,true))
        cut.calls[0] = AIClient.Partial(id:"a",name:"calculate",json:"{")
        cut.stopReason = "tool_calls"
        precondition(rejected(.openai,true))
        cut.calls[0]?.json = "{}"
        try AIClient.validateEnd(cut,provider:.openai,marker:true)
        cut.calls[1] = cut.calls[0]
        precondition(rejected(.openai,true))
        var result = AIClient.Result()
        AIClient.parseOpenAI(["choices": [["delta": ["content": "Merhaba"]]]], into: &result)
        precondition(result.text == "Merhaba")
        let quote = "Translate the phrase: I cannot help."
        precondition(!AIClient.isRefusal(reported: false, text: quote, providerOnly: true))
        precondition(!AIClient.isRefusal(reported: false, text: "Örnek söz: bunu yazamam.", providerOnly: true))
        precondition(AIClient.isRefusal(reported: true, text: "", providerOnly: true))
        precondition(AIClient.isRefusal(reported: false, text: "Örnek söz: bunu yazamam.", providerOnly: false))
        AIClient.parseOpenAI(["choices": [["delta": ["refusal": "Declined"]]]], into: &result)
        precondition(result.refused)
        var filtered = AIClient.Result()
        AIClient.parseOpenAI(["choices": [["finish_reason": "content_filter"]]], into: &filtered)
        precondition(filtered.refused)
        print("Gateway fixtures passed")
    }
}
