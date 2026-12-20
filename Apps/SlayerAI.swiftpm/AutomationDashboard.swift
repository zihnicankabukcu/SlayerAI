import SwiftUI
import UIKit
import UserNotifications

final class AutomationAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(notification.request.content.userInfo["slayerAutomation"] as? Bool == true ? [.banner, .list, .sound] : [])
    }
}

struct AutomationDashboard: View {
    @ObservedObject private var center = AutomationCenter.shared
    @State private var title = ""
    @State private var kind = AutomationKind.selfCheck
    @State private var recurrence = AutomationRepeat.daily
    @State private var notify = AutomationNotify.failure
    @State private var first = Date().addingTimeInterval(3600)
    @State private var feedback = ""
    @State private var removing: UUID?
    var body: some View {
        List {
            Section("Yeni otomasyon") {
                TextField("Başlık", text: $title)
                Picker("Tür", selection: $kind) {
                    ForEach(AutomationKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                DatePicker("İlk zaman", selection: $first, in: Date()...)
                Picker("Tekrar", selection: $recurrence) {
                    ForEach(AutomationRepeat.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if kind == .selfCheck {
                    Picker("Bildirim koşulu", selection: $notify) {
                        ForEach(AutomationNotify.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                Button("Otomasyonu oluştur") {
                    let rule = AutomationRule(title:title,kind:kind,recurrence:recurrence,notify:kind == .reminder ? .always : notify,next:first)
                    Task { feedback = await center.create(rule) }
                }.disabled(center.busy || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Text("Hatırlatıcı metni kilit ekranında görünebilir. Tekrarlar UTC'ye bağlı sabit 24 saat/7 gündür; yaz saati veya seyahatle yerel görünüş değişebilir.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Durum") {
                Text(center.scheduling).font(.caption)
                Text("Denetimler iOS zaman tanıdığında veya uygulama açıkken çalışır; kesin arka plan saati garantisi yok. Cihaz yerelinde saklanır, iCloud ile diğer cihazlarda otomatik kopyalanmaz. Hatırlatıcı teslimatı doğrulanmaz.").font(.footnote).foregroundStyle(.secondary)
                Button("Vadesi gelen denetimleri çalıştır") { Task { await center.serviceDue() } }.disabled(center.busy)
                if !feedback.isEmpty { Text(feedback).font(.footnote).textSelection(.enabled) }
                if !center.error.isEmpty { Text(center.error).foregroundStyle(.orange).font(.footnote) }
            }
            if center.rules.isEmpty { Text("Henüz otomasyon yok.").foregroundStyle(.secondary) }
            ForEach(center.rules) { rule in
                Section {
                    Text(rule.title).font(.headline)
                    Text("\(rule.kind.label) · \(rule.recurrence.label) · \(rule.active ? "Etkin kayıt" : "Etkin değil")").font(.caption)
                    Text(rule.kind == .reminder ? "İlk bildirim zamanı" : "Planlanan zaman").font(.caption)
                    Text(rule.next, style: .date) + Text(" · ") + Text(rule.next, style: .time)
                    if rule.kind == .reminder { Text(rule.registration + " · Teslimat izlenmez.").font(.caption) }
                    ForEach(Array(rule.runs.reversed())) { run in
                        DisclosureGroup {
                            Text("Planlanan: " + run.scheduled.formatted())
                            Text(run.report).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                            Text("Bildirim: " + run.notification).font(.caption)
                        } label: {
                            Label(run.status + " · " + run.actual.formatted(), systemImage:run.status == "PASS" ? "checkmark.circle" : "exclamationmark.circle")
                        }
                    }
                    if rule.active {
                        Button("Otomasyonu durdur", role:.destructive) { feedback = center.cancel(rule.id) }.disabled(center.busy)
                    }
                    Button("Kaydı kaldır", role:.destructive) { removing = rule.id }.disabled(center.busy)
                }
            }
        }
        .navigationTitle("Otomasyonlar")
        .task { center.load() }
        .confirmationDialog("Otomasyon ve yerel çalışma geçmişi silinsin mi?", isPresented: Binding(get:{removing != nil},set:{if !$0 { removing = nil }}), titleVisibility:.visible) {
            Button("Sil",role:.destructive) {
                if let id = removing { feedback = center.cancel(id,remove:true) }; removing = nil
            }
            Button("Vazgeç",role:.cancel) { removing = nil }
        }
    }
}
