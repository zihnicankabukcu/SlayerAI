import Foundation
import SwiftUI
import UIKit
import BackgroundTasks
import UserNotifications
import SlayerKit

/// Scheduling and run ledger are deliberately device-local: two iCloud devices must not execute the same job.
/// No model calls, network activity, HealthKit, or arbitrary unattended tools.
@MainActor final class AutomationCenter: ObservableObject {
    static let shared = AutomationCenter()
    nonisolated static let identifier = (Bundle.main.bundleIdentifier ?? "") + ".automation.refresh"
    @Published private(set) var rules: [AutomationRule] = []
    @Published private(set) var error = ""
    @Published private(set) var scheduling = "NOT_REQUESTED"
    @Published private(set) var busy = false
    private var loaded = false
    private var usable = false
    private let notifications = UNUserNotificationCenter.current()
    private var file: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SLAYER-Automations.json") }
    private init() {}
    func load() {
        guard !loaded else { return }
        loaded = true
        do {
            let path = file
            if FileManager.default.fileExists(atPath: path.path) {
                let data = try Data(contentsOf: path)
                guard data.count < 3_000_000 else { throw CocoaError(.fileReadCorruptFile) }
                rules = try JSONDecoder().decode([AutomationRule].self, from: data)
            }
            usable = true
        } catch { self.error = "Otomasyon kaydı okunamadı; üzerine yazılmayacak: " + error.localizedDescription }
    }
    @discardableResult private func persist(_ updated: [AutomationRule]) -> Bool {
        guard usable else { error = "Otomasyon kaydı kullanılamıyor."; return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let bytes = try JSONEncoder().encode(updated)
            guard bytes.count < 3_000_000 else { throw CocoaError(.fileWriteOutOfSpace) }
            try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            rules = updated
            return true
        } catch { self.error = "Otomasyon kaydı yazılamadı: " + error.localizedDescription; return false }
    }
    private func mutate(_ id: UUID, _ change: (inout AutomationRule) -> Void) -> Bool {
        var copy = rules
        guard let i = copy.firstIndex(where: { $0.id == id }) else { return false }
        change(&copy[i])
        return persist(copy)
    }
    func scheduleRefresh() {
        load()
        guard usable else { return }
        let scheduler = BGTaskScheduler.shared
        scheduler.cancel(taskRequestWithIdentifier: Self.identifier)
        guard let date = rules.filter({ $0.kind.isCheck && $0.active }).map(\.next).min() else {
            scheduling = "NO_PENDING_CHECK"; return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.identifier)
        request.earliestBeginDate = max(date, Date().addingTimeInterval(60))
        do { try scheduler.submit(request); scheduling = "REQUESTED · iOS başlangıcı garanti değil" }
        catch { scheduling = "NOT_SCHEDULED · " + error.localizedDescription }
    }
    private func authorized() async -> Bool {
        let settings = await notifications.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined:
            return (try? await notifications.requestAuthorization(options: [.alert, .sound])) == true
        default: return false
        }
    }
    func create(_ rule: AutomationRule) async -> String {
        load()
        guard usable, !busy, !Task.isCancelled else { return "HATA: Otomasyon kaydı meşgul veya kullanılamıyor." }
        guard rules.count < 50 else { return "HATA: Bu cihazda en çok 50 kayıt. Eski kayıtları ekrandan kaldır." }
        if let problem = AutomationClock.validate(rule, now: Date()) { return "HATA: " + problem }
        busy = true; defer { busy = false }
        if rule.notify != .never, !(await authorized()) { return "HATA: Bildirim izni verilmedi. Sistem ayarlarından aç veya denetimi bildirimsiz planla." }
        guard !Task.isCancelled else { return "HATA: İptal edildi." }
        if let problem = AutomationClock.validate(rule, now: Date()) { return "HATA: " + problem }
        var item = rule
        if item.kind == .reminder { item.registration = "UNVERIFIED" }
        guard persist(rules + [item]) else { return "HATA: " + error }
        if item.kind == .reminder {
            let content = UNMutableNotificationContent()
            content.title = "SLAYER AI · Hatırlatıcı"
            content.body = item.title
            content.sound = .default
            content.userInfo = ["slayerAutomation": true]
            var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            let fields: Set<Calendar.Component> = item.recurrence == .once ? [.year,.month,.day,.hour,.minute,.second] : item.recurrence == .daily ? [.hour,.minute,.second] : [.weekday,.hour,.minute,.second]
            var parts = calendar.dateComponents(fields, from: item.next)
            parts.calendar = calendar; parts.timeZone = calendar.timeZone
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: item.recurrence != .once)
            do {
                try await notifications.add(UNNotificationRequest(identifier: item.id.uuidString, content: content, trigger: trigger))
                guard mutate(item.id, { $0.registration = "OS_REGISTERED" }) else {
                    return "HATA: Bildirim kaydı sisteme iletildi ama yerel doğrulama yazılamadı; tekrar oluşturma. ID: " + item.id.uuidString
                }
                return "OS_REGISTERED · Hatırlatıcı iOS'a kaydedildi; teslimat doğrulanmış değil. ID: " + item.id.uuidString
            } catch {
                _ = mutate(item.id, { $0.registration = "REGISTRATION_FAILED"; $0.active = false })
                return "HATA: Hatırlatıcı sistem kaydı başarısız. ID: " + item.id.uuidString + " · " + error.localizedDescription
            }
        }
        scheduleRefresh()
        return "SCHEDULED · Denetim kaydedildi. ID: " + item.id.uuidString + " · " + scheduling
    }
    func read(_ rule: AutomationRule) -> AutomationReading {
        switch rule.kind {
        case .selfCheck:
            let checks = SelfCheck.run()
            let passed = !checks.isEmpty && checks.allSatisfy(\.passed)
            return AutomationReading(status: passed ? "PASS" : "FAIL", report: SelfCheck.report(checks))
        case .battery:
            let device = UIDevice.current
            let wasMonitoring = device.isBatteryMonitoringEnabled
            if !wasMonitoring { device.isBatteryMonitoringEnabled = true }
            defer { if !wasMonitoring { device.isBatteryMonitoringEnabled = false } }
            let level = device.batteryLevel
            return .evaluate(rule, value: (0...1).contains(level) ? Int((level * 100).rounded()) : nil)
        case .dailyRequests:
            let count = AssistantAI.engine.usageEvents.filter { Calendar.current.isDateInToday($0.date) }.count
            return .evaluate(rule,value:count)
        case .monthlyTokens:
            let usage = AssistantAI.engine.usage
            let total = usage.input.addingReportingOverflow(usage.output)
            guard !total.overflow else { return .evaluate(rule,value:nil) }
            return .evaluate(rule,value:usage.month == AIUsage.currentMonth ? total.partialValue : 0)
        case .lowPower:
            return .evaluate(rule,value:ProcessInfo.processInfo.isLowPowerModeEnabled ? 1 : 0)
        case .monthlyRequests:
            let usage = AssistantAI.engine.usage
            return .evaluate(rule, value: usage.month == AIUsage.currentMonth ? usage.requests : 0)
        case .thermal: return .evaluate(rule, value: ProcessInfo.processInfo.thermalState.rawValue)
        case .reminder: return .evaluate(rule, value: nil)
        }
    }

    /// Foreground or a real OS background grant. Collapse missed intervals into a single actual run.
    func serviceDue() async {
        load()
        guard usable, !busy, !Task.isCancelled else { return }
        busy = true; defer { busy = false }
        let now = Date()
        let due = rules.filter { AutomationClock.eligible($0, now: now) }
        for rule in due.prefix(10) {
            guard !Task.isCancelled else { break }
            let reading = read(rule)
            let run = AutomationRun(scheduled: rule.next, actual: Date(), status: reading.status, report: reading.report)
            guard mutate(rule.id, { AutomationClock.finalize(&$0, run: run) }) else { break }
            if AutomationClock.shouldNotify(rule.notify, passed: reading.passed) && !Task.isCancelled {
                let content = UNMutableNotificationContent()
                content.title = "SLAYER AI · " + rule.kind.label
                switch reading.status {
                case "PASS": content.body = "Denetim geçti."
                case "WARN": content.body = "Uyarı eşiğine ulaşıldı. Ayrıntılar uygulamada."
                case "UNKNOWN": content.body = "Ölçüm alınamadı."
                default: content.body = "Denetim hata bildirdi. Ayrıntılar uygulamada."
                }
                content.sound = .default
                content.userInfo = ["slayerAutomation": true]
                let settings = await notifications.notificationSettings()
                var result = "NOT_AUTHORIZED"
                if [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) {
                    do {
                        try await notifications.add(UNNotificationRequest(identifier: run.id.uuidString, content: content, trigger: nil))
                        result = "OS_REGISTERED"
                    } catch { result = "REGISTRATION_FAILED" }
                }
                _ = mutate(rule.id, { item in
                    if let i = item.runs.firstIndex(where: { $0.id == run.id }) { item.runs[i].notification = result }
                })
            }
        }
        if !due.isEmpty { scheduleRefresh() }
    }
    func cancel(_ id: UUID, owner: UUID? = nil, scoped: Bool = false, remove: Bool = false) -> String {
        load()
        guard usable, !busy, let item = rules.first(where: { $0.id == id }), !scoped || item.owner == owner else { return "HATA: Otomasyon bulunamadı veya meşgul." }
        // Remove system request first; cancellation is not evidence of past delivery.
        let notificationIDs = [id.uuidString] + item.runs.map { $0.id.uuidString }
        notifications.removePendingNotificationRequests(withIdentifiers: notificationIDs)
        notifications.removeDeliveredNotifications(withIdentifiers: notificationIDs)
        if remove {
            guard persist(rules.filter { $0.id != id }) else { return "HATA: " + error }
        } else {
            guard mutate(id, { $0.active = false; $0.registration = "CANCELLED" }) else { return "HATA: " + error }
        }
        scheduleRefresh()
        return "CANCELLED · " + id.uuidString
    }
    func list(owner: UUID?) -> String {
        load()
        guard usable else { return "HATA: " + error }
        let scoped = rules.filter { $0.owner == owner }
        let formatter = ISO8601DateFormatter()
        return "Bu cihaz / bu sohbet. Hatırlatıcı teslimatı izlenmez; test sonuçları gerçek yerel çalıştırmadır.\n" + (scoped.isEmpty ? "Kayıt yok." : scoped.map { r in
            "\(r.id) · \(r.title) · \(r.summary) · \(r.recurrence.label) · \(r.active ? "ACTIVE" : "INACTIVE") · İlk/sonraki: \(formatter.string(from:r.next)) · \(r.registration) · Son denetim: \(r.runs.last.map { $0.status + " / " + formatter.string(from:$0.actual) } ?? "NOT_RUN")"
        }.joined(separator:"\n"))
    }
    nonisolated static let definitions: [AITool] = [
        AITool(name:"automation_list", description:"Bu cihazda yalnız mevcut sohbetin otomasyonlarını ve son gerçek sonuçlarını listele.", schema:#"{"type":"object","properties":{}}"#),
        AITool(name:"automation_create", description:"Kullanıcının açık istediği yerel hatırlatıcı veya denetim planı oluştur. start ISO8601 ve açık saat dilimi (Z veya +03:00). reminder için always ve once/daily/weekly gerekir. Denetimler iOS izin verdiğinde çalışır. battery için threshold %1–100 (≤), monthlyRequests için yerel aylık tüm sağlayıcıların toplam API yanıt sayısı 1–1000000 (≥) zorunlu. dailyRequests için gün içi kayıtlı yanıt eşiği 1–10000, monthlyTokens için ay içi giriş ve çıkış token eşiği 1–1000000000 gerekir. lowPower düşük güç modu, thermal ciddi/kritik ısınma, selfCheck sistem testi. Diğer türlerde threshold ekleme. failure uyarı veya hatada bildirir. Onay gerekir; genel AI görevleri, ağ veya HealthKit çalıştırmaz.", schema:#"{"type":"object","properties":{"title":{"type":"string","maxLength":160},"kind":{"type":"string","enum":["reminder","selfCheck","thermal","battery","monthlyRequests","dailyRequests","monthlyTokens","lowPower"]},"threshold":{"type":"integer","minimum":1,"maximum":1000000000},"start":{"type":"string"},"repeat":{"type":"string","enum":["once","hourly","sixHourly","daily","weekly"]},"notify":{"type":"string","enum":["always","failure","never"]}},"required":["title","kind","start","repeat","notify"]}"#),
        AITool(name:"automation_report", description:"Bu sohbetteki otomasyonun son gerçek yerel denetim raporunu UUID ile oku.", schema:#"{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}"#),
        AITool(name:"automation_cancel", description:"Bu sohbetteki otomasyonu UUID ile durdur; yalnız kullanıcı açıkça istediğinde. Geçmişi korur.", schema:#"{"type":"object","properties":{"id":{"type":"string"}},"required":["id"]}"#)
    ]
    func tool(_ name: String, _ args: [String: Any], owner: UUID) async -> String {
        switch name {
        case "automation_list": return list(owner: owner)
        case "automation_report":
            load()
            guard let id = UUID(uuidString: args["id"] as? String ?? ""), let rule = rules.first(where: { $0.id == id && $0.owner == owner }) else { return "HATA: Otomasyon bulunamadı." }
            guard let last = rule.runs.last else { return "NOT_RUN · Gerçek denetim yok; hatırlatıcı teslimatı izlenmez." }
            return last.status + " · " + ISO8601DateFormatter().string(from:last.actual) + "\n" + last.report + "\nBildirim: " + last.notification
        case "automation_cancel":
            guard let id = UUID(uuidString: args["id"] as? String ?? "") else { return "HATA: UUID gerekli." }
            return cancel(id, owner: owner, scoped: true)
        case "automation_create":
            guard let title = args["title"] as? String, let kind = AutomationKind(rawValue:args["kind"] as? String ?? ""),
                  let recurrence = AutomationRepeat(rawValue:args["repeat"] as? String ?? ""), let notify = AutomationNotify(rawValue:args["notify"] as? String ?? ""),
                  let first = AutomationClock.parse(args["start"] as? String ?? "") else { return "HATA: Geçerli başlık/tür/tarih (saat dilimli ISO8601)/tekrar/bildirim gerekli." }
            return await create(AutomationRule(owner:owner,title:title,kind:kind,recurrence:recurrence,notify:notify,next:first,threshold:args["threshold"] as? Int))
        default: return "HATA: Bilinmeyen otomasyon aracı."
        }
    }
}
