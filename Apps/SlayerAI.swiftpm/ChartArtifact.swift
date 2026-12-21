import Foundation
import UIKit
import PDFKit

enum ChartArtifact {
    static func make(_ a: [String: Any]) throws -> Data {
        guard let title = a["title"] as? String, !title.isEmpty, title.count <= 160,
              let unit = a["unit"] as? String, unit.count <= 60,
              let kind = a["kind"] as? String, ["line","bar"].contains(kind),
              let labels = a["labels"] as? [String], let values = a["values"] as? [Double],
              (2...100).contains(values.count), values.count == labels.count,
              labels.allSatisfy({ $0.count <= 120 }), values.allSatisfy({ $0.isFinite && abs($0) <= 1e100 }),
              let lo = values.min(), let hi = values.max() else { throw WorkspaceError("Geçersiz grafik verisi.") }
        var lower = kind == "bar" ? min(0,lo) : lo
        var upper = kind == "bar" ? max(0,hi) : hi
        if lower == upper { let pad = max(1, abs(lower) * 0.05); lower -= pad; upper += pad }
        let page = CGRect(x: 0, y: 0, width: 842, height: 595)
        let plot = CGRect(x: 100, y: 110, width: 690, height: 370)
        func y(_ v: Double) -> CGFloat { plot.maxY - CGFloat((v-lower)/(upper-lower))*plot.height }
        func x(_ i: Int) -> CGFloat { kind == "bar" ? plot.minX + (CGFloat(i)+0.5)*plot.width/CGFloat(values.count) : plot.minX + CGFloat(i)*plot.width/CGFloat(values.count-1) }
        let ink = UIColor(red: 0.08, green: 0.15, blue: 0.20, alpha: 1)
        let accent = UIColor(red: 0.02, green: 0.43, blue: 0.58, alpha: 1)
        func draw(_ s: String, _ rect: CGRect, _ size: CGFloat, bold: Bool = false) {
            let attrs: [NSAttributedString.Key: Any] = [.font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size), .foregroundColor: ink]
            (s as NSString).draw(in: rect, withAttributes: attrs)
        }
        let bytes = UIGraphicsPDFRenderer(bounds: page).pdfData { r in
            r.beginPage()
            let c = r.cgContext
            draw(title, CGRect(x: 60,y: 32,width: 720,height: 48), 22, bold: true)
            draw("Birim: " + unit, CGRect(x: 60,y: 81,width: 720,height: 25), 11)
            for t in 0...5 {
                let v = lower + (upper-lower)*Double(t)/5
                let yy = y(v)
                c.setStrokeColor(UIColor(white:0.87,alpha:1).cgColor); c.setLineWidth(0.8)
                c.move(to: CGPoint(x:plot.minX,y:yy)); c.addLine(to:CGPoint(x:plot.maxX,y:yy)); c.strokePath()
                draw(String(format:"%.4g",v), CGRect(x:8,y:yy-7,width:88,height:18), 10)
            }
            if kind == "bar" {
                let baseline = y(0), w = plot.width/CGFloat(values.count)*0.72
                c.setFillColor(accent.cgColor)
                for (i,v) in values.enumerated() {
                    c.fill(CGRect(x:x(i)-w/2,y:min(baseline,y(v)),width:w,height:abs(baseline-y(v))))
                }
            } else {
                c.setStrokeColor(accent.cgColor); c.setLineWidth(2.4)
                for (i,v) in values.enumerated() { let p = CGPoint(x:x(i),y:y(v)); if i == 0 { c.move(to:p) } else { c.addLine(to:p) } }
                c.strokePath()
                c.setFillColor(accent.cgColor)
                for (i,v) in values.enumerated() { c.fillEllipse(in:CGRect(x:x(i)-2.5,y:y(v)-2.5,width:5,height:5)) }
            }
            let stride = max(1, Int(ceil(Double(labels.count)/10)))
            for i in labels.indices where i % stride == 0 || i == labels.count-1 {
                draw(String(labels[i].prefix(13)), CGRect(x:max(0,x(i)-34),y:plot.maxY+8,width:70,height:32), 10)
            }
            draw("n=\(values.count) · Girilen veri; eksen ve çizim yerel hesaplandı.", CGRect(x:60,y:550,width:720,height:24), 11)
        }
        guard PDFDocument(data: bytes)?.pageCount == 1 else { throw WorkspaceError("Grafik PDF doğrulanamadı.") }
        return bytes
    }
}
