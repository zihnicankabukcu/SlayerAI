import SwiftUI

/// Projenin sayfası: ad, talimatlar, dosyalar ve sohbetleri. Projedeki her sohbet talimatları ve dosyaları görür.
struct ProjectScreen: View {
    let projectID: UUID
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var app: AppState
    @State private var importing = false
    @State private var error = ""
    @State private var confirmDelete = false

    var body: some View {
        if let project = library.project(projectID) {
            Form {
                Section("Ad") {
                    TextField("Proje adı", text: Binding(
                        get: { library.project(projectID)?.name ?? "" },
                        set: { v in library.updateProject(projectID) { $0.name = v } }))
                }

                Section {
                    TextEditor(text: Binding(
                        get: { library.project(projectID)?.instructions ?? "" },
                        set: { v in library.updateProject(projectID) { $0.instructions = v } }))
                        .frame(minHeight: 170)
                } header: {
                    Text("Talimatlar")
                } footer: {
                    Text("Bu projedeki her sohbette asistana verilir: üslup, kurallar, konu bilgisi, \"şöyle yap\" notları.")
                }

                Section {
                    ForEach(project.files) { a in FileRow(attachment: a) }
                        .onDelete { offsets in
                            let removed = offsets.map { project.files[$0] }
                            library.updateProject(projectID) { p in p.files.removeAll { f in removed.contains { $0.id == f.id } } }
                            FileStore.remove(removed)
                        }
                    Button { importing = true } label: { Label("Dosya ekle", systemImage: "plus") }
                    if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.orange) }
                } header: {
                    Text("Proje dosyaları")
                } footer: {
                    Text("Projedeki her sohbet bu dosyaları görür. Küçük metin dosyaları doğrudan bağlama girer; PDF ve büyük dosyaları asistan gerektiğinde kendisi okur.")
                }

                Section("Sohbetler") {
                    ForEach(library.chats(in: projectID)) { c in
                        Button { app.route = .chat(c.id) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.title).foregroundStyle(.primary).lineLimit(1)
                                Text(c.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button { app.openNewChat(in: projectID, library: library) } label: {
                        Label("Yeni sohbet", systemImage: "square.and.pencil")
                    }
                }

                Section {
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Projeyi sil", systemImage: "trash") }
                }
            }
            .refreshable { _ = await library.refreshWorkspace() }
            .navigationTitle(project.name)
            .navigationBarTitleDisplayMode(.inline)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                error = ""
                switch result {
                case .success(let urls):
                    for url in urls {
                        do {
                            let a = try FileStore.importFile(from: url)
                            if a.kind == .image || a.kind == .video || a.kind == .audio { FileStore.remove([a]); error = "Görseller proje dosyası olamaz; sohbette mesaja ekle."; continue }
                            library.updateProject(projectID) { $0.files.append(a) }
                        } catch { self.error = error.localizedDescription }
                    }
                case .failure(let e):
                    error = e.localizedDescription
                }
            }
            .confirmationDialog("Proje, içindeki \(library.chats(in: projectID).count) sohbet ve tüm dosyaları kalıcı olarak silinsin mi?",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Projeyi sil", role: .destructive) {
                    let chatIDs = library.chats(in: projectID).map(\.id)
                    if app.route == .project(projectID) || chatIDs.contains(where: { app.route == .chat($0) }) { app.route = nil }
                    library.deleteProject(projectID)
                }
                Button("Vazgeç", role: .cancel) {}
            }
        } else {
            ContentUnavailableView("Proje bulunamadı", systemImage: "folder.badge.questionmark")
        }
    }
}
