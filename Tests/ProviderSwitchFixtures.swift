import Foundation

@main enum ProviderSwitchFixtures {
    static func main() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        let legacy = Data(#"{"provider":"anthropic","models":{"anthropic":"claude-sonnet-5-6"},"effort":"medium"}"#.utf8)
        var selection = try decoder.decode(AIEngineSettings.self, from: legacy)
        precondition(selection.provider == .anthropic && selection.enabledGatewayTools.isEmpty)
        precondition(selection.models["anthropic"] == "claude-sonnet-5-6")
        precondition(selection.effort == "medium" && selection.modelEfforts.isEmpty)
        selection.modelEfforts["anthropic:claude-sonnet-5-6"] = "high"
        selection.utilityModels["anthropic"] = "claude-haiku-5-5"
        selection.catalog["anthropic"] = ["claude-sonnet-5-6", "claude-haiku-5-5"]
        selection.models["openai"] = "gpt-6.2-sol"
        selection.utilityModels["openai"] = ""
        selection.modelEfforts["openai:gpt-6.2-sol"] = "low"
        selection.models["inferway"] = "same-model"
        selection.models["malibu"] = "same-model"
        selection.enabledGatewayTools.insert("inferway:same-model")

        let saved = selection
        for provider in AIProvider.allCases {
            selection.provider = provider
            selection = try decoder.decode(AIEngineSettings.self, from: encoder.encode(selection))
            var expected = saved
            expected.provider = provider
            precondition(selection == expected, "Switching provider changed a saved preference")
        }
        selection.provider = .anthropic
        precondition(selection == saved)
        print("Provider switch fixtures passed")
    }
}
