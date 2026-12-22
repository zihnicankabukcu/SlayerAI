import CoreImage
import SwiftUI
import UIKit
import PDFKit
import WebKit
import AVFoundation

enum ChatPalette {
    static let names = ["Okyanus", "Nane", "Lavanta", "Kehribar"]
    static func color(_ name: String) -> Color {
        switch name {
        case "Nane": return .mint
        case "Lavanta": return Color(red: 0.76, green: 0.66, blue: 1)
        case "Kehribar": return Color(red: 1, green: 0.75, blue: 0.42)
        default: return AssistantTheme.accent
        }
    }
}

struct StudioCamera: UIViewControllerRepresentable {
    let finish: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let finish: (UIImage?) -> Void
        init(_ finish: @escaping (UIImage?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish(info[.originalImage] as? UIImage)
        }
    }
}

@MainActor private final class StudioBrowser: NSObject, ObservableObject, WKNavigationDelegate {
    @Published var address = ""
    @Published var error = ""
    @Published var ready = false
    lazy var web: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        return view
    }()
    private func allowed(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", url.host != nil,
              url.user == nil, url.password == nil else { return false }
        return true
    }
    func open() {
        let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw.contains("://") ? raw : "https://" + raw), allowed(url) else {
            error = "Geçerli bir HTTPS adresi gir."
            return
        }
        error = ""
        ready = false
        web.load(URLRequest(url: url))
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame == false { decisionHandler(.allow); return }
        guard allowed(action.request.url), action.targetFrame != nil else { decisionHandler(.cancel); return }
        ready = false
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        address = webView.url?.absoluteString ?? ""
        ready = allowed(webView.url)
        error = ""
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError failure: Error) {
        error = failure.localizedDescription
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError failure: Error) {
        error = failure.localizedDescription
    }
}

