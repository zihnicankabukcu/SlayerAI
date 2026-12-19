import Foundation

// MARK: - Ekonomi (SAVE1 V12.6 ekonomisinin sade, motor tarafından yürütülen hâli)
// Ücret, fiyat, stok ve pazarlık sonucu kodda hesaplanır; anlatıcı yalnızca işvereni ve satıcıyı canlandırır.

struct RPGContract: Codable, Identifiable, Equatable {
    var id = UUID()
    var employer: String
    var title: String
    var tier: Int            // 0…5  (C00…C05)
    var scope: Double        // 1.00 veya 1.10–1.25
    var urgency: Double      // 1.00 veya 1.10–1.20
    var reward: Int
    var status: String       // OFFERED, ACCEPTED, COMPLETED, FAILED, REJECTED, EXPIRED
    var source: String       // BOARD, STORY
    var offeredDay: Int
    var expiresDay: Int
    var negotiated = false

    var code: String { String(format: "C%02d", tier) }
    var risk: String { ["YOK", "DÜŞÜK", "ORTA", "YÜKSEK", "KRİTİK", "KRİTİK"][min(5, max(0, tier))] }
    var minutes: Int { [60, 90, 150, 240, 300, 360][min(5, max(0, tier))] }
}

struct MarketItem: Identifiable {
    let id: String
    let category: String
    let name: String
    let pack: String
    let base: Int
    let access: String
}

enum RPGEconomy {
    static let tierNames = ["Rutin", "Düşük", "Orta", "Yüksek", "Kritik", "Stratejik"]
    static let tierRef: [Double] = [30, 55, 100, 180, 280, 400]

    /// P_ref = round_half_up(B_risk × K_scope × K_urgency)
    static func reward(tier: Int, scope: Double, urgency: Double) -> Int {
        Int((tierRef[min(5, max(0, tier))] * scope * urgency).rounded(.toNearestOrAwayFromZero))
    }

