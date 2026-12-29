import SwiftUI
import PhotosUI
import UIKit
import SlayerKit

struct ChatScreen: View {
    let conversationID: UUID
    @EnvironmentObject private var library: Library

    var body: some View {
        if library.conversation(conversationID) != nil {
            ChatBody(conversationID: conversationID, runner: library.runner(for: conversationID))
        } else {
            ContentUnavailableView("Sohbet bulunamadı", systemImage: "questionmark.bubble")
        }
    }
}

private struct ChatBody: View {
    let conversationID: UUID
    @ObservedObject var runner: ChatRunner
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var app: AppState
    @ObservedObject private var ai = AssistantAI.engine
    @AppStorage("chat.imageTool") private var imageTool = true
    @AppStorage(ToolSettings.webKey) private var webTools = true
    @AppStorage(ToolSettings.filesKey) private var fileTools = true
    @AppStorage(ToolSettings.foldersKey) private var folderTools = true

    @State private var inspector = false
    @State private var voiceMode = false
    private var prompt: String {
        get { runner.draftText }
        nonmutating set { runner.draftText = newValue }
    }
    private var pending: [Attachment] { runner.draftFiles }
    @State private var discardReply = false
    @State private var confirmRetry = false
    @State private var deleteID: UUID?
    private var blocked: Bool { runner.busy || runner.unsavedReply != nil || runner.importingMedia }
    private var editing: UUID? {
        get { runner.editingID }
        nonmutating set { runner.editingID = newValue }
    }
    @State private var importing = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var filesSheet = false
    @State private var exportSheet = false
    @State private var mediaSheet = false
    private var notice: String {
        get { runner.importNotice }
        nonmutating set { runner.importNotice = newValue }
    }
    @State private var capture = false
    @State private var studio = false
    @State private var aiVideo = false
    @State private var promptStudio = false
    @State private var comparing = false
    @State private var finding = false
    @AppStorage("chat.appearance") private var appearance = "Okyanus"
    @AppStorage("chat.compact") private var compact = false
    @State private var pickingPhotos = false
    @State private var followsLatest = true
    @State private var nearBottom = true
    @State private var userScrolling = false
    @State private var refreshing = false
    @State private var lastRefresh = Date.distantPast
    @State private var refreshNotice = ""

    private var conversation: Conversation? { library.conversation(conversationID) }
    private var messages: [ChatMessage] { conversation?.messages ?? [] }

