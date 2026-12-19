import Foundation

/// Oyun motoru kuralları. Sonucu (başarı/başarısızlık, hasar, XP, kredi, öldürme, süre)
/// yapay zekâ değil bu kod belirler; anlatıcıya yalnızca "bunu anlat" diye verilir.
enum RPGRules {
    static let risks = ["YOK", "DÜŞÜK", "ORTA", "YÜKSEK", "KRİTİK"]
    static func rank(_ risk: String) -> Int { risks.firstIndex(of: risk) ?? 0 }

    /// Eylem metninden ilgili beceriyi seçer (anahtar kelime eşleşmesi).
    static func skill(for text: String) -> String? {
        let t = RPGCodex.norm(text)
        let table: [(String, [String])] = [
            ("Ateşli Silahlar", ["ates et", "nisan", "tufek", "tabanca", "silah", "pompali", "mermi"]),
            ("Yakın Muharebe", ["vur", "yumruk", "bicak", "bogus", "saldir", "tekme", "darbe"]),
            ("Kimya", ["kimya", "analiz", "numune", "ornek", "reaksiyon", "cozelti", "madde", "sentez"]),
            ("Fizik", ["fizik", "enerji", "yarik", "anomali", "radyasyon", "olcum"]),
            ("Biyoloji", ["biyoloji", "yara", "kan", "doku", "ceset", "tedavi", "ilk yardim"]),
            ("Teknoloji", ["terminal", "bilgisayar", "kayit", "sistem", "hack", "veri", "kod", "kamera", "kilit"]),
            ("Mühendislik", ["tamir", "onar", "devre", "kablo", "mekanizma", "kapi", "havalandirma", "izgara"]),
            ("Çeviklik", ["kac", "kos", "atla", "tirman", "sakla", "gizlice", "sessizce", "sur"]),
            ("Kuvvet", ["kaldir", "it", "zorla", "kir", "tas", "cek"]),
            ("İletişim", ["konus", "sor", "anlat", "ikna", "acikla", "soyle", "guven"]),
            ("Diplomasi", ["pazarlik", "anlasma", "uzlas", "teklif"]),
            ("Stres Kontrolü", ["sakin", "nefes", "panik", "korku"]),
            ("Odaklanma", ["dinle", "incele", "gozlem", "izle", "ara", "bak"]),
        ]
        var best: (String, Int)? = nil
        for (name, keys) in table {
            let hits = keys.filter { t.contains($0) }.count
            if hits > 0 && hits > (best?.1 ?? 0) { best = (name, hits) }
        }
        return best?.0
    }

    /// Risk tabanı + beceriye göre başarı eşiği (d100, eşik ve üstü başarı).
    static func threshold(risk: String, skill: String?, state: RPGState) -> Int {
        let base = ["YOK": 10, "DÜŞÜK": 30, "ORTA": 50, "YÜKSEK": 65, "KRİTİK": 80][risk] ?? 50
        let level = skill.flatMap { state.skills[$0] } ?? 40
        return min(95, max(6, base + (40 - level) / 2))
    }

    struct Outcome {
        var label = "TAMAMLANDI"       // anlatıcıya gidecek kısa sonuç
        var success = true
        var critical = false
        var xp = 0
        var hp = 0
        var credits = 0
        var kills = 0
        var killed: String? = nil
        var skill: String? = nil
        var narratorBrief = ""       // anlatıcı için kesin talimat
    }

