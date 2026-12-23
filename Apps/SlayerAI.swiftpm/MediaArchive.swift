import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AVFoundation
import Vision
import Speech
import QuickLookThumbnailing

struct MediaEntry: Codable, Identifiable, Equatable {
    var id: UUID { attachment.id }
    let attachment: Attachment
    let originalName: String
    let originalFile: String
    let category: String
    let originalSize: Int
    let added: Date
}
struct MediaFrame: Codable {
    let file: String
    let seconds: Double
}
struct MediaAnalysis: Codable, Identifiable {
    let id: UUID
    let mediaID: UUID
    let date: Date
    let model: String
    let text: String
}

enum MediaArchive {
    static let videoExtensions: Set<String> = ["mov", "mp4", "m4v", "avi", "mpeg", "mpg"]
    static let audioExtensions: Set<String> = ["m4a", "mp3", "wav", "aac", "caf", "aiff", "flac"]
    static let mediaLimit = 100_000_000
    static var root: URL { WorkspaceStore.shared.root.appendingPathComponent("Media", isDirectory: true) }
    static func folder(_ name: String) throws -> URL {
        guard WorkspaceStore.shared.error == nil else { throw WorkspaceError("Çalışma alanı bağlı değil.") }
        let u = root.appendingPathComponent(name, isDirectory: true)
        // Reject symlink redirection outside the selected workspace.
        guard u.resolvingSymlinksInPath().path == WorkspaceStore.shared.root.resolvingSymlinksInPath().appendingPathComponent("Media").appendingPathComponent(name).path else {
            throw WorkspaceError("Medya klasörü güvenli değil.")
        }
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func prepare() throws {
        for n in ["Photos", "Videos", "Audio", "Documents", "Analysis", "Index"] { _ = try folder(n) }
    }
    static func save(_ original: Data, name: String, attachment: Attachment) throws {
        try prepare()
        let ext = (name as NSString).pathExtension.lowercased()
        let safeExtension = ext.count <= 12 && ext.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? ext : ""
        let category: String
        switch attachment.kind {
        case .image: category = "Photos"
        case .video: category = "Videos"
        case .audio: category = "Audio"
        default: category = "Documents"
        }
        let file = attachment.id.uuidString + (safeExtension.isEmpty ? "" : "." + safeExtension)
        let entry = MediaEntry(attachment: attachment, originalName: name, originalFile: file, category: category, originalSize: original.count, added: Date())
        let originalURL = try folder(category).appendingPathComponent(file)
        try WorkspaceStore.write(original, to: originalURL, compare: true)
        let indexURL = try folder("Index").appendingPathComponent(attachment.id.uuidString + ".json")
        do { try WorkspaceStore.write(JSONEncoder().encode(entry), to: indexURL, compare: true) }
        catch { throw WorkspaceError("Orijinal saklandı ancak indeks oluşturulamadı: \(error.localizedDescription)") }
    }
    static func entry(_ id: UUID) -> MediaEntry? {
        guard let dir = try? folder("Index"), let data = try? WorkspaceStore.read(dir.appendingPathComponent(id.uuidString + ".json")),
              let e = try? JSONDecoder().decode(MediaEntry.self, from: data), e.id == id else { return nil }
        return e
    }
    static func entries() -> [MediaEntry] {
        guard let dir = try? folder("Index"), let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        return urls.compactMap { u -> MediaEntry? in
            guard u.pathExtension == "json", let id = UUID(uuidString: u.deletingPathExtension().lastPathComponent) else { return nil }
            return entry(id)
        }.sorted { $0.added > $1.added }
    }
    private static let mutation = NSLock()

    static func delete(_ selected: MediaEntry) throws {
        mutation.lock()
        defer { mutation.unlock() }
        guard WorkspaceStore.shared.error == nil,
              let archive = WorkspacePathGuard.existingChild("Media", in: WorkspaceStore.shared.root)
        else { throw WorkspaceError("Medya klasörü kullanılamıyor.") }
        var error: NSError?
        var outcome: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: archive, options: [], error: &error) { directory in
            outcome = Result {
                try MediaDeletion.remove(in: directory, id: selected.id, category: selected.category,
                                         file: selected.originalFile, expectedSize: selected.originalSize) { bytes in
                    try JSONDecoder().decode(MediaEntry.self, from: bytes) == selected
                }
            }
        }
        if let error { throw error }
        guard let outcome else { throw WorkspaceError("Arşive erişilemedi.") }
        try outcome.get()
    }

