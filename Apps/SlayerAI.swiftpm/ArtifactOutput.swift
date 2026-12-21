import Foundation
import SwiftUI
import UIKit
import CoreText
import PDFKit
import UniformTypeIdentifiers

enum ArtifactOutput {
    static func bytes(name: String, content: String) throws -> Data {
        guard ArtifactCore.validName(name), content.utf8.count <= ArtifactCore.limit else {
            throw WorkspaceError("Geçersiz dosya adı veya 1 MB metin sınırı aşıldı.")
        }
        let ext = (name as NSString).pathExtension.lowercased()
        if ext == "pdf" { return try pdf(content) }
        if DocumentEngine.extensions.contains(ext) { return try DocumentEngine.create(ext: ext, content: content) }
        guard FileStore.textExtensions.contains(ext) else { throw WorkspaceError("Bu çıktı biçimi desteklenmiyor.") }
        return Data(content.utf8)
    }

    private static func pdf(_ content: String) throws -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let area = CGRect(x: 44, y: 48, width: 507, height: 746)
        let lines = content.components(separatedBy: "\n")
        guard lines.count <= 15_000 else { throw WorkspaceError("PDF satır sınırı aşıldı.") }
        let body = NSMutableAttributedString(string: "")
        for (index, line) in lines.enumerated() {
            var text = line, size: CGFloat = 11.5
            var bold = false
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 3
            paragraph.paragraphSpacing = 5
            if line.hasPrefix("# ") { text = String(line.dropFirst(2)); size = 23; bold = true; paragraph.paragraphSpacing = 12 }
            else if line.hasPrefix("## ") { text = String(line.dropFirst(3)); size = 16; bold = true; paragraph.paragraphSpacingBefore = 9 }
            else if line.hasPrefix("### ") { text = String(line.dropFirst(4)); size = 13; bold = true; paragraph.paragraphSpacingBefore = 6 }
            else if line.hasPrefix("- ") { text = "• " + String(line.dropFirst(2)); paragraph.headIndent = 12 }
            let color = bold ? UIColor(red: 0.07, green: 0.32, blue: 0.40, alpha: 1) : UIColor(white: 0.15, alpha: 1)
            let font = bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
            body.append(NSAttributedString(string: text + (index < lines.count - 1 ? "\n" : ""), attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]))
        }
        if body.length == 0 { body.append(NSAttributedString(string: " ", attributes: [.font: UIFont.systemFont(ofSize: 12)])) }
        let framesetter = CTFramesetterCreateWithAttributedString(body as CFAttributedString)
        var offset = 0
        var pages = 0
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            while offset < body.length && pages < 400 {
                ctx.beginPage()
                let cg = ctx.cgContext
                cg.saveGState()
                cg.translateBy(x: 0, y: page.height)
                cg.scaleBy(x: 1, y: -1)
                cg.textMatrix = .identity
                let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: offset, length: 0), CGPath(rect: area, transform: nil), nil)
                CTFrameDraw(frame, cg)
                cg.restoreGState()
                let footer = NSAttributedString(string: "\(pages + 1)", attributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: UIColor.darkGray])
                footer.draw(at: CGPoint(x: page.width - 46 - footer.size().width, y: 810))
                let visible = CTFrameGetVisibleStringRange(frame)
                guard visible.length > 0 else { break }
                offset += visible.length
                pages += 1
            }
        }
        guard offset == body.length, let document = PDFDocument(data: data), document.pageCount == pages else {
            throw WorkspaceError("PDF bütünüyle oluşturulamadı (400 sayfa sınırı).")
        }
        return data
    }

    static func original(_ file: Attachment) throws -> Data {
        if let entry = MediaArchive.entry(file.id) { return try MediaArchive.originalData(entry) }
        let ext = (file.name as NSString).pathExtension.lowercased()
        guard file.kind != .image, !DocumentEngine.extensions.contains(ext),
              let data = FileStore.data(for: file) else { throw WorkspaceError("Orijinal dosya erişilebilir değil.") }
        return data
    }

    static func editable(_ file: Attachment) -> Bool {
        file.kind == .text && FileStore.textExtensions.contains((file.name as NSString).pathExtension.lowercased())
    }

    static func shareURL(name: String, bytes: Data) throws -> URL {
        guard ArtifactCore.validName(name) else { throw WorkspaceError("Geçersiz dosya adı.") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("SlayerExports", isDirectory: true)
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try bytes.write(to: url, options: .atomic)
        return url
    }
}

