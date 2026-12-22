import Foundation

@main struct ReasoningPolicyFixtures {
    static func main() {
        let sol = AIReasoningPolicy.levels(provider: "openai", model: "gpt-6.2-sol")
        precondition(sol == ["low", "medium", "high", "xhigh", "max"])
        precondition(AIReasoningPolicy.selection(provider: "openai", model: "gpt-6.2-sol", stored: "high", legacy: "medium") == "high")
        precondition(AIReasoningPolicy.selection(provider: "openai", model: "gpt-6.2-sol", stored: "none", legacy: "medium") == "auto")
        precondition(AIReasoningPolicy.selection(provider: "anthropic", model: "claude-sonnet-5-5", stored: nil, legacy: "medium") == "medium")
        precondition(AIReasoningPolicy.selection(provider: "anthropic", model: "claude-sonnet-5-5", stored: "auto", legacy: "medium") == "auto")
        precondition(AIReasoningPolicy.levels(provider: "openai", model: "gpt-4o").isEmpty)
        precondition(AIReasoningPolicy.usesResponses(provider: "openai", model: "gpt-6.2-sol", effort: "high", hasTools: false))
        precondition(AIReasoningPolicy.usesResponses(provider: "openai", model: "gpt-6.2-sol", effort: nil, hasTools: true))
        precondition(!AIReasoningPolicy.usesResponses(provider: "anthropic", model: "claude-sonnet-5-5", effort: "high", hasTools: true))
        print("Reasoning policy fixtures passed")
    }
}