    // MARK: Kararlı (yeniden açılışta değişmeyen) sözde rastgele
    static func stable(_ parts: Any...) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in parts.map({ "\($0)" }).joined(separator: "|").utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return h
    }
    static func unit(_ parts: Any...) -> Double { Double(stable(parts) % 10_000) / 10_000 }

    // MARK: Pazar kataloğu (SAVE1 fiyat bankası)
    static let catalog: [MarketItem] = [
        .init(id: "WP01", category: "Silah", name: "Standart tabanca", pack: "1", base: 25, access: "güvenlik/operasyon"),
        .init(id: "AX01", category: "Silah", name: "Tekli balta", pack: "1", base: 10, access: "teknik/güvenlik"),
        .init(id: "W02", category: "Silah", name: "Pompalı tüfek (8)", pack: "1", base: 65, access: "güvenlik/operasyon"),
        .init(id: "W01", category: "Silah", name: "Taarruz tüfeği", pack: "1", base: 80, access: "güvenlik/operasyon"),
        .init(id: "W05", category: "Silah", name: "Super Shotgun (2)", pack: "1", base: 100, access: "güvenlik/operasyon"),
        .init(id: "W04", category: "Silah", name: "Elektrikli testere", pack: "1", base: 120, access: "güvenlik/teknik"),
        .init(id: "W03", category: "Silah", name: "Plazma tüfeği", pack: "1", base: 165, access: "ileri, sınırlı tedarik"),
        .init(id: "W06", category: "Silah", name: "Ağır launcher", pack: "1", base: 350, access: "ağır/ileri, koşullu"),
        .init(id: "AR01", category: "Zırh", name: "Temel güvenlik zırhı", pack: "1", base: 60, access: "standart ikmal"),
        .init(id: "AR02", category: "Zırh", name: "Ağır güvenlik zırhı", pack: "1", base: 160, access: "gelişmiş"),
        .init(id: "AR03", category: "Zırh", name: "İleri kompozit zırh", pack: "1", base: 275, access: "ileri/sınırlı"),
        .init(id: "SH01", category: "Kalkan", name: "Kişisel enerji kalkanı", pack: "1", base: 125, access: "teknik/güvenlik"),
        .init(id: "SH02", category: "Kalkan", name: "Gelişmiş kalkan", pack: "1", base: 240, access: "ileri/sınırlı"),
        .init(id: "AM-WP01", category: "Mühimmat", name: "Tabanca mühimmatı", pack: "12 birim", base: 1, access: "operasyon desteği öncelikli"),
        .init(id: "AM-W01", category: "Mühimmat", name: "Tüfek mühimmatı", pack: "24 birim", base: 2, access: "operasyon desteği öncelikli"),
        .init(id: "AM-W02-W05", category: "Mühimmat", name: "Pompalı mühimmatı", pack: "8 birim", base: 2, access: "operasyon desteği öncelikli"),
        .init(id: "AM-W03", category: "Mühimmat", name: "Plazma kaynağı", pack: "60 birim", base: 4, access: "yetkili destek"),
        .init(id: "CELL-W04", category: "Mühimmat", name: "Testere hücresi", pack: "1", base: 5, access: "standart destek"),
        .init(id: "AM-W06", category: "Mühimmat", name: "Launcher kaynağı", pack: "4 birim", base: 8, access: "sınırlı ileri destek"),
        .init(id: "MED01", category: "Sağlık", name: "Standart medkit", pack: "1", base: 0, access: "yetkili standart destek"),
        .init(id: "MED02", category: "Sağlık", name: "Gelişmiş medkit", pack: "1", base: 8, access: "özel/ileri"),
        .init(id: "KIT-A1", category: "Bakım", name: "Zırh onarım kiti", pack: "1", base: 3, access: "standart onarım ücretsizse ücret yok"),
        .init(id: "KIT-S1", category: "Bakım", name: "Kalkan şarj kiti", pack: "1", base: 3, access: "standart şarj ücretsizse ücret yok"),
        .init(id: "B01", category: "Booster", name: "BELLUM", pack: "1", base: 12, access: "nadir"),
        .init(id: "B02", category: "Booster", name: "RECOVERY", pack: "1", base: 8, access: "nadir"),
        .init(id: "B03", category: "Booster", name: "CORPUS", pack: "1", base: 10, access: "nadir"),
        .init(id: "B04", category: "Booster", name: "RATIO", pack: "1", base: 12, access: "nadir"),
        .init(id: "B05", category: "Booster", name: "VOLUNTAS", pack: "1", base: 8, access: "nadir"),
        .init(id: "MD03", category: "Teknoloji", name: "Saha analiz modülü", pack: "1", base: 35, access: "teknik/araştırma"),
        .init(id: "FOOD-MEAL", category: "Gıda", name: "Hazır öğün", pack: "1 porsiyon", base: 0, access: "temel destek"),
        .init(id: "FOOD-WATER", category: "Gıda", name: "İçme suyu", pack: "1 L", base: 0, access: "temel destek"),
        .init(id: "FOOD-BREAD", category: "Gıda", name: "Ekmek", pack: "1 adet", base: 0, access: "temel destek"),
        .init(id: "FOOD-COFFEE-STD", category: "Gıda", name: "Normal kahve", pack: "250 g", base: 0, access: "koşullu destek"),
        .init(id: "FD-01", category: "Gıda", name: "Özel kahve", pack: "250 g", base: 2, access: "kişisel alış"),
        .init(id: "FD-02", category: "Gıda", name: "Özel siyah çay", pack: "100 g", base: 1, access: "kişisel alış"),
        .init(id: "FD-03", category: "Gıda", name: "Çikolata", pack: "1 paket", base: 1, access: "kişisel alış"),
        .init(id: "HOME-01", category: "Ev", name: "Seramik kahve kupası", pack: "1", base: 1, access: "kişisel alış"),
        .init(id: "HOME-02", category: "Ev", name: "Yumuşak battaniye", pack: "1", base: 4, access: "isteğe bağlı"),
        .init(id: "HOME-03", category: "Ev", name: "Sıcak ışıklı masa lambası", pack: "1", base: 5, access: "isteğe bağlı"),
        .init(id: "GIFT-BOOK", category: "Hediye", name: "Kitap", pack: "1", base: 2, access: "gerçek erişim"),
        .init(id: "GIFT-HAND", category: "Hediye", name: "Yerel el işi", pack: "1", base: 2, access: "gerçek erişim"),
        .init(id: "GIFT-DECOR", category: "Hediye", name: "Küçük dekoratif eşya", pack: "1", base: 3, access: "gerçek erişim"),
        .init(id: "GIFT-BRACELET", category: "Hediye", name: "Sade bileklik", pack: "1", base: 5, access: "koşullu"),
        .init(id: "GIFT-NECKLACE", category: "Hediye", name: "Sade kolye", pack: "1", base: 8, access: "koşullu"),
    ]
    static let categoryOrder = ["Silah", "Zırh", "Kalkan", "Mühimmat", "Sağlık", "Bakım", "Booster", "Teknoloji", "Gıda", "Ev", "Hediye"]

    // MARK: Pazar durumu
    static let marketWords = ["pazar", "market", "s18", "dükkan", "dukkan", "mağaza", "magaza", "yerleşke", "yerleske", "çarşı", "carsi", "ikmal", "depo"]
    static func marketOpen(_ s: RPGState) -> Bool {
        guard !s.combat else { return false }
        let l = RPGCodex.norm(s.location)
        return marketWords.contains { l.contains(RPGCodex.norm($0)) }
    }

    /// K_market: normal 1; bolluk 0.80–0.95; kıtlık 1.05–1.25. Felaket döneminde silah/booster kıt.
    static func marketFactor(_ item: MarketItem, _ s: RPGState) -> Double {
        let u = unit(s.campaignID, s.day, item.category)
        switch item.category {
        case "Silah", "Zırh", "Kalkan", "Booster": return 1.05 + 0.20 * u
        case "Gıda", "Ev": return u < 0.3 ? 0.80 + 0.15 * u / 0.3 : 1
        default: return u < 0.25 ? 1.05 + 0.2 * u * 4 : 1
        }
    }
    static func price(_ item: MarketItem, _ s: RPGState) -> Int {
        guard item.base > 0 else { return 0 }
        return max(1, Int((Double(item.base) * marketFactor(item, s)).rounded(.toNearestOrAwayFromZero)))
    }
    /// Satıcı geri alış: taban fiyatın %40–70'i.
    static func sellPrice(_ item: MarketItem, _ s: RPGState) -> Int {
        guard item.base > 0 else { return 0 }
        return max(1, Int((Double(item.base) * (0.40 + 0.30 * unit(s.campaignID, s.day, item.id, "sell"))).rounded(.down)))
    }
    /// Günlük sonlu stok.
    static func dailyStock(_ item: MarketItem, _ s: RPGState) -> Int {
        let u = unit(s.campaignID, s.day, item.id, "stock")
        let range: ClosedRange<Int>
        switch item.category {
        case "Silah": range = item.base >= 150 ? 0...1 : 0...2
        case "Zırh", "Kalkan": range = 0...1
        case "Booster": range = u < 0.7 ? 0...0 : 1...1
        case "Mühimmat": range = 4...16
        case "Sağlık": range = 2...6
        case "Gıda": range = 6...20
        default: range = 1...4
        }
        return range.lowerBound + Int(u * Double(range.upperBound - range.lowerBound + 1)) % (range.upperBound - range.lowerBound + 1)
    }
    static func remaining(_ item: MarketItem, _ s: RPGState) -> Int {
        let used = s.marketDay == s.day ? (s.marketUsed?[item.id] ?? 0) : 0
        return max(0, dailyStock(item, s) - used)
    }

    static func buy(_ item: MarketItem, qty: Int, _ s: inout RPGState) throws -> String {
        guard marketOpen(s) else { throw RPGError.message("Bu konumda pazar yok.") }
        guard qty > 0, qty <= remaining(item, s) else { throw RPGError.message("Yeterli stok yok.") }
        let total = price(item, s) * qty
        guard total <= s.credits else { throw RPGError.message("Yetersiz kredi: \(total) CR gerekli, \(s.credits) CR var.") }
        if item.base == 0 {
            let taken = s.marketDay == s.day ? (s.marketUsed?[item.id] ?? 0) : 0
            guard taken + qty <= 3 else { throw RPGError.message("Ücretsiz destek günlük en fazla 3 birim.") }
        }
        if s.marketDay != s.day { s.marketDay = s.day; s.marketUsed = [:] }
        s.marketUsed?[item.id, default: 0] += qty
        s.credits -= total
        s.inventory[item.name, default: 0] += qty
        s.note("ECONOMY", "\(item.base == 0 ? "Destek" : "Alış") · \(item.name) ×\(qty)\(total > 0 ? " · −\(total) CR" : " · ücretsiz")")
        return item.base == 0 ? "\(item.name) ×\(qty) ücretsiz destekten alındı." : "\(item.name) ×\(qty) alındı · −\(total) CR"
    }

    static func sell(_ item: MarketItem, _ s: inout RPGState) throws -> String {
        guard marketOpen(s) else { throw RPGError.message("Bu konumda pazar yok.") }
        guard (s.inventory[item.name] ?? 0) > 0 else { throw RPGError.message("Envanterde yok.") }
        let p = sellPrice(item, s)
        guard p > 0 else { throw RPGError.message("Destek ürünü satılamaz.") }
        let left = (s.inventory[item.name] ?? 0) - 1
        if left == 0 { s.inventory.removeValue(forKey: item.name) } else { s.inventory[item.name] = left }
        s.credits += p
        s.note("ECONOMY", "Satış · \(item.name) · +\(p) CR")
        return "\(item.name) satıldı · +\(p) CR"
    }

    // MARK: Görev panosu
    static let boardTemplates: [[(String, String)]] = [
        [("S01 Analitik Kimya", "Numune analiz vardiyası"), ("S11 Hidroponik", "Besin çözeltisi ölçüm ve kayıt"), ("S17 Kütüphane", "Hasarlı veri arşivinin tasnifi"), ("Yerleşke yönetimi", "Su arıtma ünitesi kimyasal kontrolü")],
        [("S12 Lojistik", "Depo envanter sayımı ve hasar raporu"), ("S15 Yaşam Destek", "Hava filtresi değişim ekibine eşlik"), ("S10 Sivil", "Kayıp kişi listesinin terminalden derlenmesi"), ("S20 Su", "Pompa istasyonu basınç ölçümü")],
        [("S09 Metro", "Kapalı istasyondan erzak kasası taşıma"), ("S06 Hastane", "İlaç deposuna eşlikli giriş"), ("S03 Reaktör", "Sensör ağının arızalı düğümlerini bulma"), ("S23 Bakım", "Hasarlı araçtan parça sökme")],
        [("S07 Askerî", "Düşmüş devriyenin kimlik ve ekipmanını geri getirme"), ("S09 Metro", "Tünelde kaybolan bakım ekibini arama"), ("S16 Gizli Araştırma", "Mühürlü laboratuvardan numune kurtarma")],
        [("S02 Egzotik Enerji", "Kararsız anomali ölçümünü yerinde alma"), ("S03 Reaktör", "Kritik veri çekirdeğini reaktör katından çıkarma")],
    ]
    /// Her gün 07:00 sonrası panoyu yeniler; süresi geçenleri kapatır. Kalıcı ve tekrar üretilmez.
    static func refreshBoard(_ s: inout RPGState) {
        var list = s.contracts ?? []
        for i in list.indices where list[i].status == "OFFERED" && list[i].expiresDay < s.day { list[i].status = "EXPIRED" }
        if s.boardDay != s.day {
            s.boardDay = s.day
            let count = 2 + Int(unit(s.campaignID, s.day, "count") * 3)  // 2–4
            for k in 0..<count {
                let u = unit(s.campaignID, s.day, k, "tier")
                let tier = u < 0.25 ? 0 : u < 0.55 ? 1 : u < 0.82 ? 2 : u < 0.95 ? 3 : 4
                let pool = boardTemplates[tier]
                let (employer, title) = pool[Int(unit(s.campaignID, s.day, k, "pick") * Double(pool.count)) % pool.count]
                if list.contains(where: { $0.title == title && $0.status == "OFFERED" }) { continue }
                let scope = unit(s.campaignID, s.day, k, "scope") < 0.3 ? 1.10 + 0.15 * unit(s.campaignID, s.day, k, "sv") : 1.0
                let urgency = unit(s.campaignID, s.day, k, "urg") < 0.25 ? 1.10 + 0.10 * unit(s.campaignID, s.day, k, "uv") : 1.0
                list.append(RPGContract(employer: employer, title: title, tier: tier, scope: scope, urgency: urgency,
                                        reward: reward(tier: tier, scope: scope, urgency: urgency), status: "OFFERED",
                                        source: "BOARD", offeredDay: s.day, expiresDay: s.day + 2))
            }
        }
        s.contracts = Array(list.suffix(60))
    }

    /// Anlatıcının "İŞ:" satırından hikâye kaynaklı teklif.  Biçim: işveren | görev | C02 | geniş/normal | acil/normal
    static func storyOffer(_ line: String, day: Int) -> RPGContract? {
        let f = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard f.count >= 3, f[0].count >= 2, f[1].count >= 4 else { return nil }
        let tier = min(5, max(0, Int(f[2].filter(\.isNumber)) ?? 1))
        let scope = f.count > 3 && RPGCodex.norm(f[3]).contains("genis") ? 1.15 : 1.0
        let urgency = f.count > 4 && RPGCodex.norm(f[4]).contains("acil") ? 1.15 : 1.0
        return RPGContract(employer: String(f[0].prefix(60)), title: String(f[1].prefix(140)), tier: tier, scope: scope, urgency: urgency,
                           reward: reward(tier: tier, scope: scope, urgency: urgency), status: "OFFERED",
                           source: "STORY", offeredDay: day, expiresDay: day + 3)
    }

    static func accept(_ id: UUID, _ s: inout RPGState) throws -> String {
        guard var list = s.contracts, let i = list.firstIndex(where: { $0.id == id && $0.status == "OFFERED" }) else { throw RPGError.message("Teklif bulunamadı.") }
        guard list.filter({ $0.status == "ACCEPTED" }).count < 3 else { throw RPGError.message("Aynı anda en fazla 3 aktif sözleşme.") }
        list[i].status = "ACCEPTED"; s.contracts = list
        s.note("ECONOMY", "Sözleşme kabul · \(list[i].employer) · \(list[i].title) · \(list[i].code) · \(list[i].reward) CR")
        return "Kabul edildi: \(list[i].title) · \(list[i].reward) CR"
    }
    static func reject(_ id: UUID, _ s: inout RPGState) throws -> String {
        guard var list = s.contracts, let i = list.firstIndex(where: { $0.id == id && ["OFFERED", "ACCEPTED"].contains($0.status) }) else { throw RPGError.message("Sözleşme bulunamadı.") }
        let was = list[i].status
        list[i].status = was == "ACCEPTED" ? "FAILED" : "REJECTED"; s.contracts = list
        s.note("ECONOMY", "\(was == "ACCEPTED" ? "Sözleşmeden çekilme" : "Teklif reddi") · \(list[i].title)")
        return was == "ACCEPTED" ? "Sözleşmeden çekildin." : "Teklif reddedildi."
    }

    /// Pazarlık: İletişim/Diplomasi'nin yükseği ile ORTA eşikli d100. Bir teklif için bir kez.
    static func negotiate(_ id: UUID, _ s: inout RPGState) throws -> String {
        guard var list = s.contracts, let i = list.firstIndex(where: { $0.id == id && $0.status == "OFFERED" }) else { throw RPGError.message("Teklif bulunamadı.") }
        guard !list[i].negotiated else { throw RPGError.message("Bu teklif için zaten pazarlık yapıldı.") }
        let skill = (s.skills["İletişim"] ?? 0) >= (s.skills["Diplomasi"] ?? 0) ? "İletişim" : "Diplomasi"
        let threshold = RPGRules.threshold(risk: "ORTA", skill: skill, state: s)
        let die = RPGDie(id: s.dice.count + 1, subject: "Pazarlık (\(skill)) · \(list[i].title)", threshold: threshold, value: Int.random(in: 1...100), minute: s.minute)
        s.dice.append(die)
        s.skillXP[skill, default: 0] += 1
        let old = list[i].reward
        let factor: Double = ["CRITICAL SUCCESS": 1.20, "SUCCESS": 1.10, "CRITICAL FAILURE": 0.90][die.result] ?? 1.0
        list[i].reward = Int((Double(old) * factor).rounded(.toNearestOrAwayFromZero))
        list[i].negotiated = true
        s.contracts = list
        let label = ["CRITICAL SUCCESS": "kritik başarı", "SUCCESS": "başarı", "FAILURE": "başarısız", "CRITICAL FAILURE": "kritik başarısızlık"][die.result] ?? die.result
        s.note("ECONOMY", "Pazarlık \(label) · \(list[i].title) · \(old) → \(list[i].reward) CR")
        return "Pazarlık \(label): \(old) → \(list[i].reward) CR"
    }
}
