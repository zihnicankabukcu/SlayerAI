import SwiftUI
import UniformTypeIdentifiers
import SlayerKit

enum AssistantTheme {
    static let background = Color(red: 0.035, green: 0.040, blue: 0.050)
    static let surface = Color(red: 0.075, green: 0.082, blue: 0.098)
    static let userBubble = Color(red: 0.14, green: 0.175, blue: 0.225)
    static let accent = Color(red: 0.52, green: 0.81, blue: 0.98)
    static let dim = Color(red: 0.65, green: 0.69, blue: 0.74)
    static let panel = Color(red: 0.095, green: 0.112, blue: 0.139)
    static let field = Color(red: 0.13, green: 0.15, blue: 0.18)
}

enum Route: Hashable {
    case chat(UUID)
    case project(UUID)
}

@MainActor final class AppState: ObservableObject {
    @Published var route: Route?
    @Published var settingsOpen = false
    @Published var chatCreationError: String?

    func openNewChat(in projectID: UUID?, library: Library) {
        guard let id = library.newConversation(in: projectID) else {
            chatCreationError = library.loadError.isEmpty ? "Sohbet kaydedilemedi." : library.loadError
            return
        }
        route = .chat(id)
    }
}

@main
struct AssistantApp: App {
    @UIApplicationDelegateAdaptor(AutomationAppDelegate.self) private var automationDelegate
    @StateObject private var library = Library()
    @StateObject private var app = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(app)
                .tint(AssistantTheme.accent)
                .preferredColorScheme(.dark)
        }
        .backgroundTask(.appRefresh(AutomationCenter.identifier)) {
            await AutomationCenter.shared.serviceDue()
            await AutomationCenter.shared.scheduleRefresh()
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var app: AppState
    @ObservedObject private var ai = AssistantAI.engine
    @ObservedObject private var approvals = ApprovalCenter.shared
    @ObservedObject private var folderConnect = FolderConnectCenter.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var columns: NavigationSplitViewVisibility = .automatic

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 240, ideal: 276, max: 350)
        } detail: {
            detail
        }
        .sheet(isPresented: $app.settingsOpen) { SettingsSheet() }
        .alert("Yeni sohbet açılamadı", isPresented: Binding(
            get: { app.chatCreationError != nil }, set: { if !$0 { app.chatCreationError = nil } }
        )) {
            Button("Çalışma alanı ayarları") { app.chatCreationError = nil; app.settingsOpen = true }
            Button("Tamam", role: .cancel) { app.chatCreationError = nil }
        } message: {
            Text(app.chatCreationError ?? "")
        }
        .background(
            Color.clear.sheet(item: Binding(get: { approvals.current }, set: { _ in })) { request in
                ApprovalSheet(request: request)
            })
        .background(Color.clear.sheet(isPresented: Binding(get: { folderConnect.isPresented }, set: { if !$0 { folderConnect.cancel() } })) { FolderConnectSheet() })
        .task {
            HealthDashboard.shared.restoreObservers()
            library.load()
            if app.route == nil && WorkspaceStore.shared.error == nil {
                if let latest = library.conversations.max(by: { $0.updatedAt < $1.updatedAt }) {
                    app.route = .chat(latest.id)
                } else {
                    app.openNewChat(in: nil, library: library)
                }
            }
            await ai.refreshCatalogsIfNeeded()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            AutomationCenter.shared.load()
            AutomationCenter.shared.scheduleRefresh()
            while !Task.isCancelled {
                await AutomationCenter.shared.serviceDue()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { library.refreshWorkspace() }
            if phase == .background { AutomationCenter.shared.scheduleRefresh() }
        }
    }

    @ViewBuilder private var detail: some View {
        switch app.route {
        case .chat(let id)?:
            ChatScreen(conversationID: id).id(id)
        case .project(let id)?:
            ProjectScreen(projectID: id).id(id)
        case nil:
            if let error = WorkspaceStore.shared.error {
                ContentUnavailableView {
                    Label("Çalışma alanı erişilemiyor", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Çalışma alanı ayarları") { app.settingsOpen = true }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView("SLAYER AI", systemImage: "bubble.left.and.bubble.right",
                                       description: Text("Soldan bir sohbet seç ya da yeni sohbet başlat."))
            }
        }
    }
}

// MARK: - Kenar çubuğu

private enum NamePrompt: Equatable {
    case newProject
    case renameProject(UUID)
    case renameChat(UUID)
}

