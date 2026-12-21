import Foundation
import SwiftUI
import UIKit
import EventKit
import SlayerKit

@MainActor enum CalendarBridge {
    nonisolated static let key = "slayer.apple.calendar.bridge.v1"
    nonisolated static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }
    nonisolated static let definitions: [AITool] = [
        AITool(name: "apple_calendar_list", description: "Kullanıcı açıkça istediğinde Apple Takvim kayıtlarının başlık ve saatlerini oku. En çok 31 günlük aralık, ISO 8601 saat dilimi zorunlu. Ayrı izin gerekir.", schema: #"{"type":"object","properties":{"start":{"type":"string"},"end":{"type":"string"}},"required":["start","end"]}"#),
        AITool(name: "apple_calendar_create", description: "Açık kullanıcı isteği ve onayı ile varsayılan Apple Takvim'e bir etkinlik ekle. ISO 8601 saat dilimi zorunlu. Belirsiz sonuçta tekrar ekleme.", schema: #"{"type":"object","properties":{"title":{"type":"string"},"start":{"type":"string"},"end":{"type":"string"}},"required":["title","start","end"]}"#),
        AITool(name: "apple_reminder_list", description: "Kullanıcı açıkça istediğinde Apple Anımsatıcılar'daki tamamlanmamış kayıtların başlık ve zamanını oku. Ayrı izin gerekir.", schema: #"{"type":"object","properties":{}}"#),
        AITool(name: "apple_reminder_create", description: "Açık kullanıcı isteği ve onayı ile varsayılan Apple Anımsatıcılar listesine yeni kayıt ekle. due isteğe bağlı ISO 8601 saat dilimli tarih.", schema: #"{"type":"object","properties":{"title":{"type":"string"},"due":{"type":"string"}},"required":["title"]}"#)
    ]
    private static func date(_ raw: Any?) -> Date? {
        guard let value = raw as? String, value.range(of: "(Z|[+-][0-9]{2}:[0-9]{2})$", options: .regularExpression) != nil else { return nil }
        return ISO8601DateFormatter().date(from: value)
    }
    private static func format(_ d: Date?) -> String {
        guard let d else { return "tarih yok" }
        return ISO8601DateFormatter().string(from: d)
    }
    static func run(_ name: String, _ a: [String: Any]) async -> String {
        guard enabled, UIApplication.shared.applicationState == .active, !Task.isCancelled else { return "HATA: Entegrasyon kapalı, iptal edildi veya uygulama ön planda değil." }
        let store = EKEventStore()
        let event = name.hasPrefix("apple_calendar_")
        do {
            let ok: Bool
            if event { ok = try await store.requestFullAccessToEvents() } else { ok = try await store.requestFullAccessToReminders() }
            guard ok, enabled, !Task.isCancelled else { return "HATA: Apple erişim izni yok veya işlem iptal edildi." }
            switch name {
            case "apple_calendar_list":
                guard let from = date(a["start"]), let to = date(a["end"]), to > from, to.timeIntervalSince(from) <= 31 * 86400 else { return "HATA: Geçerli ve en çok 31 günlük tarih aralığı gerekli." }
                let rows = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil)).sorted { $0.startDate < $1.startDate }
                return "Bulunan \(rows.count) etkinlik, ilk 100; not/katılımcı/konum aktarılmaz:\n" + rows.prefix(100).map { "\($0.title ?? "") | \(format($0.startDate)) → \(format($0.endDate)) | tüm gün: \($0.isAllDay)" }.joined(separator: "\n")
            case "apple_calendar_create":
                guard let title = a["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 200, let from = date(a["start"]), let to = date(a["end"]), to > from, let calendar = store.defaultCalendarForNewEvents else { return "HATA: Başlık, geçerli başlangıç/bitiş ve varsayılan takvim gerekli." }
                let entry = EKEvent(eventStore: store)
                entry.title = title; entry.startDate = from; entry.endDate = to; entry.calendar = calendar
                try store.save(entry, span: .thisEvent, commit: true)
                guard let id = entry.eventIdentifier, store.event(withIdentifier: id) != nil else { return "HATA: Kaydetme çağrısı döndü fakat okuma ile doğrulanamadı. Tekrar ekleme; Takvim'i kontrol et." }
                return "Apple Takvim · kaydedildi ve cihazda bulundu. ID: \(id)"
            case "apple_reminder_list":
                let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
                let rows: [EKReminder]? = await withCheckedContinuation { continuation in
                    store.fetchReminders(matching: predicate) { reminders in continuation.resume(returning: reminders) }
                }
                guard let rows else { return "HATA: Anımsatıcı listesi okunamadı." }
                return "Tamamlanmamış \(rows.count) kayıt, ilk 100:\n" + rows.prefix(100).map { "\($0.title ?? "") | \(format($0.dueDateComponents?.date))" }.joined(separator: "\n")
            case "apple_reminder_create":
                guard let title = a["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 200, let calendar = store.defaultCalendarForNewReminders() else { return "HATA: Başlık ve varsayılan anımsatıcı listesi gerekli." }
                let entry = EKReminder(eventStore: store)
                entry.title = title; entry.calendar = calendar
                if a["due"] != nil {
                    guard let due = date(a["due"]) else { return "HATA: Geçerli saat dilimli due gerekli." }
                    var parts = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second], from: due)
                    parts.calendar = Calendar.current; parts.timeZone = TimeZone.current
                    entry.dueDateComponents = parts
                }
                try store.save(entry, commit: true)
                let id = entry.calendarItemIdentifier
                guard store.calendarItem(withIdentifier: id) != nil else { return "HATA: Kaydetme çağrısı döndü fakat doğrulanamadı. Tekrar ekleme; Anımsatıcılar'ı kontrol et." }
                return "Apple Anımsatıcılar · kaydedildi ve cihazda bulundu. ID: \(id)"
            default: return "HATA: Bilinmeyen takvim işlemi."
            }
        } catch { return "HATA: " + error.localizedDescription + " · yazma sonucu belirsizse tekrar etme; Apple uygulamasını kontrol et." }
    }
}

struct CalendarBridgeSettings: View {
    @AppStorage(CalendarBridge.key) private var enabled = false
    var body: some View {
        Form {
            Toggle("Sohbette Apple Takvim ve Anımsatıcılar araçları", isOn: $enabled)
            Text("Yalnız açık istekle, her çağrıda onay ve Apple sistem izniyle çalışır. Okunan başlıklar seçilen model sağlayıcısına iletilir. Yeni kayıt varsayılan listeye eklenir. Düzenleme, silme ve arka planda otomatik takip yok.").font(.caption).foregroundStyle(.secondary)
        }.navigationTitle("Apple uygulamaları")
    }
}