    var body: some View {
        ZStack {
            AssistantTheme.background.ignoresSafeArea()
            LinearGradient(colors: [ChatPalette.color(appearance).opacity(0.105), .clear],
                           startPoint: .topLeading, endPoint: .center).ignoresSafeArea()
            VStack(spacing: 0) {
                messageList
                inputBar
            }
        }
        .navigationTitle(conversation?.title ?? "Sohbet")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                ModelMenu(disabled: runner.busy)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        library.update(conversationID) { $0.personalContext = ($0.personalContext == false) }
                    } label: {
                        Label(conversation?.personalContext == false ? "Kişisel bağlamı aç" : "Kişisel bağlamı kapat", systemImage: "brain")
                    }.disabled(runner.busy)
                    Menu {
                        Picker("Vurgu", selection: $appearance) {
                            ForEach(ChatPalette.names, id: \.self) { Text($0).tag($0) }
                        }
                        Toggle("Kompakt görünüm", isOn: $compact)
                    } label: { Label("Görünüm", systemImage: "paintpalette") }
                    Button { inspector = true } label: { Label("Araçlar ve görev", systemImage: "checklist") }
                    Button { filesSheet = true } label: { Label("Sohbet dosyaları", systemImage: "doc.on.doc") }
                    Button { exportSheet = true } label: { Label("Dışa aktar", systemImage: "square.and.arrow.up") }
                    Button { Task { await refresh() } } label: { Label("Sohbeti yenile", systemImage: "arrow.clockwise") }
                        .disabled(library.isBusy || refreshing)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3)
                        .foregroundStyle(conversation?.personalContext == false ? .orange : AssistantTheme.accent)
                }
                .accessibilityLabel("Sohbet seçenekleri")
            }
        }
        .confirmationDialog("Kaydedilmemiş yanıt silinsin mi?", isPresented: $discardReply, titleVisibility: .visible) {
            Button("Yanıtı sil", role: .destructive) { runner.discardUnsaved() }
            Button("Vazgeç", role: .cancel) {}
        }
        .confirmationDialog("Mesaj silinsin mi?", isPresented: Binding(get: { deleteID != nil }, set: { if !$0 { deleteID = nil } }), titleVisibility: .visible, presenting: deleteID) { id in
            Button("Mesajı sil", role: .destructive) { runner.deleteMessage(id) }
            Button("Vazgeç", role: .cancel) {}
        }
        .confirmationDialog("Yanıt yeniden üretilsin mi?", isPresented: $confirmRetry, titleVisibility: .visible) {
            Button("Yeniden üret") { runner.retry() }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Yeni bir API isteği ücret doğurabilir. Bazı araçlar yeniden çalışabilir. Yeni yanıt kaydedilene kadar önceki yanıt korunur.")
        }
        .photosPicker(isPresented: $pickingPhotos, selection: $photoItems, maxSelectionCount: 6, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                for url in urls {
                    do { runner.attach(try FileStore.importFile(from: url), imported: true) }
                    catch { notice = error.localizedDescription }
                }
            case .failure(let error):
                notice = error.localizedDescription
            }
        }
        .onChange(of: photoItems) { _, items in loadPhotos(items) }
        .fullScreenCover(isPresented: $capture) {
            StudioCamera { image in
                capture = false
                guard let image else { return }
                guard !blocked, editing == nil, let bytes = image.jpegData(compressionQuality: 0.9) else {
                    notice = "Fotoğraf eklenemedi."
                    return
                }
                do { runner.attach(try FileStore.importData(bytes, name: "Kamera-\(UUID().uuidString.prefix(8)).jpg"), imported: true) }
                catch { notice = error.localizedDescription }
            }.ignoresSafeArea()
        }
        .sheet(isPresented: $promptStudio) { NavigationStack { PromptStudio(runner:runner, chatID:conversationID) } }
        .sheet(isPresented: $comparing) { NavigationStack { ModelComparison(runner:runner, chatID:conversationID) } }
        .sheet(isPresented: $finding) { NavigationStack { PassageSearch(runner:runner, chatID:conversationID) } }
        .sheet(isPresented: $aiVideo) { NavigationStack { AIVideoView(runner: runner) } }
        .sheet(isPresented: $studio) { MediaStudio(runner: runner) }
        .sheet(isPresented: $inspector) {
            ChatInspector(chatID: conversationID, runner: runner, personal: conversation?.personalContext != false)
        }
        .sheet(isPresented: $exportSheet) {
            ArtifactExportSheet(initialName: "Sohbet", content: messages.map { m in
                let date = m.date.map { ISO8601DateFormatter().string(from: $0) } ?? ""
                let attachments = (m.attachments ?? []).map { "Ek: " + $0.name }.joined(separator: "\n")
                return "## " + m.role + " · " + date + "\n\n" + m.text + "\n" + attachments
            }.joined(separator: "\n\n"), onSave: { file in
                library.update(conversationID) { $0.files.append(file) }
                return library.conversation(conversationID)?.files.contains(where: { $0.id == file.id }) == true
            })
        }
        .sheet(isPresented: $filesSheet) { ChatFilesSheet(conversationID: conversationID) }
        .sheet(isPresented: $mediaSheet) { NavigationStack { MediaLibraryView(onAttach: { a in runner.attach(a, imported: false); mediaSheet = false }) } }
    }

    // MARK: Mesaj listesi

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: compact ? 12 : 24) {
                    if messages.isEmpty && !runner.busy { emptyState }
                    ForEach(messages) { m in
                        MessageRow(
                            message: m,
                            isLastAI: m.id == messages.last?.id && m.role == "AI",
                            busy: blocked || editing != nil,
                            onEdit: { beginEdit(m) },
                            onRetry: { confirmRetry = true },
                            onDelete: { deleteID = m.id },
                            interfaceActive: m.role == "AI" && m.id == messages.last?.id && !m.text.hasSuffix(" [durduruldu]") && !blocked && editing == nil && pending.isEmpty,
                            onInterfaceDraft: { panel, draft in runner.saveInterfaceDraft(messageID: m.id, panelID: panel, draft: draft) },
                            onInterfaceSend: { panel, action, draft in
                                guard editing == nil, pending.isEmpty else { return false }
                                let sent = runner.submitInterface(messageID: m.id, panelID: panel, actionID: action, draft: draft)
                                if sent { followsLatest = true }
                                return sent
                            })
                        .id(m.id)
                    }
                    if runner.busy { liveSection }
                    if let reply = runner.unsavedReply {
                        RecoveryCard(reply: reply, save: { runner.retryStorage() }, discard: { discardReply = true })
                    } else if !blocked && editing == nil && messages.last?.role == "USER" { retryRow }
                    if !runner.status.isEmpty && !runner.busy {
                        Text(runner.status).font(.footnote)
                            .foregroundStyle(runner.status.contains("hata") || runner.status.contains("değil") || runner.status.contains("yok") ? .orange : AssistantTheme.dim)
                    }
                    Color.clear.frame(height: 1).id("END")
                }
                .padding(.horizontal, 18).padding(.vertical, 22)
                .frame(maxWidth: 804)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.always)
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await refresh() }
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentSize.height - geo.contentOffset.y - geo.containerSize.height + geo.contentInsets.bottom < 120
            } action: { _, value in
                nearBottom = value
                if userScrolling { followsLatest = value }
            }
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top < -90
            } action: { _, pulled in
                if pulled && userScrolling { Task { await refresh() } }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .tracking || phase == .interacting || phase == .decelerating {
                    userScrolling = true
                    followsLatest = nearBottom
                } else if phase == .idle && userScrolling {
                    followsLatest = nearBottom
                    userScrolling = false
                }
            }
            .onChange(of: messages.count) { _, _ in
                if followsLatest && !refreshing { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("END", anchor: .bottom) } }
            }
            .onChange(of: runner.streaming) { _, _ in
                if followsLatest && !userScrolling { proxy.scrollTo("END", anchor: .bottom) }
            }
            .onChange(of: runner.liveTools.count) { _, _ in
                if followsLatest && !userScrolling { proxy.scrollTo("END", anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo("END", anchor: .bottom) }
            .overlay(alignment: .bottomTrailing) {
                if !nearBottom {
                    Button {
                        followsLatest = true
                        userScrolling = false
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("END", anchor: .bottom) }
                    } label: {
                        Image(systemName: "arrow.down").font(.subheadline.weight(.semibold))
                            .frame(width: 40, height: 40)
                            .background(.regularMaterial, in: Circle())
                            .overlay(Circle().strokeBorder(AssistantTheme.dim.opacity(0.3)))
                    }
                    .buttonStyle(.plain).padding(12)
                    .accessibilityLabel("Son mesaja git")
                }
            }
            .overlay(alignment: .top) {
                if refreshing || !refreshNotice.isEmpty {
                    HStack(spacing: 7) {
                        if refreshing { ProgressView().controlSize(.small) }
                        Text(refreshing ? "Sohbetler yenileniyor…" : refreshNotice).font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 6)
                    .allowsHitTesting(false)
                }
            }
        }
    }

    @MainActor private func refresh() async {
        guard !refreshing, Date().timeIntervalSince(lastRefresh) > 1.5 else { return }
        lastRefresh = Date()
        guard !library.isBusy else {
            refreshNotice = "Yanıt bitince yeniden çek."
            try? await Task.sleep(for: .seconds(2))
            if !refreshing { refreshNotice = "" }
            return
        }
        refreshing = true
        refreshNotice = ""
        // Allow the local draft debounce to finish before reading the cloud snapshot.
        try? await Task.sleep(for: .milliseconds(650))
        let ok = library.refreshWorkspace()
        refreshing = false
        refreshNotice = ok ? "Kayıtlar yeniden okundu" : (library.loadError.isEmpty ? "Yenileme şu anda yapılamıyor" : library.loadError)
        try? await Task.sleep(for: .seconds(2))
        if !refreshing { refreshNotice = "" }
    }

    @ViewBuilder private var liveSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !runner.liveTools.isEmpty { ToolChips(tools: runner.liveTools) }
            if runner.streaming.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(runner.liveTools.contains { $0.running } ? "Araç çalışıyor…" : "Düşünüyor…")
                        .font(.footnote).foregroundStyle(AssistantTheme.dim)
                }
            } else {
                AssistantMessageContent(text: runner.streaming, streaming: true)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var retryRow: some View {
        HStack(spacing: 10) {
            Text("Bu mesaja yanıt yok.").font(.footnote).foregroundStyle(AssistantTheme.dim)
            Button("Tekrar dene") { confirmRetry = true }.buttonStyle(.bordered)
        }
    }

    private func shortcut(_ title:String, _ icon:String, _ tint:Color, action:@escaping () -> Void) -> some View {
        Button(action:action) {
            VStack(alignment:.leading,spacing:16) {
                Image(systemName:icon).font(.title3.weight(.medium)).foregroundStyle(tint)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).multilineTextAlignment(.leading)
            }
            .padding(16)
            .frame(maxWidth:.infinity,minHeight:102,alignment:.leading)
            .background(LinearGradient(colors:[tint.opacity(0.12),AssistantTheme.surface],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:20))
            .overlay { RoundedRectangle(cornerRadius:20).stroke(tint.opacity(0.17),lineWidth:1) }
        }.buttonStyle(.plain).disabled(blocked || editing != nil || voiceMode)
    }

    private var emptyState: some View {
        VStack(alignment:.leading,spacing:20) {
            Label(ai.provider.title,systemImage:"waveform")
                .font(.subheadline.weight(.semibold)).foregroundStyle(ChatPalette.color(appearance))
            Text("Ne üzerinde çalışalım?").font(.largeTitle.weight(.semibold))
            if !ai.isReady {
                Text(ai.readinessHint).foregroundStyle(.orange)
                Button("Ayarları aç") { app.settingsOpen = true }.buttonStyle(.borderedProminent)
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:136,maximum:280),spacing:12)],spacing:12) {
                shortcut("Prompt Studio","wand.and.stars",.indigo) { promptStudio = true }
                shortcut("Model karşılaştır","rectangle.split.2x1",.cyan) { comparing = true }
                shortcut("Dosyalarda ara","doc.text.magnifyingglass",.mint) { finding = true }
                shortcut("Video oluştur","film.stack",.purple) { aiVideo = true }
                shortcut("Medya arşivi","photo.on.rectangle.angled",.orange) { mediaSheet = true }
            }
        }
        .frame(maxWidth:620,alignment:.leading)
        .frame(maxWidth:.infinity)
        .padding(.top,36)
    }

    // MARK: Giriş çubuğu

    private var inputBar: some View {
        VStack(spacing: 8) {
            if runner.importingMedia {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Medya hazırlanıyor…").font(.footnote)
                    Spacer()
                }
            }
            if !notice.isEmpty {
                HStack {
                    Text(notice).font(.footnote).foregroundStyle(.orange)
                    Spacer()
                    Button { notice = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless)
                }
            }

            if editing != nil {
                HStack {
                    Label("Mesajı düzenliyorsun; gönderince bundan sonrası silinip yeniden yanıtlanır.", systemImage: "pencil")
                        .font(.footnote).foregroundStyle(AssistantTheme.accent)
                    Spacer()
                    Button("Vazgeç") { editing = nil; prompt = "" }.font(.footnote).buttonStyle(.borderless)
                }
            }

            if !pending.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pending) { a in
                            AttachmentChip(attachment: a, onRemove: {
                                runner.detach(a)
                            })
                        }
                    }
                }
            }

            if voiceMode && editing == nil && pending.isEmpty {
                VoiceControls(runner: runner, messages: messages, submit: { line in
                    guard !blocked, let id = runner.send(line, attachments: []) else { return nil }
                    followsLatest = true
                    return id
                }, close: { line in
                    prompt = line
                    voiceMode = false
                }).id(conversationID)
            } else {
                HStack(alignment: .bottom, spacing: 4) {
                    Menu {
                        if imageTool && ai.hasKey(.openai) && prompt.isEmpty {
                            Button { prompt = "Görsel oluştur: " } label: { Label("Görsel oluştur", systemImage: "photo.badge.plus") }
                        }
                        Button { promptStudio = true } label: { Label("Prompt Studio",systemImage:"wand.and.stars") }
                        Button { comparing = true } label: { Label("Model karşılaştır",systemImage:"rectangle.split.2x1") }
                        Button { finding = true } label: { Label("Dosyalarda ara",systemImage:"doc.text.magnifyingglass") }
                        Button { importing = true } label: { Label("Dosya", systemImage: "paperclip") }
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { capture = true } label: { Label("Fotoğraf çek", systemImage: "camera") }
                        }
                        Button { aiVideo = true } label: { Label("Yapay zekâyla video", systemImage: "film.stack") }
                        Button { studio = true } label: { Label("Web, PDF ve video", systemImage: "wand.and.stars") }
                        Button { pickingPhotos = true } label: { Label("Fotoğraf veya video", systemImage: "photo") }
                        Button { mediaSheet = true } label: { Label("Medya arşivi", systemImage: "photo.on.rectangle.angled") }
                    } label: {
                        Image(systemName: "plus").font(.title3)
                            .frame(width: 44, height: 44).contentShape(Circle())
                    }
                    .disabled(editing != nil || blocked)
                    .accessibilityLabel("Ek dosya veya medya")

                    TextField("Mesaj yaz…", text: $runner.draftText, axis: .vertical)
                        .lineLimit(1...8)
                        .padding(.horizontal, 3).padding(.vertical, 11)
                        .onSubmit(send)
                    toolsMenu
                    if runner.busy {
                        Button { runner.stop() } label: { Image(systemName: "stop.circle.fill").font(.system(size: 34)).frame(width: 44, height: 44) }
                            .tint(.red).accessibilityLabel("Durdur")
                    } else if prompt.isEmpty && editing == nil && pending.isEmpty {
                        Button { voiceMode = true } label: {
                            Image(systemName: "waveform.circle.fill").font(.system(size: 36)).frame(width: 44, height: 44)
                        }.disabled(blocked).accessibilityLabel("Sesli sohbet")
                    } else {
                        Button(action: send) { Image(systemName: editing == nil ? "arrow.up.circle.fill" : "checkmark.circle.fill").font(.system(size: 34)).frame(width: 44, height: 44) }
                            .disabled(blocked || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (pending.isEmpty || editing != nil))
                            .accessibilityLabel(editing == nil ? "Gönder" : "Düzenlemeyi gönder")
                    }
                }
                .buttonStyle(.borderless)
                .tint(ChatPalette.color(appearance))
                .padding(.horizontal, 7).padding(.vertical, 6)
                .background(AssistantTheme.panel, in: RoundedRectangle(cornerRadius: 27, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 27, style: .continuous).stroke(.white.opacity(0.11), lineWidth: 1).allowsHitTesting(false) }
                .shadow(color: .black.opacity(0.16), radius: 10, y: 4)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: 804)
        .frame(maxWidth: .infinity)
    }

    private var toolsMenu: some View {
        Menu {
            Toggle(isOn: $imageTool) { Label(ai.hasKey(.openai) ? "Görsel üretimi · onaylı" : "Görsel üretimi · OpenAI anahtarı gerekli", systemImage: "photo.badge.plus") }
            Toggle(isOn: $webTools) { Label("Web araması ve sayfa okuma", systemImage: "globe") }
            Toggle(isOn: $fileTools) { Label("Dosyalar ve proje sohbetleri", systemImage: "doc.text.magnifyingglass") }
            Toggle(isOn: $folderTools) { Label("Klasörler", systemImage: "folder") }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.body).frame(width: 44, height: 44)
                .accessibilityLabel(toolsLabel)
            .foregroundStyle(webTools || fileTools || folderTools || (imageTool && ai.hasKey(.openai)) ? AssistantTheme.accent : AssistantTheme.dim)
        }
        .disabled(runner.busy)
    }

    private var toolsLabel: String {
        let n = [webTools, fileTools, folderTools, imageTool && ai.hasKey(.openai)].filter { $0 }.count
        switch n {
        case 0: return "Hızlı araç ayarları"
        case 1: return webTools ? "Web" : (fileTools ? "Dosyalar" : (folderTools ? "Klasörler" : "Görsel"))
        default: return "Araçlar"
        }
    }

    // MARK: Eylemler

    private func send() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !blocked else { return }
        guard ai.isReady else { runner.status = ai.readinessHint; return }
        followsLatest = true
        if let id = editing {
            guard !text.isEmpty else { return }
            guard runner.edit(id, text: text) else { return }
            editing = nil
            prompt = ""
            return
        }
        guard !text.isEmpty || !pending.isEmpty else { return }
        guard runner.send(text, attachments: pending) != nil else { return }
        prompt = ""
        runner.draftFiles = []
        notice = ""
    }

    private func beginEdit(_ m: ChatMessage) {
        guard !blocked, m.role == "USER" else { return }
        guard prompt.isEmpty, pending.isEmpty, !voiceMode else {
            notice = "Düzenlemek için önce açık taslağı tamamla veya sesli sohbeti kapat."
            return
        }
        editing = m.id
        prompt = m.text
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty, !runner.importingMedia else { return }
        runner.importingMedia = true
        Task { @MainActor in
            defer { runner.importingMedia = false }
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else { notice = "Fotoğraf okunamadı."; continue }
                let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
                let type = item.supportedContentTypes.first(where: { $0.conforms(to: .movie) || $0.conforms(to: .image) })
                let video = type?.conforms(to: .movie) == true
                let ext = type?.preferredFilenameExtension ?? (video ? "mov" : "jpg")
                do { runner.attach(try FileStore.importData(data, name: (video ? "Video " : "Fotoğraf ") + f.string(from: Date()) + "." + ext), imported: true) }
                catch { notice = error.localizedDescription }
            }
            photoItems = []
        }
    }
}

