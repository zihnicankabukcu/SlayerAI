import SwiftUI
import SlayerKit

@main
struct AssistantApp: App {
    var body: some Scene {
        WindowGroup { ChatView() }
    }
}

private enum AssistantTheme {
    static let background = Color(red: 0.035, green: 0.040, blue: 0.050)
    static let surface = Color(red: 0.075, green: 0.082, blue: 0.098)
    static let userBubble = Color(red: 0.10, green: 0.20, blue: 0.26)
    static let accent = Color(red: 0.38, green: 0.86, blue: 1.0)
    static let dim = Color(red: 0.55, green: 0.58, blue: 0.62)
}

struct ChatView: View {
    @StateObject private var chat = ChatStore()
    @ObservedObject private var ai = AssistantAI.engine
    @State private var prompt = ""
    @State private var settingsOpen = false
    @State private var confirmClear = false
    @State private var loaded = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                AssistantTheme.background.ignoresSafeArea()
                VStack(spacing: 0) {
                    messageList
                    inputBar
                }
            }
            .navigationTitle("SLAYER AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { modelMenu }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { confirmClear = true } label: { Image(systemName: "trash") }
                        .disabled(chat.busy || chat.messages.isEmpty)
                        .accessibilityLabel("Geçmişi sil")
                    Button { settingsOpen = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Ayarlar")
                }
            }
            .confirmationDialog("Tüm sohbet geçmişi kalıcı olarak silinsin mi?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Geçmişi sil", role: .destructive) { chat.clearHistory() }
                Button("Vazgeç", role: .cancel) {}
            }
            .sheet(isPresented: $settingsOpen) { settingsSheet }
        }
        .tint(AssistantTheme.accent)
        .preferredColorScheme(.dark)
        .task { if !loaded { loaded = true; chat.load(); await ai.refreshCatalogsIfNeeded() } }
    }

    private var modelMenu: some View {
        Menu {
            Picker("Sağlayıcı", selection: $ai.settings.provider) {
                ForEach(AIProvider.allCases) { p in
                    Text(ai.hasKey(p) ? p.title : "\(p.title) · anahtar yok").tag(p)
                }
            }
            let list = ai.catalog(for: ai.provider)
            if !list.isEmpty {
                Picker("Model", selection: Binding(get: { ai.model }, set: { ai.setModel($0) })) {
                    ForEach(list.contains(ai.model) || ai.model.isEmpty ? list : [ai.model] + list, id: \.self) { Text($0).tag($0) }
                }
            }
            Button { settingsOpen = true } label: { Label("Yapay zekâ ayarları", systemImage: "slider.horizontal.3") }
        } label: {
            HStack(spacing: 6) {
                Circle().fill(ai.isReady ? Color.green : Color.orange).frame(width: 7, height: 7)
                Text(ai.isReady ? ai.model : "\(ai.provider.title) hazır değil").font(.footnote.monospaced()).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
        }
        .disabled(chat.busy)
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if chat.messages.isEmpty && !chat.busy { emptyState }
                    ForEach(chat.messages) { m in bubble(m.role, m.text, model: m.model).id(m.id) }
                    if chat.busy {
                        if chat.streaming.isEmpty {
                            HStack(spacing: 8) { ProgressView(); Text("\(ai.model) düşünüyor…").font(.footnote).foregroundStyle(AssistantTheme.dim) }
                        } else {
                            bubble("AI", chat.streaming, model: ai.model)
                        }
                    }
                    if !chat.status.isEmpty {
                        Text(chat.status).font(.footnote).foregroundStyle(chat.status.contains("hata") || chat.status.contains("değil") ? .orange : AssistantTheme.dim)
                    }
                    Color.clear.frame(height: 1).id("END")
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .frame(maxWidth: 860)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.messages.count) { _, _ in withAnimation { proxy.scrollTo("END", anchor: .bottom) } }
            .onChange(of: chat.streaming) { _, _ in proxy.scrollTo("END", anchor: .bottom) }
            .onAppear { proxy.scrollTo("END", anchor: .bottom) }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SLAYER AI").font(.system(size: 34, weight: .heavy, design: .monospaced)).foregroundStyle(AssistantTheme.accent)
            Text(ai.isReady ? "\(ai.provider.title) · \(ai.model) hazır. Ne konuşuyoruz?" : ai.readinessHint)
                .foregroundStyle(ai.isReady ? AssistantTheme.dim : .orange)
            if !ai.isReady { Button("Ayarları aç") { settingsOpen = true }.buttonStyle(.borderedProminent) }
        }
        .padding(.top, 60)
    }

    private func bubble(_ role: String, _ text: String, model: String?) -> some View {
        let user = role == "USER"
        return HStack {
            if user { Spacer(minLength: 60) }
            VStack(alignment: .leading, spacing: 6) {
                if !user {
                    Text((model ?? "SLAYER AI").uppercased()).font(.caption2.monospaced().bold()).foregroundStyle(AssistantTheme.accent)
                }
                Text(markdown(text)).textSelection(.enabled).lineSpacing(4)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .background(user ? AssistantTheme.userBubble : AssistantTheme.surface, in: RoundedRectangle(cornerRadius: 16))
            if !user { Spacer(minLength: 30) }
        }
    }

    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Mesaj yaz…", text: $prompt, axis: .vertical)
                .lineLimit(1...8)
                .focused($inputFocused)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(AssistantTheme.surface, in: RoundedRectangle(cornerRadius: 20))
                .onSubmit(send)
            if chat.busy {
                Button { chat.stop() } label: { Image(systemName: "stop.circle.fill").font(.system(size: 34)) }
                    .tint(.red).accessibilityLabel("Durdur")
            } else {
                Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 34)) }
                    .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Gönder")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }

    private func send() {
        let input = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !chat.busy, !input.isEmpty else { return }
        prompt = ""
        chat.send(input)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form { AIEngineSettingsSections(engine: ai) }
                .navigationTitle("SLAYER AI · Ayarlar")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { settingsOpen = false } } }
        }
        .preferredColorScheme(.dark)
    }
}