private enum DeleteTarget: Equatable {
    case chat(UUID)
    case project(UUID)
}

struct SidebarView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var app: AppState
    @State private var query = ""
    @State private var collapsed: Set<UUID> = []
    @State private var prompt: NamePrompt?
    @State private var promptText = ""
    @State private var deleteTarget: DeleteTarget?

    var body: some View {
        List(selection: $app.route) {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                searchSection
            } else {
                ForEach(library.sortedProjects) { p in
                    Section(isExpanded: expanded(p.id)) {
                        Label("Proje ayarları ve dosyalar", systemImage: "slider.horizontal.3")
                            .tag(Route.project(p.id))
                        ForEach(library.chats(in: p.id)) { c in chatRow(c) }
                        Button { newChat(in: p.id) } label: { Label("Yeni sohbet", systemImage: "plus") }
                    } header: {
                        Label(p.name, systemImage: "folder.fill")
                            .contextMenu {
                                Button { promptText = p.name; prompt = .renameProject(p.id) } label: { Label("Yeniden adlandır", systemImage: "pencil") }
                                Button(role: .destructive) { deleteTarget = .project(p.id) } label: { Label("Projeyi sil", systemImage: "trash") }
                            }
                    }
                }
                Section("Sohbetler") {
                    ForEach(library.chats(in: nil)) { c in chatRow(c) }
                }
            }
        }
        .listStyle(.sidebar)
        .refreshable { _ = await library.refreshWorkspace() }
        .navigationTitle("SLAYER AI")
        .searchable(text: $query, placement: .sidebar, prompt: "Sohbetlerde ara")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { app.settingsOpen = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Ayarlar")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { newChat(in: nil) } label: { Label("Yeni sohbet", systemImage: "square.and.pencil") }
                    Button { promptText = ""; prompt = .newProject } label: { Label("Yeni proje", systemImage: "folder.badge.plus") }
                } label: { Image(systemName: "plus") }
                .accessibilityLabel("Yeni")
            }
        }
        .overlay {
            if library.conversations.isEmpty && library.projects.isEmpty {
                ContentUnavailableView("Henüz sohbet yok", systemImage: "bubble.left", description: Text("Sağ üstteki + ile başla."))
            }
        }
        .alert(promptTitle, isPresented: Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })) {
            TextField("Ad", text: $promptText)
            Button("Kaydet") { commitPrompt() }
            Button("Vazgeç", role: .cancel) {}
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
                            titleVisibility: .visible) {
            Button("Sil", role: .destructive) { performDelete() }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    // MARK: Satırlar

    private func chatRow(_ c: Conversation) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "bubble.left")
                .font(.subheadline)
                .foregroundStyle(app.route == .chat(c.id) ? AssistantTheme.accent : AssistantTheme.dim)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(c.title.isEmpty ? "Yeni sohbet" : c.title)
                    .font(.subheadline.weight(.medium)).lineLimit(1)
                HStack(spacing: 5) {
                    Text(c.updatedAt, style: .relative)
                    Text("·")
                    Text("\(c.messages.count) mesaj")
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
            .tag(Route.chat(c.id))
            .contextMenu {
                Button { promptText = c.title; prompt = .renameChat(c.id) } label: { Label("Yeniden adlandır", systemImage: "pencil") }
                Menu {
                    if c.projectID != nil {
                        Button { library.move(c.id, to: nil) } label: { Label("Projesiz", systemImage: "tray") }
                    }
                    ForEach(library.sortedProjects.filter { $0.id != c.projectID }) { p in
                        Button { library.move(c.id, to: p.id) } label: { Label(p.name, systemImage: "folder") }
                    }
                } label: { Label("Projeye taşı", systemImage: "folder") }
                Button(role: .destructive) { deleteTarget = .chat(c.id) } label: { Label("Sil", systemImage: "trash") }
            }
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { deleteTarget = .chat(c.id) } label: { Label("Sil", systemImage: "trash") }
            }
    }

    @ViewBuilder private var searchSection: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let hits = library.conversations.filter { c in
            c.title.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || c.messages.contains { $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }.sorted { $0.updatedAt > $1.updatedAt }
        Section("Sonuçlar") {
            if hits.isEmpty {
                Text("Eşleşme yok").foregroundStyle(.secondary)
            }
            ForEach(hits) { c in
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).lineLimit(1)
                    if let pid = c.projectID, let p = library.project(pid) {
                        Text(p.name).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tag(Route.chat(c.id))
            }
        }
    }

    // MARK: Eylemler

    private func expanded(_ id: UUID) -> Binding<Bool> {
        Binding(get: { !collapsed.contains(id) },
                set: { if $0 { collapsed.remove(id) } else { collapsed.insert(id) } })
    }

    private func newChat(in projectID: UUID?) {
        app.openNewChat(in: projectID, library: library)
    }

    private var promptTitle: String {
        switch prompt {
        case .newProject?: return "Yeni proje"
        case .renameProject?: return "Projeyi yeniden adlandır"
        case .renameChat?: return "Sohbeti yeniden adlandır"
        case nil: return ""
        }
    }

    private func commitPrompt() {
        let text = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch prompt {
        case .newProject?:
            let id = library.newProject(name: text)
            app.route = .project(id)
        case .renameProject(let id)?:
            if !text.isEmpty { library.updateProject(id) { $0.name = text } }
        case .renameChat(let id)?:
            library.rename(id, to: text)
        case nil:
            break
        }
        prompt = nil
    }

    private var deleteTitle: String {
        switch deleteTarget {
        case .chat?: return "Bu sohbet ve ekleri kalıcı olarak silinsin mi?"
        case .project(let id)?:
            let n = library.chats(in: id).count
            return "Proje, içindeki \(n) sohbet ve tüm dosyaları kalıcı olarak silinsin mi?"
        case nil: return ""
        }
    }

    private func performDelete() {
        switch deleteTarget {
        case .chat(let id)?:
            if app.route == .chat(id) { app.route = nil }
            library.deleteConversation(id)
        case .project(let id)?:
            let chatIDs = library.chats(in: id).map(\.id)
            if app.route == .project(id) || chatIDs.contains(where: { app.route == .chat($0) }) { app.route = nil }
            library.deleteProject(id)
        case nil:
            break
        }
        deleteTarget = nil
    }
}