    // An in-flight OCR, video, or chat task must not recreate deleted analysis.
    private static func storeAnalysis(_ data: Data, id: UUID, suffix: String) throws {
        mutation.lock()
        defer { mutation.unlock() }
        guard entry(id) != nil else { throw WorkspaceError("Medya arşivde bulunamadı.") }
        try WorkspaceStore.write(data, to: analysisURL(id, suffix), compare: true)
    }

    static func originalURL(_ e: MediaEntry) throws -> URL {
        guard ["Photos","Videos","Audio","Documents"].contains(e.category), e.originalFile.hasPrefix(e.id.uuidString),
              e.originalFile == (e.originalFile as NSString).lastPathComponent else { throw WorkspaceError("Geçersiz medya indeksi.") }
        let url = try folder(e.category).appendingPathComponent(e.originalFile)
        guard url.resolvingSymlinksInPath().path == url.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(e.originalFile).path else { throw WorkspaceError("Geçersiz medya yolu.") }
        return url
    }
    static func originalData(_ e: MediaEntry) throws -> Data { try WorkspaceStore.read(originalURL(e)) }
    static func analysisURL(_ id: UUID, _ suffix: String) throws -> URL {
        try folder("Analysis").appendingPathComponent(id.uuidString + "-" + suffix)
    }
    static func text(_ id: UUID, _ suffix: String) -> String? {
        guard let url = try? analysisURL(id, suffix), let d = try? WorkspaceStore.read(url) else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func saveText(_ value: String, id: UUID, suffix: String) throws {
        try storeAnalysis(Data(value.utf8), id: id, suffix: suffix)
    }
    static func frames(_ id: UUID) -> [MediaFrame] {
        guard let url = try? analysisURL(id, "frames.json"), let data = try? WorkspaceStore.read(url) else { return [] }
        return (try? JSONDecoder().decode([MediaFrame].self, from: data)) ?? []
    }
    static func frameData(_ id: UUID, _ f: MediaFrame) -> Data? {
        guard f.file.hasPrefix(id.uuidString + "-"), f.file == (f.file as NSString).lastPathComponent,
              let folder = try? folder("Analysis") else { return nil }
        return try? WorkspaceStore.read(folder.appendingPathComponent(f.file))
    }
    static func ocr(_ data: Data) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(data: data, options: [:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
    static func prepareAttachment(_ a: Attachment) async throws {
        try Task.checkCancellation()
        guard entry(a.id) != nil else { return }
        if a.kind == .image, text(a.id, "ocr.txt") == nil, let data = FileStore.data(for: a) {
            let recognized = try await Task.detached(priority: .utility) { try ocr(data) }.value
            try Task.checkCancellation()
            try saveText(recognized, id: a.id, suffix: "ocr.txt")
        }
        guard a.kind == .video, frames(a.id).isEmpty, let e = entry(a.id) else { return }
        let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + (e.originalFile as NSString).pathExtension)
        try originalData(e).write(to: local, options: .atomic)
        defer { try? FileManager.default.removeItem(at: local) }
        let asset = AVURLAsset(url: local)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw WorkspaceError("Video süresi okunamadı.") }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        var result: [MediaFrame] = []
        let count = min(6, max(1, Int(ceil(min(duration, 60) / 5))))
        for i in 0..<count {
            try Task.checkCancellation()
            let t = duration * (Double(i) + 0.5) / Double(count)
            guard let frame = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)),
                  let bytes = UIImage(cgImage: frame.image).jpegData(compressionQuality: 0.8) else { continue }
            let suffix = "frame-" + UUID().uuidString + ".jpg"
            let url = try analysisURL(a.id, suffix)
            try storeAnalysis(bytes, id: a.id, suffix: suffix)
            result.append(MediaFrame(file: url.lastPathComponent, seconds: frame.actualTime.seconds.isFinite ? frame.actualTime.seconds : t))
        }
        guard !result.isEmpty else { throw WorkspaceError("Video karesi çıkarılamadı.") }
        try storeAnalysis(JSONEncoder().encode(result), id: a.id, suffix: "frames.json")
    }
    static func reports(_ id: UUID) -> [MediaAnalysis] {
        guard let dir = try? folder("Analysis"), let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return [] }
        return urls.filter { $0.lastPathComponent.hasPrefix(id.uuidString + "-report-") && $0.pathExtension == "json" }.compactMap {
            guard let d = try? WorkspaceStore.read($0) else { return nil }
            return try? JSONDecoder().decode(MediaAnalysis.self, from: d)
        }.filter { $0.mediaID == id }.sorted { $0.date > $1.date }
    }
    static func record(_ a: Attachment, text: String, model: String) throws {
        guard entry(a.id) != nil else { return }
        let r = MediaAnalysis(id: UUID(), mediaID: a.id, date: Date(), model: model, text: String(text.prefix(40_000)))
        try storeAnalysis(JSONEncoder().encode(r), id: a.id, suffix: "report-" + r.id.uuidString + ".json")
    }
    static func search(_ query: String, allowedIDs: Set<UUID>? = nil) -> String {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = entries().filter { e in
            guard allowedIDs?.contains(e.id) ?? true else { return false }
            return q.isEmpty || e.originalName.localizedCaseInsensitiveContains(q) || e.category.localizedCaseInsensitiveContains(q)
            || (text(e.id,"ocr.txt") ?? "").localizedCaseInsensitiveContains(q)
            || (text(e.id,"transcript.txt") ?? "").localizedCaseInsensitiveContains(q)
            || reports(e.id).contains { $0.text.localizedCaseInsensitiveContains(q) }
        }
        return found.isEmpty ? "Eşleşen arşiv kaydı yok." : found.prefix(50).map {
            "\($0.id.uuidString) | \($0.originalName) | \($0.category) | \($0.added.formatted())"
        }.joined(separator: "\n")
    }
    static func read(_ id: UUID) -> String {
        guard let e = entry(id) else { return "HATA: Medya kaydı bulunamadı." }
        let report = reports(id).prefix(3).map { "\($0.date.formatted()) [\($0.model), AI yorumu]:\n\($0.text)" }.joined(separator: "\n\n")
        let o = text(id,"ocr.txt") ?? ""
        let tr = text(id,"transcript.txt") ?? ""
        return String(("Medya: \(e.originalName) | \(e.category) | \(e.added.formatted())\nOCR (otomatik, hatalı olabilir):\n\(o)\nTranskripsiyon (otomatik, hatalı olabilir):\n\(tr)\nÖnceki sohbet yanıtları (kanıt değil):\n\(report)\nOrijinal görüntüyü tekrar incelemek için arşivden sohbete ekle.").prefix(20_000))
    }
}

