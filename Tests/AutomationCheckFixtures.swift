import Foundation

@main struct AutomationCheckFixtures {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let next = now.addingTimeInterval(60)
        var rule = AutomationRule(title: "Pil", kind: .battery, recurrence: .sixHourly, notify: .failure, next: next, threshold: 20)
        precondition(AutomationClock.validate(rule, now: now) == nil)
        precondition(AutomationClock.eligible(rule, now: next))
        precondition(AutomationReading.evaluate(rule, value: 21).passed)
        precondition(AutomationReading.evaluate(rule, value: 20).status == "WARN")
        precondition(AutomationReading.evaluate(rule, value: nil).status == "UNKNOWN")
        precondition(AutomationClock.advance(next, after: next, recurrence: .sixHourly) == next.addingTimeInterval(21600))
        precondition(AutomationClock.advance(next, after: next.addingTimeInterval(7201), recurrence: .hourly) == next.addingTimeInterval(10800))
        rule.threshold = 101
        precondition(AutomationClock.validate(rule, now: now) != nil)
        rule.kind = .monthlyRequests
        precondition(AutomationClock.validate(rule, now: now) == nil)
        precondition(AutomationReading.evaluate(rule, value: 100).passed)
        precondition(!AutomationReading.evaluate(rule, value: 101).passed)
        let copy = try JSONDecoder().decode(AutomationRule.self, from: JSONEncoder().encode(rule))
        precondition(copy == rule)
        rule.threshold = nil
        precondition(AutomationClock.validate(rule, now: now) != nil)
        rule.kind = .thermal
        precondition(AutomationReading.evaluate(rule, value: 1).passed)
        precondition(AutomationReading.evaluate(rule, value: 2).status == "WARN")
        precondition(AutomationReading.evaluate(rule, value: 3).status == "WARN")
        precondition(AutomationReading.evaluate(rule, value: 4).status == "UNKNOWN")
        precondition(!AutomationClock.shouldNotify(.never, passed: false))
        precondition(AutomationClock.shouldNotify(.failure, passed: false))
        rule.kind = .reminder
        rule.notify = .always
        precondition(AutomationClock.validate(rule, now: now) != nil)
        rule.recurrence = .daily
        let legacyData = try JSONEncoder().encode(rule)
        precondition(!String(decoding: legacyData, as: UTF8.self).contains("threshold"))
        let legacy = try JSONDecoder().decode(AutomationRule.self, from: legacyData)
        precondition(legacy == rule && AutomationClock.validate(legacy, now: now) == nil)
        print("Automation check fixtures passed")
    }
}