    /// Bekleyen karar ve zarlardan kesin sonucu hesaplar. Aynı zarla hep aynı sonucu verir.
    static func outcome(state s: RPGState, pending p: RPGPending) -> Outcome {
        var o = Outcome()
        let risk = p.risk ?? "YOK"
        o.skill = p.skill
        let check = p.dice.first { $0.threshold != nil }
        if let d = check {
            let r = d.result
            o.success = r == "SUCCESS" || r == "CRITICAL SUCCESS"
            o.critical = r.hasPrefix("CRITICAL")
            o.label = ["CRITICAL FAILURE": "KRİTİK BAŞARISIZLIK", "CRITICAL SUCCESS": "KRİTİK BAŞARI",
                       "SUCCESS": "BAŞARI", "FAILURE": "BAŞARISIZLIK"][r] ?? r
        }
        let margin = check.map { abs($0.value - ($0.threshold ?? 50)) } ?? 0
        let rk = rank(risk)

        if let action = p.combatAction {
            // Çatışma turu
            let parts = action.components(separatedBy: "|")
            let primary = parts.first ?? "ATTACK"
            let target = parts.count > 1 ? parts[1] : ""
            switch (primary, o.success) {
            case ("ATTACK", true), ("FIRING RETREAT", true):
                if !target.isEmpty && (o.critical || margin >= 15 || primary == "ATTACK") {
                    o.killed = target; o.kills = 1; o.xp = 20 + (o.critical ? 15 : 0)
                } else { o.xp = 8 }
            case ("ATTACK", false), ("SPECIAL ACTION", false):
                o.hp = -(8 + margin / 3 + (o.critical ? 12 : 0))
            case ("DEFEND", true): o.xp = 5
            case ("DEFEND", false): o.hp = -(4 + margin / 5)
            case ("RETREAT", _), ("FIRING RETREAT", false):
                o.hp = o.success ? 0 : -(5 + margin / 4)
            default: o.xp = o.success ? 10 : 2
            }
            o.hp = max(-60, o.hp)
        } else if check != nil {
            if o.success {
                o.xp = [2, 5, 12, 25, 40][rk] + (o.critical ? 10 : 0)
            } else {
                o.xp = [1, 2, 4, 8, 12][rk]            // başarısızlıktan da öğrenilir
                let base = [0, 0, 5, 10, 18][rk]
                o.hp = base == 0 ? 0 : -(base + margin / 4 + (o.critical ? base : 0))
                o.hp = max(-50, o.hp)
            }
        } else if !p.opening && !p.gmOnly {
            o.xp = rk >= 1 ? 3 : 1
        }
        if p.counterContractID != nil { o.hp = 0; o.xp = min(o.xp, 5) }   // pazarlık yaralamaz
        o.narratorBrief = brief(o, risk: risk, check: check != nil, combat: p.combatAction != nil)
        return o
    }

    private static func brief(_ o: Outcome, risk: String, check: Bool, combat: Bool) -> String {
        var lines: [String] = []
        if check {
            lines.append("Eylemin sonucu: \(o.label)\(o.skill.map { " (\($0))" } ?? "").")
            if o.success {
                lines.append(o.critical ? "Beklenenden çok daha iyi gidiyor; küçük ama somut bir avantaj kazanılıyor." : "Eylem amacına ulaşıyor.")
            } else {
                lines.append(o.critical ? "İşler kötü gidiyor; durumu ciddi biçimde zorlaştıran bir aksilik oluyor." : "Eylem amacına ulaşmıyor ya da bedeli oluyor.")
            }
        } else {
            lines.append("Bu eylem için zar atılmadı: doğal sonucunu anlat, ani bir felaket ya da ödül ekleme.")
        }
        if let k = o.killed { lines.append("\(k) bu turda etkisiz hâle geliyor / ölüyor.") }
        if o.hp < 0 {
            let sev = o.hp <= -25 ? "ağır" : (o.hp <= -12 ? "orta derecede" : "hafif")
            lines.append("Oyuncu karakteri \(sev) yaralanıyor (yarayı somut ama abartısız göster).")
        } else {
            lines.append("Oyuncu karakteri bu sahnede YARALANMIYOR.")
        }
        lines.append("Bunlar dışında yara, ölüm, eşya, para veya ödül UYDURMA; sayı söyleme.")
        return lines.joined(separator: "\n")
    }
}
