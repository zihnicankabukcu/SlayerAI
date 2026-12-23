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
    @State private var battery = 20
    @State private var requests = "100"
    @State private var daily = "50"
    @State private var tokens = "1000000"
    @State private var preview = ""
    private var threshold: Int? {
        if kind == .dailyRequests { return Int(daily) }
        if kind == .monthlyTokens { return Int(tokens) }
        if kind == .battery { return battery }
        if kind == .monthlyRequests { return Int(requests) }
        return nil
    }
    private var schedulerMessage: String {
        switch center.scheduling {
        case "NOT_REQUESTED": return "Henüz planlama isteği yok."
        case "NO_PENDING_CHECK": return "Bekleyen denetim yok."
        default: return center.scheduling.hasPrefix("REQUESTED") ? "Denetim iOS’a iletildi." : "Planlanamadı. " + center.scheduling
        }
    }
    @ViewBuilder private var checkSettings: some View {
        if kind == .battery {
            Stepper("Pil eşiği %\(battery)", value: $battery, in: 1...100)
        } else if kind == .dailyRequests {
            LabeledContent("Günlük yanıt eşiği") { TextField("1–10.000", text:$daily).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
        } else if kind == .monthlyTokens {
            LabeledContent("Token eşiği") { TextField("1–1 milyar",text:$tokens).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
        } else if kind == .monthlyRequests {
            HStack {
                Text("Yanıt eşiği")
                TextField("1–1.000.000", text: $requests).keyboardType(.numberPad).multilineTextAlignment(.trailing)
            }
        }
        Text(kind.hint).font(.footnote).foregroundStyle(.secondary)
        if kind.isCheck && kind != .selfCheck {
            Button {
                let rule = AutomationRule(title:"Önizleme",kind:kind,recurrence:.once,notify:.never,next:Date(),threshold:threshold)
                preview = center.read(rule).report
            } label: { Label("Planlamadan ölç",systemImage:"gauge.with.dots.needle.50percent") }
            .disabled([AutomationKind.battery,.monthlyRequests,.monthlyTokens,.dailyRequests].contains(kind) && !kind.validThreshold(threshold ?? 0))
            .onChange(of:threshold) { _,_ in preview = "" }
            if !preview.isEmpty { Text(preview).font(.callout).textSelection(.enabled) }
        }
    }
    var body: some View {
        List {
            Section("Yeni otomasyon") {
                TextField("Başlık", text: $title)
                Picker("Tür", selection: $kind) {
                    ForEach(AutomationKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .onChange(of: kind) { next in
                    preview = ""
                    if !next.allowedRepeats.contains(recurrence) { recurrence = .daily }
                }
                checkSettings
                DatePicker("İlk zaman", selection: $first, in: Date()...)
                Picker("Tekrar", selection: $recurrence) {
                    ForEach(kind.allowedRepeats, id: \.self) { Text($0.label).tag($0) }
                }
                if kind.isCheck {
                    Picker("Bildirim koşulu", selection: $notify) {
                        ForEach(AutomationNotify.allCases, id: \.self) { Text($0 == .failure && kind != .selfCheck ? "Uyarı veya hata" : $0.label).tag($0) }
                    }
                }
                Button("Otomasyonu oluştur") {
                    let rule = AutomationRule(title:title,kind:kind,recurrence:recurrence,notify:kind == .reminder ? .always : notify,next:first,threshold:threshold)
                    Task { feedback = await center.create(rule) }
                }.disabled(center.busy || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Text("Tekrar aralıkları sabittir. Saat dilimi değişirse yerel saat kayabilir.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Durum") {
                Text(schedulerMessage).font(.caption)
                Text("Denetimler koşulu yalnız çalıştıkları anda ölçer. iOS arka planda geciktirebilir. Koşul sürerse her ölçümde yeniden uyarı gelebilir. Planlar bu cihazda saklanır.").font(.footnote).foregroundStyle(.secondary)
                Button("Vadesi gelen denetimleri çalıştır") { Task { await center.serviceDue() } }.disabled(center.busy)
                if !feedback.isEmpty { Text(feedback).font(.footnote).textSelection(.enabled) }
                if !center.error.isEmpty { Text(center.error).foregroundStyle(.orange).font(.footnote) }
            }
            if center.rules.isEmpty { Text("Henüz otomasyon yok.").foregroundStyle(.secondary) }
            ForEach(center.rules) { rule in
                Section {
                    Text(rule.title).font(.headline)
                    Text("\(rule.summary) · \(rule.recurrence.label) · \(rule.active ? "Etkin kayıt" : "Etkin değil")").font(.caption)
                    Text(rule.kind == .reminder ? "İlk bildirim zamanı" : "Planlanan zaman").font(.caption)
                    Text(rule.next, style: .date) + Text(" · ") + Text(rule.next, style: .time)
                    if rule.kind == .reminder { Text(rule.registration + " · Teslimat izlenmez.").font(.caption) }
                    if let last = rule.runs.last {
                        Text(last.report).lineLimit(2).font(.callout).foregroundStyle(.secondary)
                    }
                    if rule.kind.isCheck {
                        DisclosureGroup("Çalışma geçmişi · \(rule.runs.count)") {
                            ForEach(Array(rule.runs.reversed())) { run in
                                DisclosureGroup {
                                    Text("Planlanan: " + run.scheduled.formatted())
                                    Text(run.report).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                                    Text("Bildirim: " + run.notification).font(.caption)
                                } label: {
                                    Label(run.status + " · " + run.actual.formatted(), systemImage:run.status == "PASS" ? "checkmark.circle" : "exclamationmark.circle")
                                }
                            }
                        }.disabled(rule.runs.isEmpty)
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