private struct RecoveryCard: View {
    let reply: ChatMessage
    let save: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Yanıt kaydedilemedi", systemImage: "exclamationmark.icloud")
                .font(.headline).foregroundStyle(.orange)
            Text("Bu kopya uygulama açıkken tutulur. Kaydetmeyi tekrar denemek yeni bir API isteği göndermez.")
                .font(.footnote)
            Text(verbatim: reply.text).textSelection(.enabled)
            if let files = reply.attachments { AttachmentStrip(files: files) }
            if let tools = reply.tools { ToolChips(tools: tools) }
            ViewThatFits(in: .horizontal) {
                HStack { controls }.fixedSize()
                VStack(alignment: .leading) { controls }
            }
        }
        .padding(14).background(AssistantTheme.panel, in: RoundedRectangle(cornerRadius: 16))
    }
    @ViewBuilder private var controls: some View {
        Button("Kaydetmeyi dene", action: save).buttonStyle(.borderedProminent)
        Button("Kopyala") { UIPasteboard.general.string = reply.text }
        Button("Sil", role: .destructive, action: discard)
    }
}

// MARK: - Mesaj satırı

private struct MessageRow: View {
    let message: ChatMessage
    let isLastAI: Bool
    let busy: Bool
    var onEdit: () -> Void
    var onRetry: () -> Void
    var onDelete: () -> Void
    var interfaceActive: Bool
    var onInterfaceDraft: (String, InterfaceDraft) -> Void
    var onInterfaceSend: (String, String, InterfaceDraft) -> Bool
    @State private var copied = false
    @State private var exportSheet = false
    @AppStorage("chat.appearance") private var appearance = "Okyanus"
    @ObservedObject private var speaker = Speaker.shared

