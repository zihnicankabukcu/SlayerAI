import Foundation
import SlayerKit

enum ScientificTools {
    static let definition = AITool(name: "analyze_numbers", description: "Cihazda gerçek istatistik hesaplar. x: 1–10000 sonlu sayılar; isteğe bağlı eş uzunlukta y ile Pearson r ve doğrusal regresyon (y = slope*x + intercept). Örnek/popülasyon standart sapması ayrı. Bilimsel yaklaşık Double sonuçları, büyük kesin tam sayılar için calculate_integer.", schema: #"{"type":"object","properties":{"x":{"type":"array","items":{"type":"number"},"minItems":1,"maxItems":10000},"y":{"type":"array","items":{"type":"number"},"minItems":1,"maxItems":10000}},"required":["x"]}"#)
    static func run(_ arguments: [String: Any]) -> String {
        func parse(_ raw: Any?) -> [Double]? {
            guard let a = raw as? [Double], (1...10000).contains(a.count), a.allSatisfy({ $0.isFinite && abs($0) <= 1e100 }) else { return nil }
            return a
        }
        guard let x = parse(arguments["x"]) else { return "HATA: x için 1–10000 sonlu sayı gerekli (|x| ≤ 1e100)." }
        struct Stats {
            let mean: Double
            let m2: Double
            let min: Double
            let max: Double
            let median: Double
            init(_ a: [Double]) {
                var m = 0.0, v = 0.0
                for (i, z) in a.enumerated() {
                    let delta = z - m
                    m += delta / Double(i + 1)
                    v += delta * (z - m)
                }
                let sorted = a.sorted(), n = a.count
                mean = m; m2 = Swift.max(0,v); min = sorted[0]; max = sorted[n-1]
                median = n % 2 == 0 ? (sorted[n/2-1] + sorted[n/2])/2 : sorted[n/2]
            }
            func report(_ n: Int) -> String {
                "n=\(n), mean=\(mean), median=\(median), min=\(min), max=\(max), population_sd=\(sqrt(m2/Double(n))), sample_sd=" + (n > 1 ? String(sqrt(m2/Double(n-1))) : "UNDEFINED")
            }
        }
        let sx = Stats(x)
        var out = "HESAPLANDI · yerel Swift Double (yaklaşık)\nx: " + sx.report(x.count)
        if arguments["y"] != nil {
            guard let y = parse(arguments["y"]), y.count == x.count else { return "HATA: y sonlu ve x ile aynı uzunlukta olmalı." }
            let sy = Stats(y)
            out += "\ny: " + sy.report(y.count)
            guard x.count > 1, sx.m2 > 0 else { return out + "\nRegresyon ve korelasyon tanımsız: x varyansı yok." }
            let cross = zip(x,y).reduce(0.0) { $0 + ($1.0-sx.mean)*($1.1-sy.mean) }
            let slope = cross / sx.m2
            let intercept = sy.mean - slope * sx.mean
            out += "\nslope=\(slope), intercept=\(intercept)"
            if sy.m2 > 0 {
                let r = cross / sqrt(sx.m2) / sqrt(sy.m2)
                if r.isFinite { let clipped = Swift.max(-1, Swift.min(1,r)); out += "\nPearson_r=\(clipped), R²=\(clipped*clipped)" }
                else { out += "\nPearson_r=UNDEFINED" }
            } else { out += "\nPearson_r=UNDEFINED (y varyansı yok)" }
        }
        return out
    }
}
