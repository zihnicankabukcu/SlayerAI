import Foundation
@main struct AutomationFixtures {
    static func main() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86400
        var rule = AutomationRule(title:"Test",kind:.selfCheck,recurrence:.daily,notify:.failure,next:start)
        precondition(AutomationClock.advance(start,after:start,recurrence:.daily) == start.addingTimeInterval(day))
        precondition(AutomationClock.advance(start,after:start.addingTimeInterval(3*day+17),recurrence:.daily) == start.addingTimeInterval(4*day))
        precondition(AutomationClock.advance(start,after:start,recurrence:.once) == nil)
        precondition(AutomationClock.parse("2026-12-20T14:00:00+03:00") == AutomationClock.parse("2026-12-20T11:00:00Z"))
        precondition(AutomationClock.parse("2026-12-20T14:00:00") == nil)
        precondition(!AutomationClock.eligible(rule,now:start.addingTimeInterval(-1)))
        precondition(AutomationClock.eligible(rule,now:start))
        let run = AutomationRun(scheduled:start,actual:start.addingTimeInterval(3*day),status:"PASS",report:"fixture")
        AutomationClock.finalize(&rule,run:run)
        precondition(rule.runs.count == 1 && rule.next == start.addingTimeInterval(4*day))
        precondition(!AutomationClock.eligible(rule,now:run.actual))
        precondition(!AutomationClock.shouldNotify(.failure,passed:true) && AutomationClock.shouldNotify(.failure,passed:false) && !AutomationClock.shouldNotify(.never,passed:false))
        rule.recurrence = .once
        AutomationClock.finalize(&rule,run:run)
        precondition(!rule.active)
        let decoded = try JSONDecoder().decode(AutomationRule.self,from:JSONEncoder().encode(rule))
        precondition(decoded == rule)
        var reminder = AutomationRule(title:"Reminder",kind:.reminder,recurrence:.daily,notify:.always,next:start.addingTimeInterval(day+10))
        precondition(AutomationClock.validate(reminder,now:start) != nil)
        reminder.next = start.addingTimeInterval(60)
        precondition(AutomationClock.validate(reminder,now:start) == nil)
        precondition(!AutomationClock.eligible(reminder,now:start.addingTimeInterval(60)))
        for kind in [AutomationKind.dailyRequests,.monthlyTokens] {
            var check = AutomationRule(title:"Test",kind:kind,recurrence:.hourly,notify:.failure,next:start.addingTimeInterval(60),threshold:100)
            precondition(AutomationClock.validate(check,now:start) == nil)
            precondition(AutomationReading.evaluate(check,value:99).passed)
            precondition(AutomationReading.evaluate(check,value:100).status == "WARN")
            precondition(AutomationReading.evaluate(check,value:nil).status == "UNKNOWN")
            let copy = try JSONDecoder().decode(AutomationRule.self,from:JSONEncoder().encode(check))
            precondition(copy == check)
            check.threshold = kind == .dailyRequests ? 10001 : 1000000001
            precondition(AutomationClock.validate(check,now:start) != nil)
        }
        var power = AutomationRule(title:"Test",kind:.lowPower,recurrence:.daily,notify:.never,next:start.addingTimeInterval(60))
        precondition(AutomationReading.evaluate(power,value:0).passed)
        precondition(AutomationReading.evaluate(power,value:1).status == "WARN")
        power.threshold = 1
        precondition(AutomationClock.validate(power,now:start) != nil)
        print("Automation fixtures passed")
    }
}
