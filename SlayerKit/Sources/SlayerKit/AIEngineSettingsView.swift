import SwiftUI

/// İki uygulamanın da ayar ekranına gömdüğü yapay zekâ bölümleri (bir `Form` içinde kullanılır).
public struct AIEngineSettingsSections: View {
    @ObservedObject var engine: AIEngine
    @State private var keyDraft = ""
    @State private var testResult = ""
    @State private var testing = false
    @State private var deleteKey: AIProvider?

    public init(engine: AIEngine) { self.engine = engine }

    private var p: AIProvider { engine.provider }

    public var body: some View {
        Group {
            Section {
                Picker("Sağlayıcı", selection: $engine.settings.provider) {
                    ForEach(AIProvider.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .disabled(testing)
                .onChange(of: p) { _ in keyDraft = ""; testResult = "" }
                .onChange(of: engine.model) { _ in testResult = "" }
                if p.isGateway {
                    Label("Sohbet geçmişi, etkin kişisel bağlam ve ekler seçtiğin sağlayıcıya gönderilebilir. Model ve hesap planına göre ücret çıkabilir.", systemImage: "hand.raised")
                        .font(.footnote).foregroundStyle(.secondary)
                    if p == .oneAI { Text("Ücretsiz tarayıcı kotası API kullanımını kapsamıyor.").font(.footnote) }
                    if p == .inferway { Text("Sadece ücretsiz kota için Inferway’de anahtarın harcama sınırını Free tier only olarak ayarla.").font(.footnote) }
                }
            } header: {
                Text("Yapay zekâ")
            } footer: {
                Text("Her sağlayıcının anahtarı ve model seçimi ayrı saklanır; istediğin an aralarında geçebilirsin.")
            }

            Section {
                if engine.hasKey(p) {
                    Label("Anahtar kayıtlı", systemImage: "key.fill").foregroundStyle(.green)
                }
                SecureField(engine.hasKey(p) ? "Değiştirmek için yeni anahtar yapıştır" : "API anahtarını yapıştır", text: $keyDraft)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                HStack {
                    Button("Kaydet") { if engine.setKey(keyDraft, for: p) { keyDraft = "" } else { testResult = engine.status } }
                        .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    Spacer()
                    if engine.hasKey(p) {
                        Button("Anahtarı sil", role: .destructive) { deleteKey = p }
                            .alert("API anahtarı silinsin mi?", isPresented: Binding(get: { deleteKey != nil }, set: { if !$0 { deleteKey = nil } }), presenting: deleteKey) { target in
                                Button("Sil", role: .destructive) { engine.setKey("", for: target); testResult = engine.status }
                                Button("Vazgeç", role: .cancel) {}
                            } message: { target in Text(target.title + " anahtarı bu cihazdan kaldırılacak.") }
                    }
                }
                .buttonStyle(.borderless)
                Link(destination: p.keyPage) { Label(p.isGateway ? "\(p.company) API rehberi" : "\(p.company) anahtar sayfasını aç", systemImage: "arrow.up.right.square") }
            } header: {
                Text("\(p.company) API anahtarı")
            } footer: {
                Text("Anahtar yalnızca bu cihazın Keychain'inde saklanır; hiçbir dosyaya ya da GitHub'a yazılmaz.")
            }

            Section {
                let list = engine.catalog(for: p)
                if p == .inferway {
                    Button { engine.setModel(AIProvider.inferwayQwen) } label: {
                        Label("Qwen 4 35B Uncensored", systemImage: engine.model == AIProvider.inferwayQwen ? "checkmark.circle.fill" : "circle")
                    }
                }
                if list.isEmpty {
                    Text(engine.hasKey(p) ? "Model listesi henüz çekilmedi." : "Önce anahtarı kaydet; model listesi otomatik gelir.")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Ana model", selection: Binding(get: { engine.model }, set: { engine.setModel($0) })) {
                        if engine.model.isEmpty { Text("Model seç").tag("") }
                        ForEach(options(list, including: engine.model), id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Yardımcı model", selection: Binding(get: { engine.settings.utilityModels[p.rawValue] ?? "" },
                                                               set: { engine.setUtilityModel($0) })) {
                        Text("Ana modelle aynı").tag("")
                        ForEach(options(list, including: engine.settings.utilityModels[p.rawValue] ?? ""), id: \.self) { Text($0).tag($0) }
                    }
                }
                TextField("Model adını elle yaz", text: Binding(get: { engine.settings.models[p.rawValue] ?? "" }, set: { engine.setModel($0) }))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                    Task { await engine.fetchModels() }
                } label: {
                    Label(engine.loadingModels ? "Yükleniyor…" : "Model listesini yenile", systemImage: "arrow.clockwise")
                }
                .disabled(!engine.hasKey(p) || engine.loadingModels)
                if p.isGateway && !engine.model.isEmpty {
                    Toggle("Bu modelde araçları kullan", isOn: $engine.toolsEnabled)
                    Text("Yalnızca araç çağrılarını destekleyen modellerde aç. Araç sonuçları da sağlayıcıya gider.").font(.caption).foregroundStyle(.secondary)
                }
                if !engine.reasoningLevels.isEmpty {
                    Picker("Düşünme eforu", selection: Binding(get: { engine.reasoningSelection }, set: { engine.setReasoningEffort($0) })) {
                        Text("Otomatik").tag("auto")
                        ForEach(engine.reasoningLevels, id: \.self) { Text(AIEngine.effortTitle($0)).tag($0) }
                    }
                } else {
                    LabeledContent("Düşünme eforu", value: "Otomatik")
                }
            } header: {
                Text("Model")
            } footer: {
                Text("Yardımcı model; seçenek çıkarma, özet gibi küçük işleri daha ucuza yapar.")
            }

            Section {
                Button(testing ? "Test ediliyor…" : "Bağlantıyı test et") {
                    testing = true; testResult = ""
                    let tested = p
                    let model = engine.model
                    Task {
                        let result = await engine.testConnection()
                        if tested == p && model == engine.model { testResult = result }
                        testing = false
                    }
                }
                .disabled(!engine.isReady || testing)
                if !testResult.isEmpty {
                    Text(testResult).font(.caption).foregroundStyle(testResult.hasPrefix("✓") ? .green : .orange)
                }
                LabeledContent("Bu ay", value: "\(engine.usage.requests) istek · \(engine.usage.input / 1000)K girdi · \(engine.usage.output / 1000)K çıktı · \(engine.usage.cached / 1000)K önbellek")
                Button("Sayacı sıfırla", role: .destructive) { engine.resetUsage() }
                if !engine.status.isEmpty { Text(engine.status).font(.caption).foregroundStyle(.secondary) }
            } header: {
                Text("Bağlantı ve kullanım")
            } footer: {
                Text("Gerçek ücret sağlayıcının faturalandırma sayfasında görünür.")
            }
        }
    }

    private func options(_ list: [String], including current: String) -> [String] {
        current.isEmpty || list.contains(current) ? list : [current] + list
    }
}