    private var isUser: Bool { message.role == "USER" }

    var body: some View {
        VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
            HStack {
                if isUser { Spacer(minLength: 34) }
                VStack(alignment: .leading, spacing: 8) {
                    if let tools = message.tools, !tools.isEmpty { ToolChips(tools: tools) }
                    if let files = message.attachments, !files.isEmpty {
                        if isUser { AttachmentStrip(files: files) }
                        else {
                            ForEach(files) { file in
                                if file.kind == .image { ChatPicture(file: file) }
                                else { FileRow(attachment: file) }
                            }
                        }
                    }
                    if !message.text.isEmpty {
                        if isUser {
                            if let summary = InterfaceSubmissionSummary.parse(message.text) {
                                VStack(alignment: .leading, spacing: 7) {
                                    Label(summary.action, systemImage: "checkmark.circle").font(.subheadline.weight(.semibold))
                                    ForEach(Array(summary.lines.enumerated()), id: \.offset) { _, line in
                                        Text(verbatim: line).font(.footnote).fixedSize(horizontal: false, vertical: true)
                                    }
                                    DisclosureGroup("Ham gönderim") {
                                        Text(verbatim: message.text).font(.caption.monospaced()).textSelection(.enabled)
                                    }.font(.caption).foregroundStyle(AssistantTheme.dim)
                                }
                            } else {
                                Text(verbatim: message.text).lineSpacing(3).textSelection(.enabled)
                            }
                        } else {
                            AssistantMessageContent(text: message.text, sourceID: message.id, active: interfaceActive, drafts: message.interfaceDrafts ?? [:],
                                                    onDraft: onInterfaceDraft, onSend: onInterfaceSend)
                        }
                    }
                }
                .padding(.horizontal, isUser ? 17 : 0).padding(.vertical, isUser ? 12 : 2)
                .frame(maxWidth: isUser ? nil : .infinity, alignment: .leading)
                .background(isUser ? ChatPalette.color(appearance).opacity(0.17) : Color.clear, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            }
            if isUser {
                Menu {
                    Button { UIPasteboard.general.string = message.text } label: { Label("Kopyala", systemImage: "doc.on.doc") }
                    Button(action: onEdit) { Label("Düzenle", systemImage: "pencil") }.disabled(busy)
                    Button { exportSheet = true } label: { Label("Dışa aktar", systemImage: "square.and.arrow.up") }
                    Button(role: .destructive, action: onDelete) { Label("Mesajı sil", systemImage: "trash") }.disabled(busy)
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 32).contentShape(Rectangle())
                }
                .foregroundStyle(AssistantTheme.dim)
                .accessibilityLabel("Mesaj seçenekleri")
            } else {
                actions
            }
        }
        .sheet(isPresented: $exportSheet) { ArtifactExportSheet(initialName: "Mesaj", content: message.text) }
    }

    private var actions: some View {
        HStack(spacing: 16) {
            Button {
                UIPasteboard.general.string = message.text
                copied = true
                Task { try? await Task.sleep(nanoseconds: 1_500_000_000); copied = false }
            } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                .accessibilityLabel("Kopyala")
            if !isUser {
                Button { speaker.toggle(id: message.id, text: message.text) } label: {
                    Image(systemName: speaker.speaking == message.id ? "stop.circle" : "speaker.wave.2")
                }
                .accessibilityLabel("Sesli oku")
            }
            if isLastAI {
                Button(action: onRetry) { Image(systemName: "arrow.clockwise") }
                    .disabled(busy).accessibilityLabel("Yeniden üret")
            }
            Menu {
                if let model = message.model { Text(model) }
                Button { exportSheet = true } label: { Label("Dışa aktar", systemImage: "square.and.arrow.up") }
                Button(role: .destructive, action: onDelete) { Label("Mesajı sil", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis") }
                .disabled(busy)
        }
        .font(.footnote)
        .buttonStyle(.borderless)
        .foregroundStyle(AssistantTheme.dim)
        .padding(.horizontal, 6)
    }
}

// MARK: - Araç etkinliği

struct ToolChips: View {
    let tools: [ToolRecord]
    @State private var expanded = false

    var body: some View {
        if tools.count < 2 {
            details
        } else {
            let running = tools.filter { $0.running }.count
            let failed = tools.filter { ($0.failed || $0.result.isEmpty) && !$0.running }.count
            DisclosureGroup(isExpanded: $expanded) {
                details.padding(.top, 6)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(tools.count) araç işlemi", systemImage: "wrench.and.screwdriver")
                        .font(.subheadline.weight(.medium))
                    if running > 0 { Text("\(running) işlem sürüyor").font(.caption) }
                    if failed > 0 {
                        Text("\(failed) sonuç doğrulanamadı").foregroundStyle(.orange).font(.caption)
                    } else if running == 0 {
                        Text("Araç yanıtları alındı").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12).background(AssistantTheme.panel, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(tools) { t in
                let info = AssistantTools.title(for: t.name)
                DisclosureGroup {
                    Text(t.result.isEmpty ? (t.running ? "Çalışıyor…" : "Sonuç yok") : t.result)
                        .font(.caption.monospaced()).foregroundStyle(AssistantTheme.dim)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: info.icon)
                        Text(t.summary.isEmpty ? info.label : "\(info.label) · \(t.summary)").lineLimit(1)
                        if t.running { ProgressView().controlSize(.mini) }
                        else if t.failed { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                        else if t.result.isEmpty { Image(systemName: "questionmark.circle").foregroundStyle(.orange) }
                        else { Image(systemName: "arrow.turn.down.left").accessibilityLabel("Araç yanıt verdi") }
                    }
                    .font(.caption)
                }
                .tint(AssistantTheme.dim)
            }
        }
    }
}

// MARK: - Ekler

struct AttachmentStrip: View {
    let files: [Attachment]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(files) { a in
                    if let image = FileStore.thumbnail(for: a) {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: 120, height: 120).clipShape(RoundedRectangle(cornerRadius: 10))
                    } else {
                        FileRow(attachment: a)
                    }
                }
            }
        }
    }
}

