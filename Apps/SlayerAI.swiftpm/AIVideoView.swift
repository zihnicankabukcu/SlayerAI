import SwiftUI
import AVKit
import SlayerKit

struct ClipPlayer: View {
    let url: URL
    @State private var player: AVPlayer?
    var body: some View {
        VideoPlayer(player: player)
            .frame(height: 270)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .onAppear { player = AVPlayer(url: url) }
            .onDisappear { player?.pause(); player = nil }
    }
}

struct AIVideoView: View {
    @ObservedObject var runner: ChatRunner
    @Environment(\.dismiss) private var dismiss
    @State private var script = ""
    @State private var selected: UUID?
    @State private var seconds = 5
    @State private var resolution = "720p"
    @State private var aspect = "16:9"
    @State private var confirm = false
    @State private var discard = false
    @State private var busy = false
    @State private var problem = ""
    @State private var output: Attachment?
    @State private var pending: Data?
    private var choices: [Attachment] {
        runner.draftFiles.filter { $0.kind == .image || ($0.kind == .video && $0.mime == "video/mp4") }
    }
    private var source: Attachment? { choices.first { $0.id == selected } }
    private var editing: Bool { source?.kind == .video }

    var body: some View {
        Form {
            if let output {
                Section("Medya Arşivi’ne kaydedildi") {
                    if let entry = MediaArchive.entry(output.id), let url = try? MediaArchive.originalURL(entry) {
                        ClipPlayer(url: url).id(output.id)
                        ShareLink(item: url) { Label("MP4 paylaş", systemImage: "square.and.arrow.up") }
                        Button("Sohbete ekle") { runner.attach(output, imported: false); dismiss() }
                    }
                }
            }
            if !problem.isEmpty {
                Section {
                    Label(problem, systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                    if let pending { Button("Tekrar kaydet • yeni istek göndermez") { archive(pending) } }
                }
            }
            if busy {
                Section {
                    ProgressView("Google videoyu hazırlıyor…")
                    Text("Bu ekranı açık tut. Bağlantı kesilirse ücret oluşabilir. Otomatik tekrar yapılmaz.").font(.footnote)
                }
            }
            Group {
                Section {
                    Picker("Kaynak", selection: $selected) {
                        Text("Yalnız metin").tag(nil as UUID?)
                        ForEach(choices) { item in Text(item.name).tag(Optional(item.id)) }
                    }
                    if let source, source.kind == .image, let image = FileStore.thumbnail(for: source) {
                        Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:150).frame(maxWidth:.infinity)
                    }
                    TextField(editing ? "Videoda ne değişsin?" : "Sahneyi, hareketi ve sesi tarif et", text:$script, axis:.vertical)
                        .lineLimit(4...10)
                } header: { Label("Gemini Omni 1.2 Flash", systemImage:"film.stack") }
                footer: { Text("Fotoğraf canlandırmak veya MP4 düzenlemek için önce sohbet taslağına ekle. En fazla 12 MB. Yalnız tarifin ve seçtiğin dosya Google’a gider. MP4 ses içerebilir.") }
                if !editing {
                    Section("Çıktı") {
                        Stepper("Süre · \(seconds) sn", value:$seconds, in:3...15)
                        Picker("Kadraj",selection:$aspect) {
                            Text("Yatay 16:9").tag("16:9")
                            Text("Dikey 9:16").tag("9:16")
                        }.pickerStyle(.segmented)
                        Picker("Çözünürlük", selection:$resolution) {
                            ForEach(["360p","720p","1080p"],id:\.self) { Text($0) }
                        }
                    }
                }
                Section {
                    Button { confirm = true } label: {
                        Label(editing ? "Videoyu düzenle" : "Video üret",systemImage:"sparkles")
                    }.disabled(script.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || (selected != nil && source == nil))
                } footer: { Text("Sohbet sağlayıcın değişmez. Ayarlar’da video erişimi olan bir Gemini anahtarı gerekir. Google ücret alabilir.") }
            }.disabled(busy || pending != nil)
        }
        .navigationTitle("Yapay zekâyla video")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(busy || pending != nil)
        .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Bitti") { if pending != nil { discard = true } else { dismiss() } }.disabled(busy) } }
        .alert("Kaydedilemeyen video silinsin mi?", isPresented:$discard) {
            Button("Sil ve kapat",role:.destructive) { dismiss() }
            Button("Vazgeç",role:.cancel) {}
        }
        .confirmationDialog("Google’a gönderilsin mi?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Ücret oluşabileceğini kabul et ve gönder") {
                guard !busy else { return }
                busy = true
                Task { await generate() }
            }
        } message: { Text("\(source?.name ?? "Metin") · \(editing ? "MP4 düzenleme" : "\(seconds) sn • \(resolution)")\nİşlem Google hesabına ücret yansıtabilir.") }
    }

    @MainActor private func generate() async {
        defer { busy = false }
        problem = ""
        do {
            let key = AIKeychain.load(.gemini)
            guard !key.isEmpty else { throw VideoProblem("Ayarlar’dan Gemini anahtarını kaydet.") }
            let input: VideoCore.Input
            if selected == nil { input = .text }
            else if let source, source.kind == .image, let data = FileStore.data(for:source) { input = .image(data) }
            else if let source, source.kind == .video, let entry = MediaArchive.entry(source.id), entry.originalSize <= 12_000_000 {
                input = .edit(try MediaArchive.originalData(entry))
            } else { throw VideoProblem("Kaynak okunamadı veya 12 MB sınırını aşıyor.") }
            let request = try VideoCore.request(prompt:script, source:input, seconds:seconds, resolution:resolution, aspect:aspect, key:key)
            let data = try await VideoCore.generate(request)
            archive(data)
        } catch { problem = error.localizedDescription }
    }

    private func archive(_ data: Data) {
        do {
            output = try FileStore.importData(data, name:"Slayer-\(UUID().uuidString.prefix(8)).mp4")
            pending = nil
            problem = ""
        } catch { pending = data; problem = "Video hazır ancak kaydedilemedi. " + error.localizedDescription }
    }
}
