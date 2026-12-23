import SwiftUI

struct PassageSearch: View {
    @ObservedObject var runner: ChatRunner
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    let chatID: UUID
    @State private var query = ""
    @State private var scope = "all"
    @State private var results: [ResultRow] = []
    @State private var scanned = 0
    @State private var unavailable = 0
    @State private var status = ""
    @State private var worker: Task<Void,Never>?
    @State private var batch = UUID()
    private struct ResultRow: Identifiable {
        let file: Attachment
        let hits: [PassageCore.Hit]
        var id: UUID { file.id }
    }
    private var sources: [Attachment] {
        guard let chat = library.conversation(chatID) else { return [] }
        var files: [Attachment] = []
        if scope != "project" {
            files += runner.draftFiles
            files += chat.files
            files += chat.messages.reversed().flatMap { $0.attachments ?? [] }
        }
        if scope != "chat", let id = chat.projectID { files += library.project(id)?.files ?? [] }
        var ids = Set<UUID>()
        return files.filter { ids.insert($0.id).inserted }
    }
    var body: some View {
        List {
            Section {
                Picker("Kapsam",selection:$scope) {
                    Text("Tümü").tag("all")
                    Text("Sohbet").tag("chat")
                    Text("Proje").tag("project")
                }.pickerStyle(.segmented)
                HStack {
                    TextField("Kelime veya ifade",text:$query).autocorrectionDisabled().onSubmit(search)
                    if worker != nil { Button("Durdur") { stop(); status = "Durduruldu" } }
                    else { Button("Ara",action:search).disabled(!valid || sources.isEmpty) }
                }
                if worker != nil { ProgressView() }
                Text(status.isEmpty ? "\(sources.count) dosya · Cihazda ara" : "\(status) · \(scanned) tarandı · \(unavailable) okunamadı")
                    .font(.footnote).foregroundStyle(.secondary)
                if sources.isEmpty && scope != "project" { Text("Önce + menüsünden bir dosya ekle. Göndermeden de arayabilirsin.") }
            } footer: {
                Text("Sohbet ekleri, taslak ve bağlı proje dosyaları. Metin, PDF metin katmanı, kayıtlı OCR ve ses dökümleri aranır. Dosya başına ilk 6 satır gösterilir. Arama model çağrısı yapmaz.")
            }
            ForEach(results) { result in
                Section {
                    ForEach(result.hits) { hit in
                        VStack(alignment:.leading,spacing:8) {
                            Text(hit.snippet).textSelection(.enabled)
                            HStack {
                                Text("Satır \(hit.line)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                Spacer()
                                Button("Taslağa al") {
                                    let ref = "[\(result.file.name) · satır \(hit.line)]"
                                    runner.draftText += (runner.draftText.isEmpty ? "" : "\n\n") + ref + "\n" + hit.snippet
                                    dismiss()
                                }.disabled(runner.busy || runner.editingID != nil)
                            }
                        }.padding(.vertical,4)
                    }
                } header: { Text(result.file.name).textCase(nil) }
            }
        }
        .navigationTitle("Dosyalarda ara")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Bitti") { dismiss() } } }
        .onChange(of:query) { _,_ in clear() }
        .onChange(of:scope) { _,_ in clear() }
        .onDisappear { stop() }
    }
    private var valid: Bool { !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && query.count <= 200 }
    private func stop() { batch = UUID(); worker?.cancel(); worker = nil }
    private func clear() { stop(); results = []; status = ""; scanned = 0; unavailable = 0 }
    private func search() {
        guard valid,worker == nil else { return }
        clear()
        let files = sources, needle = query, id = batch
        status = "Aranıyor"
        worker = Task { @MainActor in
            for file in files {
                guard !Task.isCancelled, batch == id else { return }
                let scan = Task.detached(priority:.userInitiated) { () -> [PassageCore.Hit]? in
                    guard !Task.isCancelled, let content = FileStore.extractText(file), !content.isEmpty else { return nil }
                    return PassageCore.find(content,query:needle)
                }
                let hits = await withTaskCancellationHandler(operation:{ await scan.value },onCancel:{ scan.cancel() })
                guard !Task.isCancelled, batch == id else { return }
                scanned += 1
                if let hits {
                    if !hits.isEmpty { results.append(ResultRow(file:file,hits:hits)) }
                } else { unavailable += 1 }
            }
            status = results.isEmpty ? "Eşleşme yok" : "\(results.count) dosyada bulundu"
            worker = nil
        }
    }
}
