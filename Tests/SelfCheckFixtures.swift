import Foundation
struct AITool {
    let name: String
    let description: String
    let schema: String
}
@main struct SelfCheckFixtures {
    static func main() {
        let checks = SelfCheck.run()
        print(SelfCheck.report(checks))
        precondition(checks.count == 13 && checks.allSatisfy(\.passed), "Local fixture failed")
        precondition(SelfCheck.report(checks).contains("NOT TESTED"))
    }
}