// MARK: - Model seçici (sohbet araç çubuğunda)

struct ModelMenu: View {
    @ObservedObject private var ai = AssistantAI.engine
    @State private var choosing = false
    @State private var query = ""
    var disabled: Bool

    private var models: [String] {
        let list = ai.catalog(for: ai.provider)
        let all = list.contains(ai.model) ? list : [ai.model] + list
        return all.filter { !$0.isEmpty && (query.isEmpty || $0.localizedCaseInsensitiveContains(query)) }
    }

    var body: some View {
        Button { query = ""; choosing = true } label: {
            HStack(spacing: 5) {
                Circle().fill(ai.isReady ? Color.green : Color.orange).frame(width: 6, height: 6)
                Text(ai.model).font(.footnote.weight(.semibold)).lineLimit(1)
                if !ai.reasoningLevels.isEmpty {
                    Text(AIEngine.effortTitle(ai.reasoningSelection)).font(.caption2.weight(.medium))
                        .foregroundStyle(AssistantTheme.accent)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(AssistantTheme.accent.opacity(0.12), in: Capsule())
                        .fixedSize()
                }
                Image(systemName: "chevron.down").font(.caption2)
            }
            .foregroundStyle(.primary)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel("Model ve düşünme eforu")
        .sheet(isPresented: $choosing) {
            NavigationStack {
                List {
                    Section("Sağlayıcı") {
                        Picker("Sağlayıcı", selection: $ai.settings.provider) {
                            ForEach(AIProvider.allCases) { p in
                                Text(ai.hasKey(p) ? p.title : "\(p.title) · anahtar yok").tag(p)
                            }
                        }
                        Group {
                            Text("Bu cihazda tüm sohbetlerin etkin modeli değişir. Başka sağlayıcıya geçtiğinde mevcut sohbeti paylaşmadan önce onay istenir.").font(.footnote).foregroundStyle(.secondary)
                        }
                        if !ai.isReady {
                            Text(ai.readinessHint).font(.footnote).foregroundStyle(.orange)
                        }
                    }
                    Section {
                        if ai.reasoningLevels.isEmpty {
                            LabeledContent("Düşünme eforu", value: "Otomatik")
                        } else {
                            Picker("Düşünme eforu", selection: Binding(get: { ai.reasoningSelection }, set: { ai.setReasoningEffort($0) })) {
                                Text("Otomatik").tag("auto")
                                ForEach(ai.reasoningLevels, id: \.self) { Text(AIEngine.effortTitle($0)).tag($0) }
                            }
                            .pickerStyle(.inline)
                        }
                    } header: { Text("Efor · " + ai.model) } footer: { Text("Seçim modele özeldir. Yüksek efor daha uzun sürebilir ve daha fazla token kullanabilir. Desteklenmeyen modeller otomatik çalışır.") }
                    Section("Model") {
                        TextField("Model ara", text: $query).textInputAutocapitalization(.never).autocorrectionDisabled()
                        ForEach(models, id: \.self) { model in
                            Button { ai.setModel(model) } label: {
                                HStack {
                                    Text(model).foregroundStyle(.primary)
                                    Spacer()
                                    if model == ai.model { Image(systemName: "checkmark.circle.fill").foregroundStyle(AssistantTheme.accent) }
                                }
                            }
                        }
                        Button { Task { await ai.fetchModels() } } label: {
                            Label(ai.loadingModels ? "Yükleniyor…" : "Listeyi yenile", systemImage: "arrow.clockwise")
                        }.disabled(!ai.hasKey(ai.provider) || ai.loadingModels)
                    }
                }
                .navigationTitle("Model ve efor")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Bitti") { choosing = false } }
                }
            }
            .presentationDetents([.large])
        }
    }
}

