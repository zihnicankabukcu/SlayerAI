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
    @AppStorage(ToolSettings.webKey) private var webTools = true
    @AppStorage(ToolSettings.filesKey) private var fileTools = true
    @AppStorage(ToolSettings.foldersKey) private var folderTools = true

    @State private var prompt = ""
    @State private var pending: [Attachment] = []
    @State private var editing: UUID?
    @State private var importing = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var filesSheet = false
    @State private var exportSheet = false
    @State private var mediaSheet = false
    @State private var notice = ""

    private var conversation: Conversation? { library.conversation(conversationID) }
    private var messages: [ChatMessage] { conversation?.messages ?? [] }

    var body: some View {
        ZStack {
            AssistantTheme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                messageList
                inputBar
            }
        }
        .navigationTitle(conversation?.title ?? "Sohbet")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    library.update(conversationID) { $0.personalContext = ($0.personalContext == false) }
                } label: {
                    Image(systemName: conversation?.personalContext == false ? "brain.head.profile" : "brain")
                        .foregroundStyle(conversation?.personalContext == false ? .orange : AssistantTheme.accent)
                }
                .disabled(runner.busy)
                .accessibilityLabel(conversation?.personalContext == false ? "Kişisel bağlamı aç" : "Kişisel bağlamı kapat")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { filesSheet = true } label: {
                    let count = (conversation?.files.count ?? 0)
                    Image(systemName: count > 0 ? "doc.on.doc.fill" : "doc.on.doc")
                }
                .accessibilityLabel("Sohbet dosyaları")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { exportSheet = true } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Sohbeti dışa aktar")
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                for url in urls {
                    do { pending.append(try FileStore.importFile(from: url)) }
                    catch { notice = error.localizedDescription }
                }
            case .failure(let error):
                notice = error.localizedDescription
            }
        }
        .onChange(of: photoItems) { _, items in loadPhotos(items) }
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
        .sheet(isPresented: $mediaSheet) { NavigationStack { MediaLibraryView(onAttach: { a in pending.append(a); mediaSheet = false }) } }
    }

    // MARK: Mesaj listesi

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if messages.isEmpty && !runner.busy { emptyState }
                    ForEach(messages) { m in
                        MessageRow(
                            message: m,
                            isLastAI: m.id == messages.last?.id && m.role == "AI",
                            busy: runner.busy,
                            onEdit: { beginEdit(m) },
                            onRetry: { runner.retry() },
                            onDelete: { runner.deleteMessage(m.id) },
                            interfaceActive: m.role == "AI" && m.id == messages.last?.id && !m.text.hasSuffix(" [durduruldu]") && !runner.busy && editing == nil && pending.isEmpty,
                            onInterfaceDraft: { panel, draft in runner.saveInterfaceDraft(messageID: m.id, panelID: panel, draft: draft) },
                            onInterfaceSend: { panel, action, draft in
                                guard editing == nil, pending.isEmpty else { return false }
                                return runner.submitInterface(messageID: m.id, panelID: panel, actionID: action, draft: draft)
                            })
                        .id(m.id)
                    }
                    if runner.busy { liveSection }
                    if !runner.busy && messages.last?.role == "USER" { retryRow }
                    if !runner.status.isEmpty && !runner.busy {
                        Text(runner.status).font(.footnote)
                            .foregroundStyle(runner.status.contains("hata") || runner.status.contains("değil") || runner.status.contains("yok") ? .orange : AssistantTheme.dim)
                    }
                    Color.clear.frame(height: 1).id("END")
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .frame(maxWidth: 860)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: messages.count) { _, _ in withAnimation { proxy.scrollTo("END", anchor: .bottom) } }
            .onChange(of: runner.streaming) { _, _ in proxy.scrollTo("END", anchor: .bottom) }
            .onChange(of: runner.liveTools.count) { _, _ in proxy.scrollTo("END", anchor: .bottom) }
            .onAppear { proxy.scrollTo("END", anchor: .bottom) }
        }
    }

    @ViewBuilder private var liveSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ai.model.uppercased()).font(.caption2.monospaced().bold()).foregroundStyle(AssistantTheme.accent)
            if !runner.liveTools.isEmpty { ToolChips(tools: runner.liveTools) }
            if runner.streaming.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(runner.liveTools.contains { $0.running } ? "Araç çalışıyor…" : "\(ai.model) düşünüyor…")
                        .font(.footnote).foregroundStyle(AssistantTheme.dim)
                }
            } else {
                AssistantMessageContent(text: runner.streaming, streaming: true)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(AssistantTheme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private var retryRow: some View {
        HStack(spacing: 10) {
            Text("Bu mesaja yanıt yok.").font(.footnote).foregroundStyle(AssistantTheme.dim)
            Button("Tekrar dene") { runner.retry() }.buttonStyle(.bordered)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SLAYER AI").font(.system(size: 34, weight: .heavy, design: .monospaced)).foregroundStyle(AssistantTheme.accent)
            Text(ai.isReady ? "\(ai.provider.title) · \(ai.model) hazır. Ne konuşuyoruz?" : ai.readinessHint)
                .foregroundStyle(ai.isReady ? AssistantTheme.dim : .orange)
            if !ai.isReady { Button("Ayarları aç") { app.settingsOpen = true }.buttonStyle(.borderedProminent) }
        }
        .padding(.top, 60)
    }

    // MARK: Giriş çubuğu

    private var inputBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ModelMenu(disabled: runner.busy)
                Spacer()
                toolsMenu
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
                                pending.removeAll { $0.id == a.id }
                                FileStore.remove([a])
                            })
                        }
                    }
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                Button { importing = true } label: { Image(systemName: "paperclip").font(.system(size: 22)) }
                    .disabled(editing != nil || runner.busy).accessibilityLabel("Dosya ekle")
                Button { mediaSheet = true } label: { Image(systemName: "photo.on.rectangle.angled").font(.system(size: 21)) }
                    .disabled(editing != nil || runner.busy).accessibilityLabel("Arşivden ekle")
                PhotosPicker(selection: $photoItems, maxSelectionCount: 6, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
                    Image(systemName: "photo").font(.system(size: 21))
                }
                .disabled(editing != nil || runner.busy).accessibilityLabel("Fotoğraf veya video ekle")

                TextField("Mesaj yaz…", text: $prompt, axis: .vertical)
                    .lineLimit(1...8)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(AssistantTheme.surface, in: RoundedRectangle(cornerRadius: 20))
                    .onSubmit(send)
                if runner.busy {
                    Button { runner.stop() } label: { Image(systemName: "stop.circle.fill").font(.system(size: 34)) }
                        .tint(.red).accessibilityLabel("Durdur")
                } else {
                    Button(action: send) { Image(systemName: editing == nil ? "arrow.up.circle.fill" : "checkmark.circle.fill").font(.system(size: 34)) }
                        .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (pending.isEmpty || editing != nil))
                        .accessibilityLabel(editing == nil ? "Gönder" : "Düzenlemeyi gönder")
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }

    private var toolsMenu: some View {
        Menu {
            Toggle(isOn: $webTools) { Label("Web araması ve sayfa okuma", systemImage: "globe") }
            Toggle(isOn: $fileTools) { Label("Dosyalar ve proje sohbetleri", systemImage: "doc.text.magnifyingglass") }
            Toggle(isOn: $folderTools) { Label("Klasörler", systemImage: "folder") }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "wrench.and.screwdriver")
                Text(toolsLabel).font(.footnote)
            }
            .foregroundStyle(webTools || fileTools || folderTools ? AssistantTheme.accent : AssistantTheme.dim)
        }
        .disabled(runner.busy)
    }

    private var toolsLabel: String {
        let n = [webTools, fileTools, folderTools].filter { $0 }.count
        switch n {
        case 0: return "Araç yok"
        case 1: return webTools ? "Web" : (fileTools ? "Dosyalar" : "Klasörler")
        default: return "Araçlar"
        }
    }

    // MARK: Eylemler

    private func send() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !runner.busy else { return }
        guard ai.isReady else { runner.status = ai.readinessHint; return }
        if let id = editing {
            guard !text.isEmpty else { return }
            runner.edit(id, text: text)
            editing = nil
            prompt = ""
            return
        }
        guard !text.isEmpty || !pending.isEmpty else { return }
        runner.send(text, attachments: pending)
        prompt = ""
        pending = []
        notice = ""
    }

    private func beginEdit(_ m: ChatMessage) {
        guard !runner.busy, m.role == "USER" else { return }
        editing = m.id
        prompt = m.text
        pending = []
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        Task {
            for item in items {
                guard let data = try? await item.loadTransferable(type: Data.self) else { notice = "Fotoğraf okunamadı."; continue }
                let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
                let type = item.supportedContentTypes.first(where: { $0.conforms(to: .movie) || $0.conforms(to: .image) })
                let video = type?.conforms(to: .movie) == true
                let ext = type?.preferredFilenameExtension ?? (video ? "mov" : "jpg")
                do { pending.append(try FileStore.importData(data, name: (video ? "Video " : "Fotoğraf ") + f.string(from: Date()) + "." + ext)) }
                catch { notice = error.localizedDescription }
            }
            photoItems = []
        }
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
    @ObservedObject private var speaker = Speaker.shared

    private var isUser: Bool { message.role == "USER" }

    var body: some View {
        VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
            HStack {
                if isUser { Spacer(minLength: 60) }
                VStack(alignment: .leading, spacing: 8) {
                    if !isUser {
                        Text((message.model ?? "SLAYER AI").uppercased()).font(.caption2.monospaced().bold()).foregroundStyle(AssistantTheme.accent)
                    }
                    if let tools = message.tools, !tools.isEmpty { ToolChips(tools: tools) }
                    if let files = message.attachments, !files.isEmpty { AttachmentStrip(files: files) }
                    if !message.text.isEmpty {
                        if isUser {
                            Text(verbatim: message.text).lineSpacing(4).textSelection(.enabled)
                        } else {
                            AssistantMessageContent(text: message.text, sourceID: message.id, active: interfaceActive, drafts: message.interfaceDrafts ?? [:],
                                                    onDraft: onInterfaceDraft, onSend: onInterfaceSend)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(isUser ? AssistantTheme.userBubble : AssistantTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                if !isUser { Spacer(minLength: 30) }
            }
            actions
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
            if isUser {
                Button(action: onEdit) { Image(systemName: "pencil") }
                    .disabled(busy).accessibilityLabel("Düzenle")
            }
            if isLastAI {
                Button(action: onRetry) { Image(systemName: "arrow.clockwise") }
                    .disabled(busy).accessibilityLabel("Yeniden üret")
            }
            Menu {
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

    var body: some View {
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
                        else { Image(systemName: "checkmark").foregroundStyle(.green) }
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
                            FileStore.remove(removed)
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
                            if a.kind == .image || a.kind == .video || a.kind == .audio { FileStore.remove([a]); error = "Görseller bağlam dosyası olamaz; mesaja ekle."; continue }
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

