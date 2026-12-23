import SwiftUI
import AVFoundation
import NaturalLanguage

// MARK: - İzin isteği

struct ApprovalRequest: Identifiable {
    let id = UUID()
    var title: String
    var detail: String
    var chat: String
    var icon: String
    /// nil: her seferinde sorulur ("hep izin ver" seçeneği yok).
    var alwaysKey: String?
    var alwaysLabel: String = ""
}

/// Asistanın her araç eylemi için kullanıcıdan izin ister. "Hep izin ver" yalnızca o tek şeye uygulanır
/// (bir alan adı, web araması, bir klasörü okuma); internetin geri kalanına ya da yazma eylemlerine genişlemez.
@MainActor final class ApprovalCenter: ObservableObject {
    static let shared = ApprovalCenter()

    @Published private(set) var current: ApprovalRequest?
    @Published private(set) var granted: [String] = []

    private var currentContinuation: CheckedContinuation<Bool, Never>?
    private var queue: [(ApprovalRequest, CheckedContinuation<Bool, Never>)] = []
    private let storeKey = "slayerai.approvals.always.v1"

    private init() {
        granted = (UserDefaults.standard.stringArray(forKey: storeKey) ?? []).sorted()
    }

    func request(_ r: ApprovalRequest) async -> Bool {
        if let k = r.alwaysKey, granted.contains(k) { return true }
        let id = r.id
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                if current == nil {
                    current = r
                    currentContinuation = cont
                } else {
                    queue.append((r, cont))
                }
            }
        } onCancel: {
            Task { @MainActor in ApprovalCenter.shared.cancel(id) }
        }
    }

    func resolve(allowed: Bool, always: Bool) {
        guard let r = current else { return }
        if allowed, always, let k = r.alwaysKey, !granted.contains(k) {
            granted = (granted + [k]).sorted()
            UserDefaults.standard.set(granted, forKey: storeKey)
        }
        let cont = currentContinuation
        currentContinuation = nil
        current = nil
        cont?.resume(returning: allowed)
        advance()
    }

    private func advance() {
        guard current == nil, !queue.isEmpty else { return }
        let (r, cont) = queue.removeFirst()
        current = r
        currentContinuation = cont
    }

    private func cancel(_ id: UUID) {
        if current?.id == id {
            resolve(allowed: false, always: false)
        } else if let i = queue.firstIndex(where: { $0.0.id == id }) {
            let (_, cont) = queue.remove(at: i)
            cont.resume(returning: false)
        }
    }

    func revoke(_ key: String) {
        granted.removeAll { $0 == key }
        UserDefaults.standard.set(granted, forKey: storeKey)
    }

    func revokeAll() {
        granted = []
        UserDefaults.standard.set(granted, forKey: storeKey)
    }

    @MainActor static func label(for key: String) -> String {
        if key == "web:search" { return "Web araması" }
        if key.hasPrefix("host:") { return "Web sitesi okuma: " + key.dropFirst(5) }
        if key == "files:read" { return "Sohbet ve proje dosyalarını okuma" }
        if key == "chats:search" { return "Proje sohbetlerinde arama" }
        if key.hasPrefix("folder:read:") || key.hasPrefix("folder:create:") {
            let raw = key.split(separator: ":").last.map(String.init) ?? ""
            let name = FolderStore.shared.folders.first(where: { $0.id.uuidString == raw })?.name ?? raw
            return (key.hasPrefix("folder:create:") ? "Klasörde yeni dosya: " : "Klasör okuma: ") + name
        }
        return key
    }
}

struct ApprovalSheet: View {
    let request: ApprovalRequest
    @ObservedObject private var center = ApprovalCenter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: request.icon).font(.title2).foregroundStyle(AssistantTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.title).font(.headline)
                    Text("Sohbet: \(request.chat)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            ScrollView {
                Text(request.detail)
                    .font(.footnote.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(maxHeight: 220)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))

            VStack(spacing: 10) {
                Button { center.resolve(allowed: true, always: false) } label: {
                    Text("İzin ver").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                if request.alwaysKey != nil {
                    Button { center.resolve(allowed: true, always: true) } label: {
                        Text(request.alwaysLabel).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                Button(role: .destructive) { center.resolve(allowed: false, always: false) } label: {
                    Text("Reddet").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled()
        .preferredColorScheme(.dark)
    }
}

// MARK: - Klasörler (iPad / Dosyalar)

struct FolderRef: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var bookmark: Data
}

/// Kullanıcının seçtiği klasörler. Yalnız kullanıcı eklediği klasörlere erişilir; erişim güvenlik kapsamlı yer imiyle tutulur.
@MainActor final class FolderStore: ObservableObject {
    static let shared = FolderStore()
    @Published private(set) var folders: [FolderRef] = []
    @Published var error = ""

    private var file: URL { FileStore.root.appendingPathComponent("folders.json") }

    private init() {
        if let data = try? Data(contentsOf: file), let list = try? JSONDecoder().decode([FolderRef].self, from: data) { folders = list }
    }

    func add(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            var name = url.lastPathComponent
            var n = 2
            while folders.contains(where: { $0.name.lowercased() == name.lowercased() }) { name = url.lastPathComponent + " \(n)"; n += 1 }
            folders.append(FolderRef(name: name, bookmark: bookmark))
            save()
            error = ""
        } catch {
            self.error = "Klasör eklenemedi: \(error.localizedDescription)"
        }
    }

    func remove(_ id: UUID) {
        folders.removeAll { $0.id == id }
        ApprovalCenter.shared.revoke("folder:read:" + id.uuidString)
        ApprovalCenter.shared.revoke("folder:create:" + id.uuidString)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(folders) { try? data.write(to: file, options: .atomic) }
    }
}

// MARK: - Sesli okuma

@MainActor final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    @Published private(set) var speaking: UUID?
    private let synth = AVSpeechSynthesizer()

    private override init() {
        super.init()
        synth.delegate = self
    }

    func toggle(id: UUID, text: String) {
        if speaking == id { stop(); return }
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let spoken = Self.plain(text)
        guard !spoken.isEmpty else { return }
        let u = AVSpeechUtterance(string: spoken)
        let speed = UserDefaults.standard.double(forKey:"voice.rate")
        if (0.75...1.5).contains(speed) { u.rate = AVSpeechUtteranceDefaultSpeechRate * Float(speed) }
        let lang = NLLanguageRecognizer.dominantLanguage(for: spoken)?.rawValue ?? "tr"
        u.voice = AVSpeechSynthesisVoice(language: lang == "tr" ? "tr-TR" : lang) ?? AVSpeechSynthesisVoice(language: "tr-TR")
        speaking = id
        synth.speak(u)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        speaking = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if !self.synth.isSpeaking { self.speaking = nil }
        }
    }

    private static func plain(_ md: String) -> String {
        var s = md.replacingOccurrences(of: "(?s)```.*?```", with: " kod bloğu ", options: .regularExpression)
        s = s.replacingOccurrences(of: "[`*_#>|]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^)]+\\)", with: "$1", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