// MARK: - Ayarlar

struct SettingsSheet: View {
    @ObservedObject private var ai = AssistantAI.engine
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var library: Library
    @AppStorage(ToolSettings.webKey) private var web = true
    @AppStorage(ChatBackgroundWork.continuedPreferenceKey) private var continuedChat = false
    @AppStorage(ToolSettings.filesKey) private var files = true
    @AppStorage(ToolSettings.foldersKey) private var foldersOn = true
    @ObservedObject private var approvals = ApprovalCenter.shared
    @ObservedObject private var folderStore = FolderStore.shared
    @State private var pickingFolder = false
    @State private var pickingWorkspace = false
    @State private var workspaceStatus = ""
    @State private var pendingWorkspace = false

    var body: some View {
        NavigationStack {
            Form {
                AIEngineSettingsSections(engine: ai)
                Section {
                    Toggle("Canlı Etkinlik ile uzun çalışma", isOn: $continuedChat)
                } header: {
                    Text("Sohbet · Arka plan")
                } footer: {
                    Text(continuedChat
                         ? "Uzun yanıtlar için iPadOS ek süre verebilir. İlerleme ve durdurma düğmesi sistemde görünür."
                         : "Sessiz mod. Ekran kilitliyken veya başka uygulamadayken sistemin verdiği süre boyunca çalışır. Süre dolarsa yanıt duraklayabilir veya bağlantı kesilebilir.")
                }
                Section {
                    NavigationLink { PersonalityEditor() } label: { Label("Kişilik", systemImage: "theatermasks") }
                    NavigationLink { ContextEngineSettings() } label: { Label("Bağlam ve iletişim", systemImage: "brain.head.profile") }
                    NavigationLink { WorkspaceBackupView() } label: { Label("Çalışma alanı yedeği", systemImage: "externaldrive.badge.plus") }
                    NavigationLink { CalendarBridgeSettings() } label: { Label("Apple Takvim ve Anımsatıcılar", systemImage: "calendar") }
                    NavigationLink { UsageDashboard() } label: { Label("API kullanım analizi", systemImage: "chart.bar") }
                    NavigationLink { CapabilityDashboard() } label: { Label("Yetenek merkezi", systemImage: "list.bullet.rectangle") }
                    NavigationLink { ChatImportView() } label: { Label("ChatGPT geçmişini içe aktar", systemImage: "square.and.arrow.down") }
                    NavigationLink { ProfileEditor() } label: { Label("Profilim", systemImage: "person.text.rectangle") }
                } footer: {
                    Text("Kişilik: asistanın karakteri. Profilim: asistanın seni tanıması için. Profil, kişisel bağlam açık olduğunda isteğe eklenir; kişilik her zaman kullanılır ve seçili yapay zekâ sağlayıcısına gönderilir; profilde paylaşmak istemediğin bir şey varsa çıkar.")
                }
                Section {
                    Label(WorkspaceStore.shared.error != nil ? "Çalışma alanı erişilemiyor" :
                          (WorkspaceStore.shared.cloud ? "iCloud çalışma alanı bağlı" : "Cihaz içi çalışma alanı"),
                          systemImage: WorkspaceStore.shared.error != nil ? "externaldrive.badge.exclamationmark" :
                          (WorkspaceStore.shared.cloud ? "icloud.fill" : "internaldrive"))
                    if let error = WorkspaceStore.shared.error { Text(error).foregroundStyle(.orange) }
                    Button { pickingWorkspace = true; pickingFolder = true } label: { Label("iCloud SlayerAI klasörünü seç", systemImage: "folder.badge.plus") }
                        .disabled(library.isBusy)
                    if WorkspaceStore.shared.cloud || WorkspaceStore.shared.error != nil {
                        Button("iCloud bağlantısını kaldır (sonraki açılış)") {
                            UserDefaults.standard.removeObject(forKey: WorkspaceStore.bookmarkKey)
                            pendingWorkspace = true
                            workspaceStatus = "Bağlantı kaldırılacak; iCloud dosyaları silinmez. Uygulamayı yeniden aç."
                        }.disabled(library.isBusy)
                    }
                    if WorkspaceStore.shared.cloud {
                        Button { library.refreshWorkspace() } label: { Label("iCloud verilerini yeniden oku", systemImage: "arrow.clockwise") }
                            .disabled(library.isBusy)
                    }
                    NavigationLink { MemoryOverview() } label: { Label("Kalıcı hafıza", systemImage: "brain") }
                    if !workspaceStatus.isEmpty { Text(workspaceStatus).foregroundStyle(pendingWorkspace ? Color.green : Color.orange) }
                } header: {
                    Text("iCloud · Çalışma alanı")
                } footer: {
                    Text("Dosyalar → iCloud Drive içinde SlayerAI adlı boş klasör oluştur ve seç. Uygulamayı tamamen kapatıp yeniden aç. Diğer cihazda aynı klasörü seç. İlk boş çalışma alanında yerel veriler kopyalanır; dolu çalışma alanı mevcut verileri kullanır, yerel kayıtlar silinmez. API anahtarları ve cihaz izinleri yerel kalır. Hafıza alanında asistan kendiliğinden okuyabilir ve yeni sürüm yazabilir. Diğer klasörler için izin kuralları değişmez.")
                }
                Section {
                    NavigationLink { MediaLibraryView() } label: { Label("Medya arşivi", systemImage: "photo.on.rectangle.angled") }
                    NavigationLink { HealthDashboardView() } label: { Label("Apple Sağlık", systemImage: "heart.text.square") }
                    NavigationLink { AgentDashboard() } label: { Label("Görev merkezi", systemImage: "checklist") }
                    NavigationLink { SelfCheckView() } label: { Label("Sistem denetimi", systemImage: "stethoscope") }
                    NavigationLink { AutomationDashboard() } label: { Label("Otomasyonlar", systemImage: "clock.badge.checkmark") }
                    NavigationLink { RunnerSettingsView() } label: { Label("Python sunucusu", systemImage: "terminal") }
                    NavigationLink { GitHubSettingsView() } label: { Label("GitHub bağlantısı", systemImage: "chevron.left.forwardslash.chevron.right") }
                    Toggle("Web araması ve sayfa okuma", isOn: $web)
                    Toggle("Dosyalar ve proje sohbetlerinde arama", isOn: $files)
                    Toggle("Klasör okuma/yazma", isOn: $foldersOn)
                } header: {
                    Text("Araçlar")
                } footer: {
                    Text("Özel hafıza ve saat dışında asistan izin gerektiren araç eylemleri için önce sana sorar. Web araması DuckDuckGo, akademik arama Crossref ve Europe PMC üzerinden yapılır. Her sohbetin araç çubuğundan da değiştirilebilir.")
                }
                Section {
                    ForEach(folderStore.folders) { f in
                        Label(f.name, systemImage: "folder")
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { folderStore.folders[$0].id }
                        ids.forEach { folderStore.remove($0) }
                    }
                    Button { pickingWorkspace = false; pickingFolder = true } label: { Label("Klasör ekle", systemImage: "folder.badge.plus") }
                    if !folderStore.error.isEmpty { Text(folderStore.error).font(.footnote).foregroundStyle(.orange) }
                } header: {
                    Text("Klasörler")
                } footer: {
                    Text("Yalnız burada eklediğin klasörlere erişilir. Okuma ve yeni metin dosyası üretme için seçili klasöre kalıcı izin verilebilir. Üzerine yazma ayrı onay ister.")
                }
                Section {
                    if approvals.granted.isEmpty {
                        Text("Kalıcı izin yok. Her eylemde sorulur.").foregroundStyle(.secondary)
                    }
                    ForEach(approvals.granted, id: \.self) { key in
                        Text(ApprovalCenter.label(for: key))
                    }
                    .onDelete { offsets in
                        let keys = offsets.map { approvals.granted[$0] }
                        keys.forEach { approvals.revoke($0) }
                    }
                    if !approvals.granted.isEmpty {
                        Button("Hepsini iptal et", role: .destructive) { approvals.revokeAll() }
                    }
                } header: {
                    Text("Kalıcı izinler")
                } footer: {
                    Text("\"Hep izin ver\" yalnız o tek şeye uygulanır: bir alan adı, web araması ya da bir klasör. Tüm internete genel izin yoktur.")
                }
                if !library.loadError.isEmpty {
                    Section("Uyarı") { Text(library.loadError).foregroundStyle(.orange) }
                }
            }
            .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
                if !pickingWorkspace {
                    if case .success(let url) = result { folderStore.add(url) }
                    return
                }
                pickingWorkspace = false
                do {
                    try WorkspaceStore.selectForNextLaunch(result.get())
                    pendingWorkspace = true
                    workspaceStatus = "Klasör seçildi. Uygulamayı tamamen kapatıp yeniden aç."
                } catch {
                    pendingWorkspace = false
                    workspaceStatus = error.localizedDescription
                }
            }
            .navigationTitle("SLAYER AI · Ayarlar")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { app.settingsOpen = false } } }
        }
        .preferredColorScheme(.dark)
    }
}