struct AttachmentChip: View {
    let attachment: Attachment
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            if let image = FileStore.thumbnail(for: attachment) {
                Image(uiImage: image).resizable().scaledToFill().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: attachment.kind == .pdf ? "doc.richtext" : "doc.text")
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(attachment.name).font(.footnote).lineLimit(1)
                Text(FileStore.sizeText(attachment.size)).font(.caption2).foregroundStyle(.secondary)
            }
            if let onRemove {
                Button(action: onRemove) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: - Sohbet dosyaları

struct FileRow: View {
    let attachment: Attachment
    var onSave: ((Attachment) -> Bool)? = nil
    @State private var detail = false

    var body: some View {
        Button { detail = true } label: {
        HStack(spacing: 10) {
            Image(systemName: attachment.kind == .pdf ? "doc.richtext" : attachment.kind == .image ? "photo" : "doc.text")
                .foregroundStyle(AssistantTheme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(attachment.name).lineLimit(1)
                Text(FileStore.sizeText(attachment.size)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption)
        }
        }.buttonStyle(.plain)
        .sheet(isPresented: $detail) { ArtifactDetail(file: attachment, onSave: onSave) }
    }
}

/// Yalnız bu sohbetin bağlamındaki dosyalar. Projeden gelenler yalnız gösterilir.
struct ChatFilesSheet: View {
    let conversationID: UUID
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var error = ""

    private var conversation: Conversation? { library.conversation(conversationID) }
    private var project: Project? { conversation?.projectID.flatMap { library.project($0) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(conversation?.files ?? []) { a in FileRow(attachment: a, onSave: { file in
                        guard !(library.conversation(conversationID)?.files.contains(where: { $0.name.lowercased() == file.name.lowercased() }) ?? true) else { return false }
                        library.update(conversationID) { $0.files.append(file) }
                        return library.conversation(conversationID)?.files.contains(where: { $0.id == file.id }) == true
                    }) }
                        .onDelete { offsets in
                            let files = conversation?.files ?? []
                            let removed = offsets.map { files[$0] }
                            library.update(conversationID) { c in c.files.removeAll { f in removed.contains { $0.id == f.id } } }
                        }
                    Button { importing = true } label: { Label("Dosya ekle", systemImage: "plus") }
                } header: {
                    Text("Bu sohbetin dosyaları")
                } footer: {
                    Text("Küçük metin dosyaları doğrudan bağlama girer; PDF ve büyük dosyaları asistan gerektiğinde kendisi okur. Görseller için mesaja ekle.")
                }
                if !error.isEmpty { Section { Text(error).foregroundStyle(.orange) } }
                if let project, !project.files.isEmpty {
                    Section("\(project.name) projesinden") {
                        ForEach(project.files) { a in FileRow(attachment: a) }
                    }
                }
            }
            .navigationTitle("Sohbet dosyaları")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                error = ""
                switch result {
                case .success(let urls):
                    for url in urls {
                        do {
                            let a = try FileStore.importFile(from: url)
                            if a.kind == .image || a.kind == .video || a.kind == .audio { error = "Görseller bağlam dosyası olamaz; mesaja ekle."; continue }
                            library.update(conversationID) { $0.files.append(a) }
                        } catch { self.error = error.localizedDescription }
                    }
                case .failure(let e):
                    error = e.localizedDescription
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}


private struct ChatPicture: View {
    let file: Attachment
    @State private var preview: UIImage?
    @State private var full = false
    @State private var details = false
    @State private var zoom: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let preview {
                Button { full = true } label: {
                    Image(uiImage: preview).resizable().scaledToFit()
                        .frame(maxWidth: 560, maxHeight: 520)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain).accessibilityLabel("Görseli büyüt")
            }
            Button { details = true } label: {
                Label("Orijinali aç ve paylaş", systemImage: "square.and.arrow.up").font(.subheadline)
            }
        }
        .task(id: file.id) { preview = FileStore.thumbnail(for: file) }
        .sheet(isPresented: $details) { ArtifactDetail(file: file, onSave: nil) }
        .fullScreenCover(isPresented: $full, onDismiss: { zoom = 1 }) {
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                if let preview {
                    GeometryReader { geo in
                        ScrollView([.horizontal, .vertical]) {
                            Image(uiImage: preview).resizable().scaledToFit()
                                .frame(width: geo.size.width * zoom, height: geo.size.height * zoom)
                                .onTapGesture(count: 2) { zoom = zoom == 1 ? 2 : 1 }
                        }
                    }
                }
                Button { full = false } label: {
                    Image(systemName: "xmark.circle.fill").font(.largeTitle).foregroundStyle(.white, .gray).padding()
                }.accessibilityLabel("Kapat")
            }
        }
    }
}