@MainActor final class MediaSpeech: ObservableObject {
    @Published var status = ""
    @Published var busy = false
    private var task: SFSpeechRecognitionTask?
    private var local: URL?
    private var activeID: UUID?
    func cancel() {
        activeID = nil
        task?.cancel(); task = nil
        if let local { try? FileManager.default.removeItem(at: local) }
        local = nil; busy = false
    }
    func start(_ e: MediaEntry, locale: String) {
        guard !busy else { return }
        let token = UUID()
        activeID = token; busy = true; status = "Konuşma tanıma izni bekleniyor…"
        SFSpeechRecognizer.requestAuthorization { [weak self] auth in
            Task { @MainActor in
                guard let self, self.activeID == token else { return }
                guard auth == .authorized else { self.cancel(); self.status = "Konuşma tanıma izni verilmedi."; return }
                guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)), recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
                    self.cancel(); self.status = "Bu dilde cihaz içi tanıma kullanılamıyor; sunucuya gönderilmedi."; return
                }
                do {
                    let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + (e.originalFile as NSString).pathExtension)
                    try MediaArchive.originalData(e).write(to: local, options: .atomic)
                    self.local = local
                    let request = SFSpeechURLRecognitionRequest(url: local)
                    request.requiresOnDeviceRecognition = true
                    request.shouldReportPartialResults = false
                    self.status = "Cihazda konuşma tanınıyor…"
                    self.task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                        Task { @MainActor in
                            guard let self, self.activeID == token else { return }
                            if let result, result.isFinal {
                                do {
                                    try MediaArchive.saveText(result.bestTranscription.formattedString, id: e.id, suffix: "transcript.txt")
                                    self.cancel(); self.status = "Transkripsiyon kaydedildi."
                                } catch { self.cancel(); self.status = error.localizedDescription }
                            } else if let error { self.cancel(); self.status = "Tanıma başarısız: " + error.localizedDescription }
                        }
                    }
                } catch { self.cancel(); self.status = error.localizedDescription }
            }
        }
    }
}
private struct ArchivePreview: View {
    let entry: MediaEntry
    var large = false
    @State private var thumbnail: UIImage?

