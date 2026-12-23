import Foundation

enum AutomationKind: String, Codable, CaseIterable {
    case reminder, selfCheck, battery, thermal, monthlyRequests, dailyRequests, monthlyTokens, lowPower
    var isCheck: Bool { self != .reminder }
    var label: String {
        switch self {
        case .reminder: return "Hatırlatıcı"
        case .selfCheck: return "Sistem denetimi"
        case .battery: return "Düşük pil"
        case .thermal: return "Cihaz sıcaklığı"
        case .dailyRequests: return "Günlük API yanıtları"
        case .monthlyTokens: return "Aylık token kullanımı"
        case .lowPower: return "Düşük güç modu"
        case .monthlyRequests: return "Aylık API kullanımı"
        }
    }
    func validThreshold(_ value: Int) -> Bool {
        switch self {
        case .dailyRequests: return (1...10_000).contains(value)
        case .monthlyTokens: return (1...1_000_000_000).contains(value)
        case .monthlyRequests: return (1...1_000_000).contains(value)
        case .battery: return (1...100).contains(value)
        default: return false
        }
    }
    var allowedRepeats: [AutomationRepeat] {
        isCheck ? AutomationRepeat.allCases : [.once, .daily, .weekly]
    }
    var hint: String {
        switch self {
        case .reminder: return "Hatırlatıcı metni kilit ekranında görünebilir."
        case .selfCheck: return "Uygulamanın yerel testlerini çalıştırır."
        case .battery: return "Pil seçtiğin yüzdeye veya altına indiğinde uyarır."
        case .thermal: return "iOS ciddi veya kritik ısınma bildirirse uyarır. Derece ölçmez."
        case .dailyRequests: return "Yerel gece yarısından beri cihazda kaydedilen model yanıtlarını sayar. Yardımcı adımlar dahil, son 10.000 kayıtla sınırlı."
        case .monthlyTokens: return "Cihazdaki aylık giriş ve çıkış token toplamını izler. Eksik raporlar ve sıfırlamalar sayacı etkileyebilir. Ücret veya kota değildir."
        case .lowPower: return "Ölçüm anında iOS düşük güç modu açıksa uyarır."
        case .monthlyRequests: return "Bu cihazda tüm sağlayıcılar için ay başından veya son sıfırlamadan beri sayılan API yanıtlarını izler. Eşiğe ulaşınca uyarır. Kullanımı durdurmaz ve sağlayıcı kotasını ölçmez."
        }
    }
}

struct AutomationReading {
    let status: String
    let report: String
    var passed: Bool { status == "PASS" }
    static func evaluate(_ rule: AutomationRule, value: Int?) -> AutomationReading {
        let unknown = AutomationReading(status: "UNKNOWN", report: "\(rule.kind.label) ölçümü alınamadı.")
        guard let value, value >= 0 else { return unknown }
        func sample(_ warning: Bool, _ text: String) -> AutomationReading {
            AutomationReading(status: warning ? "WARN" : "PASS", report: text)
        }
        switch rule.kind {
        case .battery:
            guard let threshold = rule.threshold, value <= 100 else { return unknown }
            return sample(value <= threshold, "Pil %\(value) · Uyarı eşiği ≤ %\(threshold)")
        case .lowPower:
            guard value <= 1 else { return unknown }
            return sample(value == 1, value == 1 ? "Düşük güç modu açık" : "Düşük güç modu kapalı")
        case .dailyRequests, .monthlyTokens:
            guard let threshold = rule.threshold, rule.kind.validThreshold(threshold) else { return unknown }
            return sample(value >= threshold, "\(rule.kind.label) · \(value) ≥ \(threshold) koşulu " + (value >= threshold ? "sağlandı" : "sağlanmadı"))
        case .monthlyRequests:
            guard let threshold = rule.threshold else { return unknown }
            return sample(value >= threshold, "Yerel sayaç \(value) API yanıtı · Uyarı eşiği ≥ \(threshold)")
        case .thermal:
            let states = ["Normal", "Hafif", "Ciddi", "Kritik"]
            guard states.indices.contains(value) else { return unknown }
            return sample(value >= 2, "iOS ısınma düzeyi · " + states[value])
        default: return unknown
        }
    }
}
enum AutomationRepeat: String, Codable, CaseIterable {
    case once, hourly, sixHourly, daily, weekly
    var label: String {
        switch self {
        case .once: return "Bir kez"
        case .hourly: return "Her saat"
        case .sixHourly: return "Her 6 saat"
        case .daily: return "Her 24 saat"
        case .weekly: return "Her 7 gün"
        }
    }
    var interval: TimeInterval? {
        switch self {
        case .once: return nil
        case .hourly: return 3600
        case .sixHourly: return 21600
        case .daily: return 86400
        case .weekly: return 604800
        }
    }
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
    var threshold: Int? = nil
    var summary: String {
        if let threshold {
            if kind == .monthlyTokens || kind == .dailyRequests { return "\(kind.label) ≥ \(threshold)" }
            if kind == .battery { return "Pil ≤ %\(threshold)" }
            if kind == .monthlyRequests { return "Aylık API yanıtı ≥ \(threshold)" }
        }
        return kind.label
    }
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
        guard rule.kind.allowedRepeats.contains(rule.recurrence) else { return "Bu tekrar türü hatırlatıcıda kullanılamaz." }
        switch rule.kind {
        case .battery:
            guard (1...100).contains(rule.threshold ?? 0) else { return "Pil eşiği 1–100 arasında olmalı." }
        case .dailyRequests:
            guard rule.kind.validThreshold(rule.threshold ?? 0) else { return "Günlük eşik 1–10.000 arasında olmalı." }
        case .monthlyTokens:
            guard rule.kind.validThreshold(rule.threshold ?? 0) else { return "Token eşiği 1–1.000.000.000 arasında olmalı." }
        case .monthlyRequests:
            guard rule.kind.validThreshold(rule.threshold ?? 0) else { return "Yanıt eşiği 1–1.000.000 arasında olmalı." }
        default:
            guard rule.threshold == nil else { return "Bu denetim eşik kullanmaz." }
        }
        let delay = rule.next.timeIntervalSince(now)
        guard delay >= 10, delay <= 366 * 86400 else { return "İlk tarih 10 saniye–366 gün ileride olmalı." }
        if rule.kind == .reminder {
            guard rule.notify == .always else { return "Hatırlatıcı bildirim gerektirir." }
            if let interval = rule.recurrence.interval, delay > interval { return "Tekrarlanan hatırlatıcının ilk zamanı bir sonraki periyot içinde olmalı." }
        }
        return nil
    }
    static func eligible(_ rule: AutomationRule, now: Date) -> Bool {
        rule.active && rule.kind.isCheck && rule.next <= now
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
