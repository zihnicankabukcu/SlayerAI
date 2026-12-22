import SlayerKit
import SwiftUI
import AVFoundation
import Speech

// The audio tap runs on the audio engine's thread, outside the UI actor.
private func feedSpeech(_ request: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
    { buffer, _ in request.append(buffer) }
}

@MainActor
private final class VoiceInput: ObservableObject {
    @Published var draft = ""
    @Published var hint = ""
    @Published private(set) var active = false
    private var token = UUID()
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var hasSession = false
    private var timeout: Task<Void, Never>?

    func stop() {
        token = UUID()
        timeout?.cancel()
        timeout = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        recognizer = nil
        if hasSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            hasSession = false
        }
        active = false
        hint = ""
    }

    func start(_ language: String) {
        guard !active else { return }
        let id = UUID()
        token = id
        active = true
        hint = "İzinler kontrol ediliyor…"
        let prefix = draft.isEmpty ? "" : draft + " "
        Task { [weak self] in
            let mic = await AVAudioApplication.requestRecordPermission()
            guard let self, token == id else { return }
            guard mic else { stop(); hint = "Ayarlar’dan mikrofon iznini aç."; return }
            let auth = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard token == id else { return }
            guard auth == .authorized else { stop(); hint = "Konuşma tanıma izni gerekli."; return }
            guard UIApplication.shared.applicationState != .background,
                  let speech = SFSpeechRecognizer(locale: Locale(identifier: language)),
                  speech.supportsOnDeviceRecognition, speech.isAvailable else {
                stop()
                hint = "Bu dilde cihaz içi tanıma kullanılamıyor. Dili değiştir veya klavyeyi kullan."
                return
            }
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
                try session.setActive(true)
                hasSession = true
                let audio = AVAudioEngine()
                let node = audio.inputNode
                let format = node.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    stop(); hint = "Mikrofon kullanılamıyor."; return
                }
                let input = SFSpeechAudioBufferRecognitionRequest()
                input.requiresOnDeviceRecognition = true
                input.shouldReportPartialResults = true
                recognizer = speech
                request = input
                node.installTap(onBus: 0, bufferSize: 1024, format: format, block: feedSpeech(input))
                engine = audio
                task = speech.recognitionTask(with: input) { [weak self] result, error in
                    let line = result?.bestTranscription.formattedString
                    let final = result?.isFinal == true
                    let failed = error != nil
                    Task { @MainActor [weak self] in
                        guard let self, self.token == id else { return }
                        if let line, !line.isEmpty { self.draft = prefix + line }
                        if final || failed { self.stop() }
                        if failed && !final { self.hint = "Tanıma durdu. Metni kontrol et." }
                    }
                }
                audio.prepare()
                try audio.start()
                hint = "Dinliyorum · En fazla 55 sn"
                timeout = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 55_000_000_000)
                    guard let self, self.token == id else { return }
                    self.stop()
                }
            } catch {
                stop()
                hint = error.localizedDescription
            }
        }
    }
}

struct VoiceControls: View {
    @ObservedObject var runner: ChatRunner
    let messages: [ChatMessage]
    let submit: (String) -> UUID?
    let close: (String) -> Void
    @Environment(\.scenePhase) private var phase
    @StateObject private var input = VoiceInput()
    @ObservedObject private var speaker = Speaker.shared
    @AppStorage("voice.locale") private var language = "tr-TR"
    @AppStorage("voice.readReply") private var readReply = false
    @State private var waiting: UUID?
    @State private var spoken: UUID?
    private let languages = ["tr-TR", "en-US", "de-DE", "ru-RU", "fr-FR", "ja-JP", "zh-CN"]

    private func silence() {
        if let id = speaker.speaking { speaker.toggle(id: id, text: "") }
    }

    @ViewBuilder private var voiceOptions: some View {
        Picker("Dil", selection: $language) {
            ForEach(languages, id: \.self) { code in
                Text(Locale(identifier: "tr").localizedString(forLanguageCode: String(code.prefix(2))) ?? code).tag(code)
            }
        }.disabled(input.active)
        Toggle("Yanıtı oku", isOn: $readReply).fixedSize()
        Button {
            input.stop()
            silence()
            close(input.draft)
        } label: {
            Image(systemName: "xmark.circle.fill").font(.title2)
        }.accessibilityLabel("Taslağı klavyeye aktar")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { voiceOptions }.fixedSize()
                VStack(alignment: .leading) { voiceOptions }
            }
            Text(input.hint.isEmpty ? "Ses cihazda yazıya çevrilir. Yalnız gönderdiğin metin sohbete eklenir." : input.hint)
                .font(.caption).foregroundStyle(input.active ? Color.orange : Color.secondary)
            TextField("Konuş veya yaz…", text: $input.draft, axis: .vertical)
                .lineLimit(1...4).disabled(input.active)
                .padding(10).background(AssistantTheme.field, in: RoundedRectangle(cornerRadius: 14))
            HStack {
                Button {
                    if input.active { input.stop() }
                    else { silence(); input.start(language) }
                } label: {
                    Label(input.active ? "Bitir" : "Konuş", systemImage: input.active ? "stop.fill" : "mic.fill")
                }.disabled(runner.busy).tint(input.active ? Color.red : AssistantTheme.accent)
                if speaker.speaking != nil {
                    Button { silence() } label: { Image(systemName: "speaker.slash.fill") }
                        .accessibilityLabel("Okumayı durdur")
                }
                Spacer()
                if runner.busy {
                    Button("Durdur") { waiting = nil; runner.stop() }.tint(.red)
                } else {
                    Button("Gönder") {
                        if let id = submit(input.draft) {
                            waiting = id
                            input.draft = ""
                            input.hint = ""
                        }
                    }.buttonStyle(.borderedProminent)
                    .disabled(runner.unsavedReply != nil || input.active || input.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.buttonStyle(.bordered).controlSize(.large)
        }
        .onChange(of: runner.busy) { _, busy in
            if busy { input.stop(); return }
            defer { waiting = nil }
            guard readReply, phase == .active, let waiting, let reply = messages.last,
                  reply.role == "AI", messages.dropLast().last?.id == waiting,
                  !reply.text.hasSuffix(" [durduruldu]"), speaker.speaking == nil else { return }
            let text = InterfaceMessageParser.parse(reply.text).compactMap { part -> String? in
                if case .prose(let value) = part { return value }
                return nil
            }.joined(separator: " ")
            if !text.isEmpty {
                spoken = reply.id
                speaker.toggle(id: reply.id, text: text)
            }
        }
        .onChange(of: readReply) { _, enabled in if !enabled { silence() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            input.stop()
        }
        .onChange(of: phase) { _, next in
            if next == .background { input.stop(); waiting = nil; silence() }
        }
        .onDisappear {
            input.stop()
            if !input.draft.isEmpty && runner.draftText.isEmpty {
                runner.draftText = input.draft
            }
            if spoken == speaker.speaking { silence() }
        }
    }
}
