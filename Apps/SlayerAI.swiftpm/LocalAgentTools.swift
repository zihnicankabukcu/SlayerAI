import Foundation
import SwiftUI
import UniformTypeIdentifiers
import SlayerKit

@MainActor final class FolderConnectCenter: ObservableObject {
    static let shared = FolderConnectCenter()
    @Published private(set) var isPresented = false
    private var continuation: CheckedContinuation<String, Never>?
    func request() async -> String {
        guard continuation == nil, !Task.isCancelled else { return "HATA: Klasör seçimi zaten açık veya iptal edildi." }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                self.isPresented = true
                if Task.isCancelled { self.cancel() }
            }
        } onCancel: {
            Task { @MainActor in self.cancel() }
        }
    }
    func selected(_ url: URL) {
        guard continuation != nil else { return }
        FolderStore.shared.add(url)
        let error = FolderStore.shared.error
        finish(error.isEmpty ? "Klasör seçimi tamamlandı. Bağlı klasörler: " + FolderStore.shared.folders.map(\.name).joined(separator: ", ") : "HATA: " + error)
    }
    func cancel() { finish("HATA: Kullanıcı klasör seçimini iptal etti. Yeniden isteme.") }
    private func finish(_ value: String) {
        let c = continuation; continuation = nil; isPresented = false; c?.resume(returning: value)
    }
}
struct FolderConnectSheet: View {
    @ObservedObject private var center = FolderConnectCenter.shared
    @State private var picking = false
    @State private var error = ""
    var body: some View {
        NavigationStack {
            Form {
                Text("Asistan bir klasöre erişmek istiyor. Yalnız senin seçtiğin klasör erişilebilir; dosya işlemleri mevcut izin kurallarına tabidir.")
                Button("Dosyalar veya iCloud Drive'dan klasör seç") { picking = true }
                if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            }
            .navigationTitle("Klasör bağlantısı")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("İptal") { center.cancel() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let url): center.selected(url)
                case .failure(let e): error = e.localizedDescription
                }
            }
        }
    }
}