struct PersonalityEditor: View {
    @State private var text = ""
    @State private var confirmReset = false
    @State private var sharedBytes: Data?
    @State private var saveStatus = ""

    var body: some View {
        TextEditor(text: $text)
            .font(.system(.footnote, design: .monospaced))
            .padding(.horizontal, 8)
            .navigationTitle("Kişilik")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                text = Personality.current
                if WorkspaceStore.shared.cloud { sharedBytes = try? WorkspaceStore.read(WorkspaceStore.shared.root.appendingPathComponent("personality.txt")) }
            }
            .onChange(of: text) { _, new in
                guard !WorkspaceStore.shared.cloud else { return }
                // Varsayılanla aynıysa kaydetme: varsayılan güncellenince otomatik yansısın.
                let same = new.trimmingCharacters(in: .whitespacesAndNewlines) == Personality.defaultText.trimmingCharacters(in: .whitespacesAndNewlines)
                if same { UserDefaults.standard.removeObject(forKey: Personality.storageKey) }
                else { UserDefaults.standard.set(new, forKey: Personality.storageKey) }
            }
            .safeAreaInset(edge: .bottom) {
                if WorkspaceStore.shared.cloud {
                    VStack {
                        Button("iCloud'a kaydet") {
                            do {
                                let data = Data(text.utf8)
                                try WorkspaceStore.write(data, to: WorkspaceStore.shared.root.appendingPathComponent("personality.txt"), expected: sharedBytes, compare: true)
                                sharedBytes = data
                                saveStatus = "Kaydedildi."
                            } catch { saveStatus = error.localizedDescription }
                        }.buttonStyle(.borderedProminent)
                        if !saveStatus.isEmpty { Text(saveStatus).font(.caption) }
                    }.padding(8)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Varsayılana dön", role: .destructive) { confirmReset = true }
                }
            }
            .confirmationDialog("Kişilik metni varsayılana döndürülsün mü?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Varsayılana dön", role: .destructive) {
                    if !WorkspaceStore.shared.cloud { UserDefaults.standard.removeObject(forKey: Personality.storageKey) }
                    text = Personality.defaultText
                }
            }
    }
}


