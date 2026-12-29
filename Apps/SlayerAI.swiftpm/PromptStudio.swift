import SwiftUI
import SlayerKit

struct PromptStudio: View {
    @ObservedObject var runner: ChatRunner
    let chatID: UUID
    @ObservedObject private var ai = AssistantAI.engine
    @Environment(\.dismiss) private var dismiss
    @State private var draft = StudioDraft()
    @State private var originalChatText = ""
    @State private var baseline = StudioDraft()
    @State private var active: PromptShelf.Item?
    @State private var items = [PromptShelf.Item]()
    @State private var search = ""
    @State private var tab = 0
    @State private var status = ""
    @State private var result = ""
    @State private var action = PromptAction.write
    @State private var pending = false
    @State private var confirmDiscard = false
    @State private var replacement: (() -> Void)?
    @State private var busy = false
    @State private var job: Task<Void,Never>?
    @State private var token = UUID()
    @State private var initialized = false
    @State private var previous: String?
    private var dirty: Bool { draft != baseline }
    private var locked: Bool { busy || job != nil }
    private var changed: Bool { dirty || !result.isEmpty }
    private var disclosure: String {
        let fields = action == .ask ? "Amaç ve metin" : "Amaç, metin, sorular ve yanıtlar"
        let destination = "\(ai.provider.title) · \(ai.model)"
        return "\(fields) \(destination) modeline gönderilecek. Bir API isteği ücret doğurabilir. Sohbet geçmişi ve dosyalar eklenmez."
    }
    var body: some View {
        List {
            Picker("Bölüm",selection:$tab) {
                Text("Düzenle").tag(0)
                Text("Kütüphane").tag(1)
                Text("Sürümler").tag(2)
            }.pickerStyle(.segmented).disabled(locked)
            if !status.isEmpty { Text(status).font(.callout).textSelection(.enabled) }
            if job != nil {
                ProgressView(action.rawValue)
                Button("Beklemeyi durdur",role:.destructive) { stop() }
            }
            Group {
                if tab == 0 { editor }
                else if tab == 1 { shelf }
                else { versions }
            }.disabled(locked)
        }
        .navigationTitle("Prompt Studio").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.cancellationAction) {
                Button("Kapat") { replace { dismiss() } }.disabled(locked)
            }
            ToolbarItem(placement:.confirmationAction) {
                Button("Kaydet") { save(copy:false) }.disabled(locked || !(draft.hasText || draft.hasGoal) || (active != nil && !dirty))
            }
        }
        .interactiveDismissDisabled(locked || changed)
        .onAppear {
            if !initialized {
                initialized = true
                originalChatText = runner.draftText
                draft.text = runner.draftText
                baseline = draft
            }
        }
        .onChange(of:tab) { _, value in if value == 1 { refresh() } }
        .confirmationDialog("Kaydedilmemiş düzenlemeler ve öneriler kapatılsın mı?",isPresented:$confirmDiscard,titleVisibility:.visible) {
            Button("Değişikliklerden vazgeç",role:.destructive) { replacement?(); replacement = nil }
            Button("Vazgeç",role:.cancel) { replacement = nil }
        }
        .alert(action.rawValue,isPresented:$pending) {
            Button("Gönder") { run() }
            Button("Vazgeç",role:.cancel) {}
        } message: {
            Text(verbatim: disclosure)
        }
    }

    @ViewBuilder private var editor: some View {
        Section {
            TextField("Başlık",text:$draft.title)
            Picker("Hedef",selection:$draft.target) {
                ForEach(PromptTarget.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }
            TextField("Ne elde etmek istiyorsun?",text:$draft.goal,axis:.vertical).lineLimit(2...8)
            if !draft.questions.isEmpty {
                Text(draft.questions).textSelection(.enabled)
                TextField("Yanıtların ve ek koşullar",text:$draft.answers,axis:.vertical).lineLimit(2...10)
                Button("Soruları ve yanıtları temizle") { draft.questions = ""; draft.answers = "" }
            }
        } header: { Label("Tasarım",systemImage:"wand.and.stars") }
        footer: { Text("Hedef, promptun biçimini belirler. Editör modeli " + ai.provider.title + " · " + ai.model) }
        Section {
            TextEditor(text:$draft.text).frame(minHeight:180).font(.body.monospaced())
            if let previous {
                Button("Önceki metne dön") { draft.text = previous; self.previous = nil }
            }
            HStack {
                Button("Kopyala") { UIPasteboard.general.string = draft.text; status = "Kopyalandı." }
                Spacer()
                ShareLink(item:draft.text)
            }.buttonStyle(.borderless).disabled(!draft.hasText)
        } header: { Text("Prompt · \(draft.text.count) karakter") }
        Section {
            ForEach(PromptAction.allCases,id:\.self) { mode in
                Button(mode.rawValue) { action = mode; pending = true }
                    .disabled(!ai.isReady || draft.request(mode) == nil || !result.isEmpty)
            }
            if !ai.isReady { Text(ai.readinessHint).foregroundStyle(.orange) }
            if (draft.hasGoal || draft.hasText) && draft.request(.write) == nil { Text("Girdi 96.000 UTF-8 baytını aşıyor. Bölümlere ayır.").foregroundStyle(.orange) }
        } footer: { Text("Denetim ve optimizasyon için prompt metni gerekir. Sonucu incelemeden asıl metin değişmez.") }
        if !result.isEmpty {
            Section {
                Text(result).textSelection(.enabled)
                if action.producesText {
                    Text("\(draft.text.count) → \(result.count) karakter").font(.caption)
                    Button("Öneriyi uygula") { previous = draft.text; draft.text = result; result = "" }
                }
                Button("Öneriyi kapat") { result = "" }
            } header: { Text(action.rawValue) }
            footer: { Text("Uzun yanıtlar kesilebilir. Sayıları ve koşulları kontrol et. Karakter sayısı token sayısı değildir.") }
        }
        Section {
            NavigationLink {
                ModelComparison(runner:runner,chatID:chatID,initialQuestion:draft.text)
            } label: { Label("İki modelde dene",systemImage:"rectangle.split.2x1") }
            .disabled(!ComparisonCore.validQuestion(draft.text))
            if draft.text.utf8.count > 24000 { Text("Karşılaştırma sınırı 24.000 UTF-8 baytı.").font(.caption) }
            Button("Sohbet taslağına aktar") {
                if (runner.draftText == originalChatText && active == nil) || runner.draftText.isEmpty { runner.draftText = draft.text; originalChatText = draft.text }
                else if runner.draftText != draft.text && !runner.draftText.hasSuffix("\n\n" + draft.text) { runner.draftText += "\n\n" + draft.text }
                status = "Taslağa aktarıldı. Mesaj gönderilmedi."
            }.disabled(!draft.hasText || runner.busy || runner.editingID != nil)
            if active != nil { Button("Yeni kopya kaydet") { save(copy:true) } }
            Button("Yeni prompt") { replace { open(nil,StudioDraft()) } }
        } footer: { Text(storage) }
    }

    private var storage: String {
        if let error = WorkspaceStore.shared.error { return error }
        return WorkspaceStore.shared.cloud ? "Seçili çalışma klasörü · Prompts. iCloud Drive eşzamanlaması cihazlara bağlıdır." : "Bu cihazda · Prompts. Eşzamanlama için Ayarlar’dan iCloud Drive çalışma klasörünü seç."
    }
    @ViewBuilder private var shelf: some View {
        Section {
            TextField("Başlık, hedef veya metin ara",text:$search)
            Button("Yenile") { refresh() }
            ForEach(items.filter { $0.book.matches(search) }) { item in
                Button { replace { open(item,item.book.latest) } } label: {
                    VStack(alignment:.leading,spacing:5) {
                        Text(item.book.latest.label).lineLimit(2)
                        Text("\(item.book.latest.target.rawValue) · \(item.book.versions.count) sürüm").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if items.isEmpty { Text("Henüz kayıt görünmüyor.").foregroundStyle(.secondary) }
        } footer: { Text(storage) }
    }
    @ViewBuilder private var versions: some View {
        if let active {
            Section(active.book.latest.label) {
                ForEach(Array(active.book.versions.reversed())) { revision in
                    DisclosureGroup(revision.date.formatted(date:.abbreviated,time:.standard)) {
                        Text(revision.draft.target.rawValue).font(.caption)
                        Text(revision.draft.goal)
                        Text(revision.draft.text).textSelection(.enabled)
                        Button("Düzenleyicide aç") { replace { open(active,revision.draft) } }
                    }
                }
            }
            Text("Eski bir sürümü açıp kaydettiğinde yeni bir sürüm eklenir.").font(.caption)
        } else { Text("Önce bir prompt kaydet veya kütüphaneden aç.") }
    }
    private func replace(_ block:@escaping () -> Void) {
        if changed { replacement = block; confirmDiscard = true } else { block() }
    }
    private func open(_ item:PromptShelf.Item?,_ value:StudioDraft) {
        active = item; baseline = item?.book.latest ?? value; draft = value
        result = ""; previous = nil; status = ""; tab = 0
    }
    private func refresh() {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let (all,count) = try await PromptShelf.shared.list()
                items = all
                status = count == 0 ? "" : "\(count) kayıt henüz okunamadı. İndirme tamamlanınca yenile."
            } catch { status = error.localizedDescription }
        }
    }
    private func save(copy:Bool) {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let saved = try await PromptShelf.shared.save(draft,over:copy ? nil : active)
                active = saved; baseline = draft
                items.removeAll { $0.id == saved.id }; items.insert(saved,at:0)
                status = "Kaydedildi · Sürüm \(saved.book.versions.count)"
            } catch { status = error.localizedDescription }
        }
    }
    private func stop() {
        token = UUID(); job?.cancel(); job = nil; status = "Bekleme durdu. Başlamış istek ücretlendirilebilir."
    }
    private func run() {
        guard !locked, let request = draft.request(action) else { return }
        status = ""
        let id = UUID(), provider = ai.provider, model = ai.model
        token = id
        job = Task { @MainActor in
            defer { if token == id { job = nil } }
            do {
                let scope = AIUsageScope(chatID:chatID,projectID:nil,messageID:nil)
                let reply = try await AIUsageScope.$current.withValue(scope) {
                    try await ai.independentReply(provider:provider,model:model,system:request.system,prompt:request.input)
                }
                guard token == id, !Task.isCancelled else { return }
                if action == .ask { draft.questions = reply }
                else { result = reply }
                status = action == .ask ? "Sorular tasarım bölümünde." : "Öneri hazır."
            } catch { if token == id { status = error.localizedDescription } }
        }
    }
}
