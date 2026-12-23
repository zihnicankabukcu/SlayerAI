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
    @Published private(set) var utterance = UUID()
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

    func start(_ language: String, longForm: Bool = false, segment: Int = 1) {
        guard !active else { return }
        let id = UUID()
        token = id
        active = true
        hint = "İzinler kontrol ediliyor…"
        let before = draft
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
                        if final && !failed && longForm && self.draft != before {
                            self.advance(language, segment:segment)
                            return
                        }
                        if final || failed { self.stop() }
                        if final && !failed, let line, !line.isEmpty { self.utterance = UUID() }
                        if failed && !final { self.hint = "Tanıma durdu. Metni kontrol et." }
                    }
                }
                audio.prepare()
                try audio.start()
                hint = longForm ? "Uzun dikte · Bölüm \(segment)/10 · Otomatik gönderilmez" : "Dinliyorum · En fazla 55 sn"
                timeout = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 55_000_000_000)
                    guard let self, self.token == id else { return }
                    if longForm && self.draft != before { self.advance(language,segment:segment) }
                    else { self.stop(); self.hint = "Dinleme sona erdi. Taslağı kontrol et." }
                }
            } catch {
                stop()
                hint = error.localizedDescription
            }
        }
    }
    private func advance(_ language: String, segment: Int) {
        stop()
        guard segment < 10, UIApplication.shared.applicationState == .active else {
            hint = "Dikte tamamlandı. Metni kontrol et."
            return
        }
        start(language,longForm:true,segment:segment+1)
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
    @AppStorage("voice.gap") private var gap = 2
    @AppStorage("voice.rate") private var rate = 1.0
    @State private var longForm = false
    @State private var waiting: UUID?
    @State private var spoken: UUID?
    @State private var handsFree = false
    @State private var pause: Task<Void, Never>?
    @State private var pendingSend = false

    private func cancelSend() {
        pause?.cancel()
        pause = nil
        pendingSend = false
    }

    private var editableDraft: Binding<String> {
        Binding(get: { input.draft }, set: { newValue in
            cancelSend()
            if handsFree { handsFree = false }
            input.draft = newValue
        })
    }

    private func finishTurn() {
        cancelSend()
        guard phase == .active, !runner.busy, runner.unsavedReply == nil,
              !input.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        input.stop()
        if let id = submit(input.draft) {
            waiting = id
            input.draft = ""
            input.hint = ""
        }
    }

    private func stopLoop() {
        handsFree = false
        cancelSend()
        input.stop()
        waiting = nil
        silence()
    }

    private let languages = ["tr-TR", "en-US", "de-DE", "ru-RU", "fr-FR", "ja-JP", "zh-CN"]

    private func silence() {
        if let id = speaker.speaking { speaker.toggle(id: id, text: "") }
    }

    @ViewBuilder private var voiceOptions: some View {
        Picker("Dil", selection: $language) {
            ForEach(languages, id: \.self) { code in
                Text(Locale(identifier: "tr").localizedString(forLanguageCode: String(code.prefix(2))) ?? code).tag(code)
            }
        }.disabled(input.active).lineLimit(1)
        Spacer(minLength: 4)
        Button { readReply.toggle() } label: {
            Image(systemName: readReply ? "speaker.wave.2.fill" : "speaker.slash")
                .frame(width:44,height:44)
        }.accessibilityLabel(readReply ? "Yanıtı okumayı kapat" : "Yanıtı okumayı aç")
        Menu {
            Toggle("Uzun dikte · 10 bölüme kadar",isOn:$longForm)
                .disabled(handsFree || input.active || runner.busy)
            Picker("Göndermeden önce sessizlik",selection:$gap) {
                ForEach([1,2,3,5,8],id:\.self) { Text("\($0) sn").tag($0) }
            }.disabled(input.active)
            Picker("Okuma hızı",selection:$rate) {
                ForEach([0.75,1.0,1.15,1.3,1.5],id:\.self) { v in Text(String(format:"%.3g×",v)).tag(v) }
            }
        } label: { Image(systemName:"slider.horizontal.3").frame(minWidth:44,minHeight:44) }
        .accessibilityLabel("Ses ve dikte ayarları")
        Button {
            stopLoop()
            close(input.draft)
        } label: {
            Image(systemName: "xmark.circle.fill").font(.title2)
        }.accessibilityLabel("Taslağı klavyeye aktar")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) { voiceOptions }
            if longForm {
                Label("Uzun dikte · Bölüm geçişlerinde kısa kesinti olabilir. Göndermeden önce kontrol et.",systemImage:"waveform")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
            Toggle("Eller serbest · \(gap) sn sessizlikte otomatik gönder", isOn: $handsFree)
                .font(.footnote)
                .disabled(!handsFree && (input.active || !input.draft.isEmpty || runner.busy))
                .onChange(of: handsFree) { _, enabled in
                    if enabled { silence(); readReply = true; input.start(language) }
                    else { stopLoop() }
                }
            }
            Text(input.hint.isEmpty ? "Ses cihazda yazıya çevrilir. Yalnız gönderdiğin metin sohbete eklenir." : input.hint)
                .font(.caption).foregroundStyle(input.active ? Color.orange : Color.secondary)
            if pendingSend {
                Button { cancelSend(); handsFree = false } label: {
                    Label("Otomatik gönderimi iptal et",systemImage:"xmark.circle")
                }.font(.footnote).foregroundStyle(.orange)
            }
            TextField("Konuş veya yaz…", text: editableDraft, axis: .vertical)
                .lineLimit(1...4).disabled(input.active)
                .padding(10).background(AssistantTheme.field, in: RoundedRectangle(cornerRadius: 14))
            HStack {
                Button {
                    if input.active { cancelSend(); handsFree = false; input.stop() }
                    else { cancelSend(); spoken = nil; silence(); input.start(language,longForm:longForm) }
                } label: {
                    Label(input.active ? "Bitir" : (speaker.speaking != nil ? "Sözünü kes" : "Konuş"), systemImage: input.active ? "stop.fill" : "mic.fill")
                }.disabled(runner.busy).tint(input.active ? Color.red : AssistantTheme.accent)
                if speaker.speaking != nil {
                    Button { spoken = nil; silence() } label: { Image(systemName: "speaker.slash.fill") }
                        .accessibilityLabel("Okumayı durdur")
                }
                Spacer()
                if runner.busy {
                    Button("Durdur") { waiting = nil; runner.stop() }.tint(.red)
                } else {
                    Button("Gönder") {
                        finishTurn()
                    }.buttonStyle(.borderedProminent)
                    .disabled(runner.unsavedReply != nil || input.active || input.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.buttonStyle(.bordered).controlSize(.large)
        }
        .onChange(of: input.active) { _, listening in
            if !listening && !input.hint.isEmpty { cancelSend() }
        }
        .onChange(of: gap) { _,_ in cancelSend() }
        .onChange(of: input.utterance) { _, _ in
            guard handsFree, !input.active else { return }
            cancelSend()
            let transcript = input.draft
            pendingSend = true
            pause = Task { @MainActor in
                try? await Task.sleep(for: .seconds(max(1,min(8,gap))))
                guard !Task.isCancelled else { return }
                pendingSend = false
                guard handsFree, !input.active, input.draft == transcript else { return }
                finishTurn()
            }
        }
        .onChange(of: input.draft) { _, line in
            guard input.active else { return }
            cancelSend()
            guard handsFree, !line.isEmpty else { return }
            pendingSend = true
            pause = Task { @MainActor in
                try? await Task.sleep(for: .seconds(max(1,min(8,gap))))
                guard !Task.isCancelled else { return }
                pendingSend = false
                guard handsFree, input.active, line == input.draft else { return }
                finishTurn()
            }
        }
        .onChange(of: speaker.speaking) { previous, current in
            guard handsFree, let previous, previous == spoken, current == nil,
                  phase == .active, !runner.busy, !input.active, input.draft.isEmpty else { return }
            spoken = nil
            input.start(language)
        }
        .onChange(of: runner.busy) { _, busy in
            if busy { cancelSend(); input.stop(); return }
            defer { waiting = nil }
            guard !input.active, readReply, phase == .active, let waiting, let reply = messages.last,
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
        .onChange(of: readReply) { _, enabled in if !enabled { handsFree = false; silence() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            stopLoop()
        }
        .onChange(of: phase) { _, next in
            if next != .active && (handsFree || longForm || next == .background) { stopLoop() }
        }
        .onDisappear {
            cancelSend()
            input.stop()
            if !input.draft.isEmpty && runner.draftText.isEmpty {
                runner.draftText = input.draft
            }
            if spoken == speaker.speaking { silence() }
        }
    }
}