struct ArtifactExportSheet: View {
    let initialName: String
    let content: String
    var onSave: ((Attachment) -> Bool)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var format = "md"
    @State private var error = ""
    @State private var output: URL?
    @State private var saved = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Dosya adı (uzantısız)", text: $name)
                Picker("Biçim", selection: $format) {
                    Text("Markdown").tag("md")
                    Text("Düz metin").tag("txt")
                    Text("PDF").tag("pdf")
                    Text("Word").tag("docx")
                }
                Section("İçerik") { Text(String(content.prefix(3000))).textSelection(.enabled) }
                Button("Dışa aktarmaya hazırla") {
                    do {
                        let filename = name + "." + format
                        output = try ArtifactOutput.shareURL(name: filename, bytes: ArtifactOutput.bytes(name: filename, content: content))
                        error = ""
                    } catch { self.error = error.localizedDescription }
                }
                if let output {
                    ShareLink(item: output) { Label("Paylaş / Dosyalara kaydet", systemImage: "square.and.arrow.up") }
                    if let onSave {
                        Button(saved ? "Sohbete kaydedildi" : "Sohbet dosyalarına da kaydet") {
                            do {
                                let file = try FileStore.importData(Data(contentsOf: output), name: output.lastPathComponent)
                                saved = onSave(file)
                                if !saved { error = "Sohbet kaydı başarısız. Dışa aktarma kopyası kullanılabilir." }
                            } catch { self.error = error.localizedDescription }
                        }.disabled(saved)
                    }
                }
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            }
            .navigationTitle("Dışa aktar")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .onAppear { name = initialName }
            .onChange(of: name) { _, _ in output = nil; saved = false }
            .onChange(of: format) { _, _ in output = nil; saved = false }
        }
    }
}

struct ArtifactDetail: View {
    let file: Attachment
    var onSave: ((Attachment) -> Bool)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var original: Data?
    @State private var editing = false
    @State private var draft = ""
    @State private var name = ""
    @State private var output: URL?
    @State private var error = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(file.name).font(.headline)
                    Text(FileStore.sizeText(file.size)).foregroundStyle(.secondary)
                    if let output { ShareLink(item: output) { Label("Orijinali paylaş / kaydet", systemImage: "square.and.arrow.up") } }
                }
                if editing {
                    Section("Yeni sürüm — orijinal korunur") {
                        TextField("Yeni dosya adı", text: $name)
                        TextEditor(text: $draft).frame(minHeight: 240)
                        Button("Yeni sürümü kaydet") {
                            do {
                                guard name != file.name, (name as NSString).pathExtension.lowercased() == (file.name as NSString).pathExtension.lowercased() else {
                                    throw WorkspaceError("Farklı bir ad ve aynı uzantı gerekli.")
                                }
                                let data = try ArtifactOutput.bytes(name: name, content: draft)
                                let created = try FileStore.importData(data, name: name)
                                guard onSave?(created) == true else { throw WorkspaceError("Sohbet kaydı başarısız.") }
                                dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                } else {
                    if let original, ArtifactOutput.editable(file), let text = String(data: original, encoding: .utf8) {
                        Section("Önizleme") { Text(String(text.prefix(20_000))).textSelection(.enabled) }
                        if onSave != nil && original.count <= ArtifactCore.limit {
                            Button("Düzenle / yeni sürüm oluştur") {
                                draft = text
                                name = (file.name as NSString).deletingPathExtension + "-v2." + (file.name as NSString).pathExtension
                                editing = true
                            }
                        }
                    } else if DocumentEngine.extensions.contains((file.name as NSString).pathExtension.lowercased()), let preview = FileStore.extractText(file) {
                        Section("Belge metin önizlemesi") { Text(String(preview.prefix(20_000))).textSelection(.enabled) }
                    } else if file.kind == .pdf, let original, let preview = PDFDocument(data: original)?.string {
                        Section("PDF metin önizlemesi") { Text(String(preview.prefix(20_000))).textSelection(.enabled) }
                    }
                }
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            }
            .navigationTitle("Dosya")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .task {
                do {
                    let bytes = try ArtifactOutput.original(file)
                    original = bytes
                    output = try ArtifactOutput.shareURL(name: MediaArchive.entry(file.id)?.originalName ?? file.name, bytes: bytes)
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}
