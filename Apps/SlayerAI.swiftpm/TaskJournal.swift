import Foundation
import SwiftUI
import SlayerKit

/// One active plan per conversation, never auto-executed on another device.
/// Journal contains model-reported progress, not a verification of work.
struct AgentPlan: Codable, Identifiable {
    struct Step: Codable, Identifiable {
        var id: Int
        var title: String
        var state = "pending"
        var note = ""
    }
    var id = UUID()
    var title: String
    var created = Date()
    var updated = Date()
    var state = "open"
    var steps: [Step]
}

enum TaskJournal {
    static let deepKey = "agent.deepMode"
    static let definitions = [
        AITool(name: "task_plan_read", description: "Bu konuşmanın kalıcı çok aşamalı görev planını ve geçmişini oku. Hiçbir görevi yürütmez.", schema: #"{"type":"object","properties":{}}"#),
        AITool(name: "task_plan_start", description: "Kullanıcının istediği çok aşamalı görev için 2–12 maddelik kalıcı plan aç. Aktif plan varsa üzerine yazmaz. Plan gerçek işlem/onay değildir.", schema: #"{"type":"object","properties":{"title":{"type":"string"},"steps":{"type":"array","items":{"type":"string"},"minItems":2,"maxItems":12}},"required":["title","steps"]}"#),
        AITool(name: "task_plan_update", description: "Mevcut planın bir adımına gerçek ilerleme veya engel yaz. Plan UUID ve adım ID gerekir. running gerçek çalışma başlangıcı, done yalnız yapılan iş için; blocked gerçek engel, pending yeniden açar. Tüm adımlar done olunca plan kapanır. İptal yalnız kullanıcı isterse.", schema: #"{"type":"object","properties":{"id":{"type":"string"},"step":{"type":"integer"},"state":{"type":"string","enum":["done","blocked","pending","running","cancelled"]},"note":{"type":"string"}},"required":["id","state","note"]}"#)
    ]
    private static func path(_ id: UUID) throws -> URL {
        guard WorkspaceStore.shared.error == nil else { throw WorkspaceError("Çalışma alanı bağlı değil.") }
        let root = WorkspaceStore.shared.root.resolvingSymlinksInPath()
        let dir = root.appendingPathComponent("Agents", isDirectory: true)
        guard dir.resolvingSymlinksInPath().path == dir.path else { throw WorkspaceError("Görev klasörü bağlantısı güvenli değil.") }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(id.uuidString + ".json")
        guard url.resolvingSymlinksInPath().path == url.path else { throw WorkspaceError("Görev dosyası bağlantısı güvenli değil.") }
        return url
    }
    private static func read(_ id: UUID) throws -> ([AgentPlan], Data?, URL) {
        let url = try path(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return ([], nil, url) }
        let data = try WorkspaceStore.read(url)
        guard data.count <= 2_000_000 else { throw WorkspaceError("Görev dosyası boyut sınırını aştı.") }
        return (try JSONDecoder().decode([AgentPlan].self, from: data), data, url)
    }
    static func plans(_ id: UUID) throws -> [AgentPlan] { try read(id).0 }
    private static func format(_ plans: [AgentPlan]) -> String {
        guard !plans.isEmpty else { return "Görev planı yok." }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let visible = Array(plans.suffix(3))
        guard let bytes = try? encoder.encode(visible), let s = String(data: bytes, encoding: .utf8) else { return "HATA: Plan kodlanamadı." }
        return "Son \(visible.count)/\(plans.count) plan. Durumlar modelin bildirdiği ilerlemedir; bağımsız doğrulama değildir. Plan kendi başına çalışmaz.\n" + s
    }
    static func run(_ name: String, _ args: [String: Any], id: UUID) -> String {
        do {
            var (plans, expected, url) = try read(id)
            if name == "task_plan_read" { return format(plans) }
            if name == "task_plan_start" {
                guard plans.last?.state != "open" else { return "HATA: Açık plan var. task_plan_read ile devam et." }
                guard plans.count < 100 else { return "HATA: Bu sohbetin 100 plan sınırı doldu. Yeni sohbet aç." }
                guard let title = args["title"] as? String, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 160,
                      let steps = args["steps"] as? [String], (2...12).contains(steps.count),
                      steps.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 300 }) else {
                    return "HATA: Başlık ve 2–12 kısa adım gerekli."
                }
                plans.append(AgentPlan(title: title, steps: steps.enumerated().map { AgentPlan.Step(id: $0.offset + 1, title: $0.element) }))
            } else if name == "task_plan_update" {
                guard let last = plans.indices.last, plans[last].state == "open",
                      let raw = args["id"] as? String, UUID(uuidString: raw) == plans[last].id,
                      let state = args["state"] as? String, let note = args["note"] as? String, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, note.count <= 800 else {
                    return "HATA: Açık plan UUID, durum ve kısa not gerekli."
                }
                if state == "cancelled" { plans[last].state = state }
                else {
                    guard ["done","blocked","pending","running"].contains(state), let step = args["step"] as? Int,
                          let i = plans[last].steps.firstIndex(where: { $0.id == step }) else { return "HATA: Geçersiz adım/durum." }
                    plans[last].steps[i].state = state
                    plans[last].steps[i].note = note
                    if plans[last].steps.allSatisfy({ $0.state == "done" }) { plans[last].state = "done" }
                }
                plans[last].updated = Date()
            } else { return "HATA: Bilinmeyen görev aracı." }
            guard !Task.isCancelled else { return "HATA: İptal edildi." }
            let data = try JSONEncoder().encode(plans)
            guard data.count <= 2_000_000 else { return "HATA: Görev dosyası sınırı doldu." }
            try WorkspaceStore.write(data, to: url, expected: expected, compare: true)
            return format(plans)
        } catch { return "HATA: Görev kaydı: \(error.localizedDescription)" }
    }
    static func context(_ id: UUID) -> String {
        do {
            let plans = try Self.plans(id)
            guard let last = plans.last, last.state == "open" else { return "" }
            return format([last])
        } catch { return "Görev kaydı okunamadı: \(error.localizedDescription)" }
    }
}

struct AgentDashboard: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var app: AppState
    @AppStorage(TaskJournal.deepKey) private var deep = false
    @AppStorage(ExpertEngine.enabledKey) private var expertsEnabled = true
    @State private var expertEntries: [ExpertEntry] = []
    @State private var entries: [Entry] = []
    @State private var errors: [String] = []
    @State private var receipts: [ReceiptEntry] = []
    @State private var selectedReceipt: ReceiptEntry?
    @State private var confirming = false
    struct ExpertEntry: Identifiable {
        let title: String
        let record: ExpertCore.Record
        var id: UUID { record.id }
    }
    struct ReceiptEntry: Identifiable {
        let chatID: UUID
        let chatTitle: String
        let receipt: AgentReceipt
        var id: UUID { receipt.id }
    }
    struct Entry: Identifiable {
        let chatID: UUID
        let chatTitle: String
        let plan: AgentPlan
        var id: UUID { plan.id }
    }
    var body: some View {
        List {
            Section {
                Toggle("Derin görev modu (32 model adımı)", isOn: $deep)
                Text("Normal mod 16 adım. Derin mod daha fazla API maliyeti ve süre oluşturabilir. Plan cihaz askıya alındığında kendi başına devam etmez. Aynı sohbette 'devam et' diyerek sürdür.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Uzman ajan motoru") {
                Toggle("Uzman ajanları kullan", isOn: $expertsEnabled)
                Text("Ayrı model çağrıları · normal 3 / derin 6 danışma. Derin modda paralel denetim iki çağrı kullanır. Ek API maliyeti oluşur. Uzmanların araç, bellek yazma veya dış işlem yetkisi yoktur.").font(.footnote).foregroundStyle(.secondary)
                ForEach(ExpertCore.Role.allCases) { role in
                    Label(role.title, systemImage: "person.crop.circle").font(.subheadline)
                }
            }
            if !expertEntries.isEmpty {
                Section("Son uzman çağrıları") {
                    ForEach(expertEntries) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.record.role.title).font(.subheadline)
                            Text(entry.title + " · " + entry.record.state.rawValue.uppercased()).font(.caption)
                            Text(entry.record.provider + "/" + entry.record.model).font(.caption2).foregroundStyle(.secondary)
                            Text(entry.record.started, style: .date).font(.caption2)
                            if entry.record.state == .started {
                                Text("Tamamlanma bilinmiyor; otomatik yeniden çalışmaz.").font(.caption2).foregroundStyle(.orange)
                            } else if entry.record.state == .returned {
                                Text("Model yanıtı alındı; doğrulama değildir.").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if entries.isEmpty { Text("Henüz kayıtlı görev planı yok.").foregroundStyle(.secondary) }
            ForEach(entries) { entry in
                Section {
                    Text(entry.chatTitle).font(.caption).foregroundStyle(.secondary)
                    Text(entry.plan.title).font(.headline)
                    Text(entry.plan.state == "open" ? "Açık" : entry.plan.state == "done" ? "Tamamlandı (bildirilen)" : "İptal").font(.caption)
                    ForEach(entry.plan.steps) { step in
                        VStack(alignment: .leading) {
                            Label(step.title, systemImage: step.state == "done" ? "checkmark.circle" : step.state == "blocked" ? "exclamationmark.circle" : step.state == "running" ? "hourglass" : "circle")
                            if !step.note.isEmpty { Text(step.note).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    Button("Sohbete git") { app.route = .chat(entry.chatID); app.settingsOpen = false }
                    if entry.plan.state == "open" {
                        Button("Göreve devam et") {
                            app.route = .chat(entry.chatID)
                            app.settingsOpen = false
                            library.runner(for: entry.chatID).send("Açık görev planını ve işlem günlüğünü kontrol et; tamamlanmamış adımdan devam et. Belirsiz dış işlemleri tekrarlama.", attachments: [])
                        }.disabled(library.runner(for: entry.chatID).busy)
                    }
                }
            }
            if !receipts.isEmpty {
                Section("Kalıcı araç işlem günlüğü") {
                    Text("Son çağrılar ve tüm çözümlenmemiş değişiklikler. Sonuç alındı, dış işlem doğrulandı anlamına gelmez.").font(.caption)
                    ForEach(receipts) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.receipt.tool).font(.subheadline)
                            Text(entry.chatTitle + " · " + entry.receipt.state).font(.caption)
                            Text(entry.receipt.started, style: .date).font(.caption2)
                            Text(entry.receipt.started, style: .time).font(.caption2)
                            if entry.receipt.unresolved {
                                Button("Hedefi kontrol ettim · kilidi kaldır") {
                                    selectedReceipt = entry
                                    confirming = true
                                }.disabled(library.isBusy)
                            } else if entry.receipt.acknowledged != nil {
                                Text("Kullanıcı tarafından incelendi").font(.caption2)
                            }
                        }
                    }
                }
            }
            ForEach(errors, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) }
        }
        .navigationTitle("Görev merkezi")
        .confirmationDialog("İşlemi manuel olarak inceledin mi?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Kilidi kaldır (işlemi tekrar etmez)") {
                if let entry = selectedReceipt, !library.isBusy {
                    do { try AgentReceipts.acknowledge(entry.chatID, receipt: entry.id); refresh() }
                    catch { errors.append(error.localizedDescription) }
                }
                selectedReceipt = nil
            }
            Button("Vazgeç", role: .cancel) { selectedReceipt = nil }
        } message: {
            Text("Gerçek hedefte işlemin durumunu kontrol etmeden kilidi kaldırma. Bu onay işlemin başarılı olduğunu kaydetmez ve yeniden yürütmez.")
        }
        .task { refresh() }
        .refreshable { refresh() }
    }
    private func refresh() {
        var found: [Entry] = []
        var failures: [String] = []
        var logs: [ReceiptEntry] = []
        var expertLogs: [ExpertEntry] = []
        for chat in library.conversations {
            do { expertLogs += try ExpertEngine.records(chat.id).suffix(10).map { ExpertEntry(title: chat.title, record: $0) } }
            catch { failures.append("\(chat.title) / uzman günlüğü: \(error.localizedDescription)") }
            do {
                found += try TaskJournal.plans(chat.id).map { Entry(chatID: chat.id, chatTitle: chat.title, plan: $0) }
            } catch { failures.append("\(chat.title): \(error.localizedDescription)") }
            do {
                let all = try AgentReceipts.entries(chat.id)
                logs += all.filter { receipt in receipt.unresolved || all.suffix(10).contains(where: { $0.id == receipt.id }) }.suffix(250).map { ReceiptEntry(chatID: chat.id, chatTitle: chat.title, receipt: $0) }
            } catch { failures.append("\(chat.title) / araç günlüğü: \(error.localizedDescription)") }
        }
        entries = found.sorted { $0.plan.updated > $1.plan.updated }
        expertEntries = Array(expertLogs.sorted { $0.record.started > $1.record.started }.prefix(100))
        receipts = logs.sorted { $0.receipt.started > $1.receipt.started }
        errors = failures
    }
}