    private var icon: String {
        switch entry.attachment.kind {
        case .image: return "photo"
        case .video: return "film"
        case .audio: return "waveform"
        case .pdf: return "doc.richtext"
        case .text: return "doc.text"
        }
    }

    var body: some View {
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail).resizable().aspectRatio(contentMode: large ? .fit : .fill)
            } else {
                Image(systemName: icon).font(.title2).foregroundStyle(.secondary)
            }
        }
        .frame(width: large ? nil : 54, height: large ? 245 : 54)
        .frame(maxWidth: large ? .infinity : nil)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .bottomTrailing) {
            if entry.attachment.kind == .video, thumbnail != nil {
                Image(systemName: "play.circle.fill").foregroundStyle(.white, .black.opacity(0.6)).padding(4)
            }
        }
        .accessibilityHidden(true)
        .task(id: entry.id) {
            thumbnail = nil
            guard let url = try? MediaArchive.originalURL(entry) else { return }
            let edge: CGFloat = large ? 1024 : 180
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: edge, height: edge),
                                                       scale: 1, representationTypes: .thumbnail)
            let preview = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            guard !Task.isCancelled else { return }
            if let preview { thumbnail = preview.uiImage }
            else if entry.attachment.kind == .image || entry.attachment.kind == .video {
                let attachment = entry.attachment
                let fallback = await Task.detached(priority: .utility) { FileStore.thumbnail(for: attachment) }.value
                if !Task.isCancelled { thumbnail = fallback }
            }
        }
    }
}

private struct ArchiveDeletion: ViewModifier {
    @Binding var selection: MediaEntry?
    var didDelete: () -> Void
    @State private var failure: String?
    @State private var deleting = false