private struct ChatInspector: View {
    let chatID: UUID
    @ObservedObject var runner: ChatRunner
    let personal: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var names: [String] = []
    @State private var usage = ""
    @State private var plan: AgentPlan?
    @State private var issue: String?

    private var canDraft: Bool {
        !runner.busy && runner.draftText.isEmpty && runner.draftFiles.isEmpty &&
        runner.editingID == nil && names.contains("task_plan_read")
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Son görev") {
                    if let issue {
                        Text(issue).foregroundStyle(.orange)
                    } else if let plan {
                        Text(plan.title).font(.headline)
                        let done = plan.steps.filter { $0.state == "done" }.count
                        ProgressView(value: Double(done), total: Double(max(plan.steps.count, 1)))
                        Text("\(done)/\(plan.steps.count) adım · Modelin son kaydı").font(.caption)
                        ForEach(plan.steps) { step in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(step.title)
                                Text(status(step.state)).font(.caption).bold()
                                if !step.note.isEmpty { Text(step.note).font(.footnote).foregroundStyle(.secondary) }
                            }
                        }
                        if plan.state == "open" {
                            Button("Devam mesajı hazırla") { prepare(plan) }.disabled(!canDraft)
                            Text(canDraft ? "Taslağı sen gönderirsin. İşlemler için ayrıca onay gerekir." : "Görev okuma aracı açık, sohbet boşta ve mesaj alanı boş olmalı.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Text(plan.state == "done" ? "Tamamlandı olarak kaydedildi" : "İptal edildi")
                        }
                    } else {
                        Text("Bu sohbette kayıtlı plan yok.").foregroundStyle(.secondary)
                    }
                }
                Section("Bu sohbetin API kullanımı") {
                    DisclosureGroup("Kayıtlı çağrılar") {
                        Text(verbatim: usage).font(.footnote).textSelection(.enabled)
                        Text("Son 10.000 uygulama kaydıyla sınırlı. Kesilen çağrılar eksik olabilir. Fatura tutarını göstermez.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Sonraki mesaj · \(Set(names).count) araç") {
                    Label(personal ? "Kişisel bağlama izin var" : "Kişisel bağlam kapalı", systemImage: "brain")
                    Text("Liste ayarları yansıtır. Bağlantılar ve hesap izinleri sınanmadı.").font(.footnote)
                    ForEach(CapabilityCore.inventory(names)) { group in
                        if group.active.isEmpty {
                            Text(group.title + " · Kapalı").foregroundStyle(.secondary)
                        } else {
                            DisclosureGroup("\(group.title) · \(group.active.count)") {
                                ForEach(group.active, id: \.self) { name in
                                    Text(name).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Araçlar ve görev")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Yenile") { reload() } }
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
            }
            .onAppear { reload() }
            .onChange(of: runner.busy) { _, _ in reload() }
        }
    }

    private func reload() {
        names = runner.nextToolNames()
        let rows = AssistantAI.engine.usageEvents.filter { $0.chatID == chatID }
        usage = rows.isEmpty ? "Kayıt yok." : AIUsageEvent.report(rows)
        issue = nil
        do { plan = try TaskJournal.plans(chatID).last }
        catch { plan = nil; issue = "Plan okunamadı. \(error.localizedDescription)" }
    }

    private func prepare(_ selected: AgentPlan) {
        reload()
        guard canDraft, let plan, plan.id == selected.id, plan.state == "open",
              plan.updated == selected.updated else { return }
        runner.draftText = "Önce task_plan_read ile \(plan.id.uuidString) kimlikli açık planı kontrol et. Plan değişmişse dur ve bildir. Önceki dış işlemlerin sonucunu doğrula, belirsiz işlemleri tekrarlama. İlk eksik adımdan devam et. Bu mesaj yeni bir işlem onayı vermiyor."
        dismiss()
    }

    private func status(_ state: String) -> String {
        switch state {
        case "done": return "Tamamlandı"
        case "running": return "Başlatıldı"
        case "blocked": return "Engel var"
        default: return "Bekliyor"
        }
    }
}