private struct BrowserCanvas: UIViewRepresentable {
    let browser: StudioBrowser
    func makeUIView(context: Context) -> WKWebView { browser.web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct MediaStudio: View {
    @ObservedObject var runner: ChatRunner
    @Environment(\.dismiss) private var dismiss
    @StateObject private var browser = StudioBrowser()
    @State private var mode = 0
    @State private var pageRange = ""
    @State private var error = ""
    @State private var working = false
    @State private var pagePreview: UIImage?
    @State private var seconds = 3
    private var images: [Attachment] { runner.draftFiles.filter { $0.kind == .image } }
    private var pdf: Attachment? { runner.draftFiles.first { $0.kind == .pdf } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Picker("Araç", selection: $mode) {
                    Text("Web").tag(0)
                    Text("PDF").tag(1)
                    Text("Video").tag(2)
                }.pickerStyle(.segmented).onChange(of: mode) { _, _ in error = "" }
                if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.orange) }
                if working { ProgressView("Hazırlanıyor…") }
                switch mode {
                case 0: browserPanel
                case 1: pdfPanel
                default: videoPanel
                }
                Spacer(minLength: 0)
            }
            .padding().disabled(working)
            .navigationTitle("Çalışma masası")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() }.disabled(working) } }
        }.interactiveDismissDisabled(working)
    }

    @ViewBuilder private var browserPanel: some View {
        HStack {
            Button { browser.web.goBack() } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Geri")
            TextField("https://…", text: $browser.address).textFieldStyle(.roundedBorder)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit { browser.open() }
            Button("Aç") { browser.open() }
        }
        if !browser.error.isEmpty { Text(browser.error).font(.caption).foregroundStyle(.orange) }
        if let image = pagePreview {
            Image(uiImage: image).resizable().scaledToFit()
            HStack {
                Button("Vazgeç") { pagePreview = nil }
                Button("Görüntüyü taslağa ekle") { add(image.jpegData(compressionQuality: 0.9), "Sayfa.jpg") }
            }
        } else {
            BrowserCanvas(browser: browser)
            Text("Sayfayı sen yönetirsin. Yalnız seçtiğin görüntü sohbete eklenir.").font(.caption)
            Button("Görünen alanı önizle") {
                browser.web.takeSnapshot(with: nil) { image, failure in
                    pagePreview = image
                    error = failure?.localizedDescription ?? ""
                }
            }.disabled(!browser.ready)
        }
    }

    @ViewBuilder private var pdfPanel: some View {
        if let pdf {
            Label(pdf.name, systemImage: "doc.richtext")
            TextField("Sayfalar · 1,3-5,2", text: $pageRange).textFieldStyle(.roundedBorder)
            Button("Yeni PDF oluştur") {
                guard let bytes = FileStore.data(for: pdf), let source = PDFDocument(data: bytes),
                      !source.isEncrypted, source.allowsDocumentAssembly,
                      let pages = StudioPages.parse(pageRange, count: source.pageCount) else {
                    error = "Sayfa aralığı geçersiz veya belge korumalı. En fazla 100 farklı sayfa seç."
                    return
                }
                let output = PDFDocument()
                for index in pages {
                    guard let page = source.page(at: index)?.copy() as? PDFPage else { error = "Sayfa okunamadı."; return }
                    output.insert(page, at: output.pageCount)
                }
                add(output.dataRepresentation(), "Seçili sayfalar.pdf")
            }.buttonStyle(.borderedProminent)
            Text("Seçili sayfalar yazdığın sırayla ayrı bir dosyaya kopyalanır. Orijinal taslakta kalır.").font(.footnote)
        } else { Text("Önce mesaj taslağına bir PDF ekle.") }
    }

    @ViewBuilder private var videoPanel: some View {
        Text("Taslağındaki 2–12 fotoğrafı ekleme sırasıyla sessiz, 720p bir videoya dönüştür.")
        AttachmentStrip(files: images)
        Stepper("Fotoğraf başına \(seconds) saniye", value: $seconds, in: 1...8)
        Button("MP4 oluştur · \(images.count * seconds) sn") {
            let items = images
            working = true
            Task {
                defer { working = false }
                do {
                    let urls = items.map { FileStore.url(for: $0) }
                    let video = try await StudioMovie.render(urls, seconds: seconds)
                    add(video, "Sunum.mp4")
                } catch { self.error = error.localizedDescription }
            }
        }.disabled(!(2...12).contains(images.count)).buttonStyle(.borderedProminent)
    }

    private func add(_ data: Data?, _ name: String) {
        guard let data, !runner.busy, runner.editingID == nil else { error = "Taslağa eklenemedi."; return }
        do {
            runner.attach(try FileStore.importData(data, name: name), imported: true)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private enum StudioMovie {
    static func render(_ urls: [URL], seconds: Int) async throws -> Data {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1280, AVVideoHeightKey: 720
        ])
        let adapter = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 1280, kCVPixelBufferHeightKey as String: 720
        ])
        let failure = NSError(domain: "Studio", code: 1, userInfo: [NSLocalizedDescriptionKey: "Video oluşturulamadı. Fotoğrafları kontrol et."])
        guard writer.canAdd(input) else { throw failure }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? failure }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adapter.pixelBufferPool else { throw failure }
        let context = CIContext()
        let canvas = CGRect(x: 0, y: 0, width: 1280, height: 720)
        let black = CIImage(color: CIColor.black).cropped(to: canvas)
        for (index, url) in urls.enumerated() {
            let data = try WorkspaceStore.read(url)
            guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else { throw failure }
            let scale = min(1280 / image.extent.width, 720 / image.extent.height)
            let resized = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let centered = resized.transformed(by: CGAffineTransform(translationX: 640 - resized.extent.midX, y: 360 - resized.extent.midY))
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { throw failure }
            context.render(centered.composited(over: black), to: buffer)
            for tick in 0..<seconds {
                let clock = ContinuousClock()
                let deadline = clock.now.advanced(by: .seconds(15))
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing, clock.now < deadline else { throw failure }
                    try await Task.sleep(for: .milliseconds(20))
                }
                let time = CMTime(seconds: Double(index * seconds + tick), preferredTimescale: 600)
                guard adapter.append(buffer, withPresentationTime: time) else { throw writer.error ?? failure }
            }
        }
        writer.endSession(atSourceTime: CMTime(seconds: Double(urls.count * seconds), preferredTimescale: 600))
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? failure }
        return try Data(contentsOf: file)
    }
}