    func body(content: Content) -> some View {
        content
            .disabled(deleting)
            .overlay { if deleting { ProgressView("Siliniyor…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
            .alert("Arşivden silinsin mi?", isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } }), presenting: selection) { item in
                Button("Arşivden sil", role: .destructive) {
                    deleting = true
                    Task { @MainActor in
                        defer { deleting = false }
                        do {
                            try await Task.detached(priority: .userInitiated) { try MediaArchive.delete(item) }.value
                            didDelete()
                        } catch { failure = error.localizedDescription }
                    }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: { item in
                Text("“\(item.originalName)” arşivden orijinali ve analizleriyle silinecek. Bu işlem paylaşılan klasöre de yansır. Sohbetler ve ayrı ek kopyaları kalır. Bu kayda bağlı video kareleri ve transkriptler artık kullanılamaz.")
            }
            .alert("Silme tamamlanamadı", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("Tamam") {}
            } message: { Text(failure ?? "") }
    }
}

struct MediaLibraryView: View {
    @State private var deletion: MediaEntry?
    var onAttach: ((Attachment) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var items: [MediaEntry] = []
    @State private var query = ""
    @State private var category = "Tümü"
    @State private var importing = false
    @State private var status = ""
    var body: some View {
        List {
            Section {
                Picker("Tür", selection: $category) {
                    ForEach(["Tümü","Photos","Videos","Audio","Documents"], id: \.self) { Text($0).tag($0) }
                }
                Button("Dosya arşivle") { importing = true }
                Button("Arşivi yenile") { reload() }
                if !status.isEmpty { Text(status).font(.footnote) }
            } footer: {
                Text("Orijinal dosyalar ve analiz kopyaları ayrı saklanır. Arşivden bir eki sohbete eklediğinde analiz kopyaları seçilen modele gönderilebilir. Önceden sıkıştırılmış dosyaların kayıp orijinali geri getirilemez.")
            }
            Section {
                ForEach(items.filter { e in
                    (category == "Tümü" || e.category == category) && (query.isEmpty || e.originalName.localizedCaseInsensitiveContains(query)
                    || (MediaArchive.text(e.id,"ocr.txt") ?? "").localizedCaseInsensitiveContains(query)
                    || (MediaArchive.text(e.id,"transcript.txt") ?? "").localizedCaseInsensitiveContains(query)
                    || MediaArchive.reports(e.id).contains { $0.text.localizedCaseInsensitiveContains(query) })
                }) { e in
                    NavigationLink {
                        MediaDetailView(entry: e, onAttach: onAttach == nil ? nil : { a in onAttach?(a); dismiss() }, didDelete: reload)
                    } label: {
                        HStack {
                            ArchivePreview(entry: e)
                            VStack(alignment: .leading) {
                                Text(e.originalName).lineLimit(2)
                                Text(e.added.formatted() + " · " + FileStore.sizeText(e.originalSize)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .contextMenu {
                        Button(role: .destructive) { deletion = e } label: { Label("Arşivden sil", systemImage: "trash") }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) { deletion = e } label: { Label("Sil", systemImage: "trash") }
                    }
                }
                if items.isEmpty { Text("Arşiv henüz boş.").foregroundStyle(.secondary) }
            }
        }
        .modifier(ArchiveDeletion(selection: $deletion, didDelete: reload))
        .navigationTitle("Medya Arşivi")
        .searchable(text: $query, prompt: "Dosya, OCR veya analiz ara")
        .task { reload() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            do {
                for url in try result.get() { _ = try FileStore.importFile(from: url) }
                status = "Arşive eklendi."
            } catch { status = error.localizedDescription }
            reload()
        }
    }
    private func reload() { items = MediaArchive.entries() }
}

struct MediaDetailView: View {
    let entry: MediaEntry
    var onAttach: ((Attachment) -> Void)?
    var didDelete: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var deletion: MediaEntry?
    @StateObject private var speech = MediaSpeech()
    @State private var locale = "tr-TR"
    @State private var status = ""
    @State private var busy = false
    @State private var reportText = ""
    var body: some View {
        Form {
            Section {
                Text(entry.originalName)
                Text(FileStore.sizeText(entry.originalSize) + " · " + entry.added.formatted()).font(.caption)
                if entry.attachment.kind == .video, let clip = try? MediaArchive.originalURL(entry) {
                    ClipPlayer(url: clip).id(entry.id)
                } else if entry.attachment.kind != .audio {
                    ArchivePreview(entry: entry, large: true)
                }
                if let url = try? MediaArchive.originalURL(entry) { ShareLink(item: url) { Label("Orijinali paylaş", systemImage: "square.and.arrow.up") } }
                if let onAttach { Button("Sohbete ekle") { onAttach(entry.attachment) } }
            }
            Section("Yerel işleme") {
                if entry.attachment.kind == .image || entry.attachment.kind == .video {
                    Button("OCR / örnek video karelerini hazırla") {
                        busy = true
                        Task {
                            do { try await MediaArchive.prepareAttachment(entry.attachment); status = "Hazır." }
                            catch { status = error.localizedDescription }
                            reportText = MediaArchive.read(entry.id); busy = false
                        }
                    }.disabled(busy)
                }
                if entry.attachment.kind == .video || entry.attachment.kind == .audio {
                    Picker("Konuşma dili", selection: $locale) {
                        Text("Türkçe").tag("tr-TR"); Text("İngilizce").tag("en-US"); Text("Almanca").tag("de-DE")
                        Text("Fransızca").tag("fr-FR"); Text("Rusça").tag("ru-RU"); Text("Japonca").tag("ja-JP"); Text("Çince").tag("zh-CN")
                    }
                    if MediaArchive.text(entry.id,"transcript.txt") == nil {
                        Button("Cihazda konuşmayı yazıya çevir") { speech.start(entry, locale: locale) }.disabled(speech.busy)
                    }
                    if speech.busy { Button("İptal") { speech.cancel() } }
                    Text(speech.status).font(.footnote)
                }
                Text(status).font(.footnote)
                Button("Analizi yenile") { reportText = MediaArchive.read(entry.id) }
            }
            Section("OCR, transkripsiyon ve saklanan yanıtlar") { Text(reportText).textSelection(.enabled).font(.callout) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) { deletion = entry } label: {
                    Label("Arşivden sil", systemImage: "trash")
                }.disabled(busy || speech.busy)
            }
        }
        .modifier(ArchiveDeletion(selection: $deletion) {
            dismiss()
            didDelete()
        })
        .navigationTitle("Medya detayı")
        .task { reportText = MediaArchive.read(entry.id) }
        .onChange(of: speech.status) { _, _ in reportText = MediaArchive.read(entry.id) }
        .onDisappear { speech.cancel() }
    }
}