struct ProfileEditor: View {
    @AppStorage(UserProfile.enabledKey) private var enabled = true
    @State private var text = ""
    @State private var confirmReset = false
    @State private var sharedBytes: Data?
    @State private var saveStatus = ""

    var body: some View {
        VStack(spacing: 0) {
            Toggle("Profili asistana ver", isOn: $enabled).padding(.horizontal).padding(.vertical, 8)
            TextEditor(text: $text)
                .font(.system(.footnote, design: .monospaced))
                .padding(.horizontal, 8)
        }
        .navigationTitle("Profilim")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
                text = UserProfile.current
                if WorkspaceStore.shared.cloud { sharedBytes = try? WorkspaceStore.read(WorkspaceStore.shared.root.appendingPathComponent("profile.txt")) }
            }
        .onChange(of: text) { _, new in
                guard !WorkspaceStore.shared.cloud else { return }
            let same = new.trimmingCharacters(in: .whitespacesAndNewlines) == UserProfile.defaultText.trimmingCharacters(in: .whitespacesAndNewlines)
            if same { UserDefaults.standard.removeObject(forKey: UserProfile.storageKey) }
            else { UserDefaults.standard.set(new, forKey: UserProfile.storageKey) }
        }
        .safeAreaInset(edge: .bottom) {
                if WorkspaceStore.shared.cloud {
                    VStack {
                        Button("iCloud'a kaydet") {
                            do {
                                let data = Data(text.utf8)
                                try WorkspaceStore.write(data, to: WorkspaceStore.shared.root.appendingPathComponent("profile.txt"), expected: sharedBytes, compare: true)
                                sharedBytes = data
                                saveStatus = "Kaydedildi."
                            } catch { saveStatus = error.localizedDescription }
                        }.buttonStyle(.borderedProminent)
                        if !saveStatus.isEmpty { Text(saveStatus).font(.caption) }
                    }.padding(8)
                }
            }
            .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Varsayılana dön", role: .destructive) { confirmReset = true }
            }
        }
        .confirmationDialog("Profil metni varsayılana döndürülsün mü?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Varsayılana dön", role: .destructive) {
                UserDefaults.standard.removeObject(forKey: UserProfile.storageKey)
                text = UserProfile.defaultText
            }
        }
    }
}