enum LocalAgentTools {
    static let definitions: [AITool] = [
        AITool(name: "calculate_integer", description: "Tam sayı aritmetiği, kesin sonuç. Büyük sayıları string gönder. add, subtract, multiply. Hesap uydurma.", schema: #"{"type":"object","properties":{"a":{"type":"string"},"b":{"type":"string"},"operation":{"type":"string","enum":["add","subtract","multiply"]}},"required":["a","b","operation"]}"#),
        AITool(name: "random_integer", description: "Cihazın sistem rastgele sayı üreticisi ile min ve max dahil gerçek rastgele tam sayılar üret. RPG ve simülasyon için.", schema: #"{"type":"object","properties":{"min":{"type":"integer"},"max":{"type":"integer"},"count":{"type":"integer"}},"required":["min","max"]}"#),
        AITool(name: "create_artifact", description: "Sohbet dosyalarına metin/kod/CSV/JSON, biçimlendirilmiş PDF, Word (.docx), Excel (.xlsx), PowerPoint (.pptx) üret. PDF/Word content: Markdown başlıkları (#, ##, ###) ve - madde satırları. Word içinde tek satır --- sayfa sonu ekler. PowerPoint slaytında footer (90 karaktere kadar kaynak), Excel sayfasında autoFilter (boolean) kullanılabilir. Excel content: JSON string {\"sheets\":[{\"name\":\"Veri\",\"rows\":[[\"Başlık\",\"Değer\"],[\"A\",12]]}]} (sayılar gerçek hücre; açık {\"formula\":\"SUM(B2:B3)\"} nesnesi: yerel A1 aritmetik, SUM/AVERAGE/MIN/MAX/COUNT; normal metin asla formül olmaz. Sayfaya isteğe bağlı \"chart\":{\"type\":\"bar\",\"title\":\"Ölçüm\",\"categoryColumn\":1,\"valueColumns\":[2]} ekle, type bar veya line, sütunlar 1 tabanlı, ilk satır başlık; formül sonucu Excel açınca hesaplanır). PowerPoint content: JSON string {\"slides\":[{\"title\":\"Başlık\",\"bullets\":[\"Madde\"]}]} (en çok 30 slayt, 6 madde; başlık 100, madde 130 karakter). Kullanıcı açıkça dosya isterse kullan.", schema: #"{"type":"object","properties":{"name":{"type":"string"},"content":{"type":"string"}},"required":["name","content"]}"#),
        AITool(name: "revise_artifact", description: "list_files ile seçilen UTF-8 metin dosyasından yeni sürüm oluştur. Orijinal değişmez. append tam bayt ekler (gerekli satır sonlarını kendin yaz), replace yeni tam içerik. Farklı ad ve aynı uzantı gerekir; PDF/Office biçimine yazmaz.", schema: #"{"type":"object","properties":{"source_id":{"type":"string"},"name":{"type":"string"},"mode":{"type":"string","enum":["append","replace"]},"content":{"type":"string"}},"required":["source_id","name","mode","content"]}"#)
    ]
    private struct Number {
        let negative: Bool
        let digits: [Int]
        init?(_ s: String) {
            let body = (s.hasPrefix("-") || s.hasPrefix("+")) ? String(s.dropFirst()) : s
            guard !body.isEmpty, body.count <= 512, body.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
            var d = body.utf8.reversed().map { Int($0) - 48 }
            while d.count > 1 && d.last == 0 { d.removeLast() }
            digits = d; negative = s.hasPrefix("-") && d != [0]
        }
    }
    static func calculate(_ a: String, _ b: String, _ operation: String) -> String {
        guard let x = Number(a), let y = Number(b) else { return "HATA: 1–512 basamaklı tam sayılar gerekli." }
        var out: [Int] = []
        var negative = false
        if operation == "multiply" {
            out = Array(repeating: 0, count: x.digits.count + y.digits.count)
            for i in x.digits.indices { for j in y.digits.indices { out[i+j] += x.digits[i] * y.digits[j] } }
            for i in 0..<(out.count-1) { out[i+1] += out[i]/10; out[i] %= 10 }
            negative = x.negative != y.negative
        } else if operation == "add" || operation == "subtract" {
            let yNeg = operation == "subtract" ? !y.negative : y.negative
            if x.negative == yNeg {
                var carry = 0
                for i in 0..<max(x.digits.count, y.digits.count) {
                    let t = (i < x.digits.count ? x.digits[i] : 0) + (i < y.digits.count ? y.digits[i] : 0) + carry
                    out.append(t%10); carry = t/10
                }
                if carry > 0 { out.append(carry) }
                negative = x.negative
            } else {
                let xBigger = x.digits.count == y.digits.count ? !x.digits.reversed().lexicographicallyPrecedes(y.digits.reversed()) : x.digits.count > y.digits.count
                let u = xBigger ? x.digits : y.digits, v = xBigger ? y.digits : x.digits
                negative = xBigger ? x.negative : yNeg
                var borrow = 0
                for i in u.indices {
                    var t = u[i] - (i < v.count ? v[i] : 0) - borrow
                    borrow = t < 0 ? 1 : 0
                    if t < 0 { t += 10 }
                    out.append(t)
                }
            }
        } else { return "HATA: Bilinmeyen işlem." }
        while out.count > 1 && out.last == 0 { out.removeLast() }
        return (negative && out != [0] ? "-" : "") + out.reversed().map { String($0) }.joined()
    }
    static func random(_ a: [String: Any]) -> String {
        guard let lo = a["min"] as? Int, let hi = a["max"] as? Int, lo >= -1_000_000_000, hi <= 1_000_000_000, lo <= hi else { return "HATA: Geçerli min/max gerekli." }
        let count = a["count"] as? Int ?? 1
        guard (1...100).contains(count) else { return "HATA: count 1–100 olmalı." }
        var generator = SystemRandomNumberGenerator()
        return "VERIFIED · cihaz RNG · " + (0..<count).map { _ in String(Int.random(in: lo...hi, using: &generator)) }.joined(separator: ", ")
    }
}
