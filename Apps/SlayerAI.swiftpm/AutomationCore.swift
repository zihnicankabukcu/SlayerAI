import Foundation

enum AutomationKind: String, Codable, CaseIterable {
    case reminder, selfCheck
    var label: String { self == .reminder ? "Hatırlatıcı" : "Sistem denetimi" }
}
enum AutomationRepeat: String, Codable, CaseIterable {
    case once, daily, weekly
    var label: String { self == .once ? "Bir kez" : self == .daily ? "Her 24 saat" : "Her 7 gün" }
    var interval: TimeInterval? { self == .once ? nil : self == .daily ? 86400 : 604800 }
}
enum AutomationNotify: String, Codable, CaseIterable {
    case always, failure, never
    var label: String { self == .always ? "Her sonuç" : self == .failure ? "Yalnız hata" : "Bildirim yok" }
}
struct AutomationRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var owner: UUID?
    var title: String
    var kind: AutomationKind
    var recurrence: AutomationRepeat
    var notify: AutomationNotify
    var next: Date
    var active = true
    var registration = "NOT_REQUESTED"
    var runs: [AutomationRun] = []
    var created = Date()
}
struct AutomationRun: Codable, Identifiable, Equatable {
    var id = UUID()
    var scheduled: Date
    var actual: Date
    var status: String
    var report: String
    var notification = "NOT_REQUESTED"
}
enum AutomationClock {
    static func parse(_ value: String) -> Date? {
        // Require an explicit offset rather than guessing the user's timezone.
        guard value.hasSuffix("Z") || value.range(of: "[+-][0-9]{2}:[0-9]{2}$", options: .regularExpression) != nil else { return nil }
        let parser = ISO8601DateFormatter()
        return parser.date(from: value)
    }
    static func advance(_ date: Date, after now: Date, recurrence: AutomationRepeat) -> Date? {
        guard let interval = recurrence.interval else { return nil }
        let periods = max(1, floor(now.timeIntervalSince(date) / interval) + 1)
        return date.addingTimeInterval(periods * interval)
    }
    static func validate(_ rule: AutomationRule, now: Date) -> String? {
        guard !rule.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, rule.title.count <= 160 else { return "Başlık 1–160 karakter olmalı." }
        let delay = rule.next.timeIntervalSince(now)
        guard delay >= 10, delay <= 366 * 86400 else { return "İlk tarih 10 saniye–366 gün ileride olmalı." }
        if rule.kind == .reminder {
            guard rule.notify == .always else { return "Hatırlatıcı bildirim gerektirir." }
            if let interval = rule.recurrence.interval, delay > interval { return "Tekrarlanan hatırlatıcının ilk zamanı bir sonraki periyot içinde olmalı." }
        }
        return nil
    }
    static func eligible(_ rule: AutomationRule, now: Date) -> Bool {
        rule.active && rule.kind == .selfCheck && rule.next <= now
    }
    static func finalize(_ rule: inout AutomationRule, run: AutomationRun) {
        rule.runs.append(run)
        if rule.runs.count > 30 { rule.runs.removeFirst(rule.runs.count - 30) }
        if let next = advance(rule.next, after: run.actual, recurrence: rule.recurrence) { rule.next = next }
        else { rule.active = false }
    }
    static func shouldNotify(_ policy: AutomationNotify, passed: Bool) -> Bool {
        policy == .always || (policy == .failure && !passed)
    }
}