private extension Library {
    func memoryScopeLabel(_ id: UUID?) -> String {
        guard let id else { return "Genel" }
        let name = project(id)?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let suffix = String(id.uuidString.prefix(8))
        return name.isEmpty ? "Proje · \(suffix)" : "\(name) · \(suffix)"
    }
}

struct MemoryOverview: View {
    @EnvironmentObject private var library: Library
    @State private var notes: [MemoryStore.Note] = []
    @State private var conflicts = Set<String>()
    @State private var query = ""

    private var filtered: [MemoryStore.Note] {
        MemoryStore.filter(notes, query: query, semantic: true)
    }

    var body: some View {
        List {
            Section("Bağlantı") {
                Text(MemoryStore.status).font(.footnote).foregroundStyle(.secondary)
            }
            if !MemoryStore.enabled {
                Text("Hafıza erişimi düzeltilene kadar kayıt yapılamaz.").foregroundStyle(.secondary)
            } else if notes.isEmpty {
                Text("Henüz hafıza kaydı yok. Asistan yeni kalıcı bilgiler öğrendikçe buraya kaydedecek.").foregroundStyle(.secondary)
            } else if filtered.isEmpty {
                Text("Aramana uygun kayıt bulunamadı.").foregroundStyle(.secondary)
            }
            ForEach(MemoryStore.Category.allCases) { category in
                let group = filtered.filter { $0.group == category }
                if !group.isEmpty {
                    Section {
                        ForEach(group, id: \.id) { note in
                            NavigationLink {
                                MemoryRecordHistory(key: note.key, projectID: note.projectID)
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(note.key).font(.headline)
                                    if conflicts.contains(note.scopeKey) {
                                        Label("Çözümlenmemiş sürüm çelişkisi", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                                    } else {
                                        Text(note.value).lineLimit(3)
                                    }
                                    Text(library.memoryScopeLabel(note.projectID) + " · " + note.date.formatted()).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        Label("\(category.title) (\(group.count))", systemImage: category.icon)
                    }
                }
            }
            if !notes.isEmpty && query.isEmpty {
                Section {
                    MemoryRemovalButton(target: .all, title: "Tüm kalıcı hafızayı sil", onFinish: reload)
                } footer: {
                    Text("Genel kayıtları ve tüm projelerin hafıza geçmişini kapsar. Tek bir kaydı silmek için kaydı aç.")
                }
            }
        }
        .navigationTitle("Kalıcı hafıza")
        .searchable(text: $query, prompt: "Hafızada ara")
        .onAppear { reload() }
        .refreshable { reload() }
    }
    private func reload() {
        notes = MemoryStore.notes()
        conflicts = MemoryStore.conflictKeys()
    }
}

private struct MemoryRecordHistory: View {
    @EnvironmentObject private var library: Library
    let key: String
    let projectID: UUID?
    @Environment(\.dismiss) private var dismiss
    @State private var revisions: [MemoryStore.Note] = []
    @State private var related: [MemoryStore.Note] = []
    @State private var draft = ""
    @State private var result = ""
    @State private var editing = false
    private var headIDs: Set<UUID> { Set(MemoryStore.heads(revisions).map(\.id)) }
    private var contested: Bool { MemoryStore.isContested(revisions) }

    var body: some View {
        List {
            Label(library.memoryScopeLabel(projectID), systemImage: projectID == nil ? "globe" : "folder")
            if contested {
                Section("Çelişki") {
                    Label("Birden fazla güncel aday var. Asistan kesin bilgi olarak kullanmaz.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
            if !revisions.isEmpty {
                Section("Düzeltme") {
                    if editing {
                        TextEditor(text: $draft).frame(minHeight: 120)
                        Button("Yeni sürüm olarak kaydet") {
                            result = MemoryStore.manualUpdate(key: key, projectID: projectID, expectedHeads: headIDs, value: draft)
                            if result.hasPrefix("Hafıza kaydedildi:") { editing = false; reload() }
                        }.disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("Vazgeç", role: .cancel) { editing = false }
                    } else {
                        Button(contested ? "Çelişkiyi çöz" : "Kaydı düzelt") {
                            draft = contested ? "" : (revisions.first(where: { headIDs.contains($0.id) })?.value ?? "")
                            editing = true
                        }
                    }
                    if !result.isEmpty { Text(result).font(.caption).textSelection(.enabled) }
                }
            }
            if !editing && !revisions.isEmpty {
                Section {
                    MemoryRemovalButton(target: .record(key, projectID), title: "Kaydı ve geçmişini sil") {
                        reload()
                        if revisions.isEmpty { dismiss() }
                    }
                }
            }
            ForEach(revisions, id: \.id) { note in
                Section(headIDs.contains(note.id) ? (contested ? "Çelişki adayı" : "Güncel kayıt") : "Önceki sürüm") {
                    Text(note.value).textSelection(.enabled)
                    if editing && headIDs.contains(note.id) {
                        Button("Bu değeri düzenle") { draft = note.value }
                    }
                    Label(note.group.title, systemImage: note.group.icon)
                    Text(note.date.formatted()).foregroundStyle(.secondary)
                    Text(note.source).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    if note.revisionKind == "user" { Text("Kullanıcı düzeltmesi").font(.caption) }
                }
            }
            if !related.isEmpty {
                Section("İlişkili kayıtlar (benzerlik)") {
                    ForEach(related, id: \.id) { note in
                        NavigationLink {
                            MemoryRecordHistory(key: note.key, projectID: note.projectID)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(note.key).font(.headline)
                                Text(note.value).lineLimit(2).font(.caption)
                                Text(library.memoryScopeLabel(note.projectID)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(key)
        .onAppear { if !editing { reload() } }
        .refreshable { editing = false; reload() }
    }
    private func reload() {
        revisions = MemoryStore.history(key: key, projectID: projectID)
        related = MemoryStore.related(key: key, projectID: projectID)
    }
}

private struct MemoryRemovalButton: View {
    @EnvironmentObject private var library: Library
    let target: MemoryDeletion.Target
    let title: String
    let onFinish: () -> Void
    @State private var pending: MemoryDeletion?
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        Button(role: .destructive) {
            busy = true
            Task { @MainActor in
                defer { busy = false }
                do {
                    let selection = target
                    pending = try await Task.detached { try MemoryDeletion.prepare(selection) }.value
                } catch { problem = error.localizedDescription }
            }
        } label: {
            HStack {
                Label(title, systemImage: "trash")
                if busy { Spacer(); ProgressView() }
            }
        }
        .disabled(busy || !MemoryStore.enabled)
        .alert(title + "?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { plan in
            Button("Kalıcı olarak sil", role: .destructive) {
                busy = true
                Task { @MainActor in
                    defer { busy = false }
                    do {
                        try await Task.detached { try plan.commit() }.value
                        onFinish()
                    } catch { problem = error.localizedDescription }
                }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: { plan in Text(plan.message(projectName: { library.project($0)?.name })) }
        .alert("Silme tamamlanamadı", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("Tamam") { onFinish() }
        } message: { Text(problem ?? "") }
    }
}
