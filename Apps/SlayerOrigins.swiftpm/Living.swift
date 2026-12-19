import Foundation

// MARK: - Yaşayan dünya: temaslar, VEGA üzerinden iletişim, araştırma talepleri, rezervasyon
// Kim kime ulaşabilir, bir talep ne zaman sonuçlanır, stok ve para — hepsi motorda.
// Anlatıcı yalnızca bu olayları sahnede canlandırır.

struct RPGContact: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var role: String       // MÜTTEFİK, İŞVEREN, SATICI, YETKİLİ, YAPAY ZEKÂ, DİĞER
    var channel: String    // Yüz yüze, VEGA, Telsiz
    var sinceDay: Int
    var note = ""
}

struct RPGRequest: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: String          // RESEARCH, RESERVE
    var text: String
    var target: String        // VEGA ya da satıcı adı
    var createdMinute: Int
    var dueMinute: Int
    var status: String        // PENDING, DONE, FAILED, RESERVED, COLLECTED, CANCELLED, EXPIRED
    var result = ""
    var itemID = ""
    var qty = 0
    var price = 0
    var expiresDay = 0
    var roll = 0              // VEGA araştırma zarı (motor)
}

enum RPGLiving {
    static let seedContacts: [RPGContact] = [
        RPGContact(name: "Elara Voss", role: "MÜTTEFİK", channel: "Yüz yüze", sinceDay: 1, note: "Fizikokimya laboratuvarı"),
        RPGContact(name: "VEGA", role: "YAPAY ZEKÂ", channel: "VEGA", sinceDay: 1, note: "UAC yerel ağ yapay zekâsı; iletişim ve araştırma kanalı"),
        RPGContact(name: "Red Queen", role: "YAPAY ZEKÂ", channel: "VEGA", sinceDay: 1, note: "R003 kökenli yapay zekâ"),
    ]
    static let roles = ["MÜTTEFİK", "İŞVEREN", "SATICI", "YETKİLİ", "YAPAY ZEKÂ", "DİĞER"]

    static func ensure(_ s: inout RPGState) {
        if s.contacts == nil { s.contacts = seedContacts }
        if s.requests == nil { s.requests = [] }
        // Süresi dolan rezervasyonlar stoğu serbest bırakır.
        if var r = s.requests {
            for i in r.indices where r[i].status == "RESERVED" && r[i].expiresDay < s.day { r[i].status = "EXPIRED" }
            s.requests = r
        }
    }

    static func contacts(_ s: RPGState) -> [RPGContact] { s.contacts ?? seedContacts }
    static func vendors(_ s: RPGState) -> [RPGContact] { contacts(s).filter { $0.role == "SATICI" } }

    /// Konuşulabilecek herkes: sahnedekiler yüz yüze, diğer temaslar VEGA/telsiz üzerinden.
    struct TalkTarget: Hashable { let name: String; let channel: String }
    static func talkTargets(_ s: RPGState) -> [TalkTarget] {
        let present = s.present ?? []
        var out = present.map { TalkTarget(name: $0, channel: "Yüz yüze") }
        for c in contacts(s) where !present.contains(c.name) {
            out.append(TalkTarget(name: c.name, channel: c.name == "VEGA" ? "Yüz yüze" : (c.channel == "Yüz yüze" ? "VEGA" : c.channel)))
        }
        return out
    }
    static func channel(for name: String, _ s: RPGState) -> String {
        talkTargets(s).first { $0.name == name }?.channel ?? "VEGA"
    }
    static func reachable(_ name: String, _ s: RPGState) -> Bool {
        (s.present ?? []).contains(name) || contacts(s).contains { $0.name == name }
    }

    /// Anlatıcının "TEMAS: isim | rol | kanal" satırı.
    static func contact(from line: String, day: Int) -> RPGContact? {
        let f = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let name = f.first, name.count >= 2, name.count <= 60 else { return nil }
        let r = f.count > 1 ? RPGCodex.norm(f[1]) : ""
        let role = r.contains("isveren") || r.contains("yonetim") ? "İŞVEREN" : r.contains("satici") || r.contains("pazar") || r.contains("tuccar") ? "SATICI"
            : r.contains("yetkili") || r.contains("komutan") ? "YETKİLİ" : r.contains("muttefik") ? "MÜTTEFİK" : "DİĞER"
        let c = f.count > 2 ? RPGCodex.norm(f[2]) : ""
        let channel = c.contains("telsiz") ? "Telsiz" : c.contains("yuz") ? "Yüz yüze" : "VEGA"
        return RPGContact(name: name, role: role, channel: channel, sinceDay: day)
    }

    // MARK: VEGA araştırması
    static func research(_ text: String, _ s: inout RPGState) throws -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 6 else { throw RPGError.message("Talebi biraz daha açık yaz.") }
        guard (s.requests ?? []).filter({ $0.kind == "RESEARCH" && $0.status == "PENDING" }).count < 3 else { throw RPGError.message("VEGA aynı anda en fazla 3 araştırma yürütür.") }
        let minutes = 45 + Int(RPGEconomy.unit(s.campaignID, t, s.minute) * 136)          // 45–180 dk
        let roll = Int.random(in: 1...100)
        s.requests = (s.requests ?? []) + [RPGRequest(kind: "RESEARCH", text: String(t.prefix(300)), target: "VEGA",
                                                       createdMinute: s.minute, dueMinute: s.minute + minutes, status: "PENDING", roll: roll)]
        s.note("MESSAGE", "VEGA'ya araştırma talebi · \(String(t.prefix(120))) · tahmini \(minutes) dk")
        return "VEGA talebi aldı · yaklaşık \(minutes) dk içinde bildirecek."
    }
    /// VEGA'nın kendi araştırma eşiği: erişebildiği veriye bağlı sabit 45.
    static func researchSucceeded(_ r: RPGRequest) -> Bool { r.roll >= 45 || r.roll >= 96 }

    // MARK: Rezervasyon (satıcıya VEGA üzerinden)
    static func reserve(_ item: MarketItem, qty: Int, vendor: String, _ s: inout RPGState) throws -> String {
        guard vendors(s).contains(where: { $0.name == vendor }) else { throw RPGError.message("Bu satıcıyla bir iletişimin yok.") }
        guard item.base > 0 else { throw RPGError.message("Ücretsiz destek ürünleri ayırtılmaz; yerinde alınır.") }
        guard qty > 0, qty <= RPGEconomy.remaining(item, s) else { throw RPGError.message("Satıcının stoğu yetmiyor.") }
        if s.marketDay != s.day { s.marketDay = s.day; s.marketUsed = [:] }
        s.marketUsed?[item.id, default: 0] += qty
        let price = RPGEconomy.price(item, s)
        s.requests = (s.requests ?? []) + [RPGRequest(kind: "RESERVE", text: "\(item.name) ×\(qty)", target: vendor, createdMinute: s.minute,
                                                       dueMinute: s.minute, status: "RESERVED", itemID: item.id, qty: qty, price: price, expiresDay: s.day + 2)]
        s.note("ECONOMY", "VEGA üzerinden rezervasyon · \(vendor) · \(item.name) ×\(qty) · \(price * qty) CR (teslimde ödenir) · son gün \(s.day + 2)")
        return "\(vendor) \(item.name) ×\(qty) ayırttı · teslimde \(price * qty) CR · \(s.day + 2). güne kadar."
    }
    static func collect(_ id: UUID, _ s: inout RPGState) throws -> String {
        guard var list = s.requests, let i = list.firstIndex(where: { $0.id == id && $0.status == "RESERVED" }) else { throw RPGError.message("Rezervasyon bulunamadı.") }
        guard RPGEconomy.marketOpen(s) else { throw RPGError.message("Teslim almak için pazara gitmen gerekiyor.") }
        let total = list[i].price * list[i].qty
        guard total <= s.credits else { throw RPGError.message("Yetersiz kredi: \(total) CR gerekli.") }
        guard let item = RPGEconomy.catalog.first(where: { $0.id == list[i].itemID }) else { throw RPGError.message("Ürün bulunamadı.") }
        s.credits -= total
        s.inventory[item.name, default: 0] += list[i].qty
        list[i].status = "COLLECTED"; s.requests = list
        s.note("ECONOMY", "Rezervasyon teslim · \(item.name) ×\(list[i].qty) · −\(total) CR")
        return "\(item.name) teslim alındı · −\(total) CR"
    }
    static func cancel(_ id: UUID, _ s: inout RPGState) throws -> String {
        guard var list = s.requests, let i = list.firstIndex(where: { $0.id == id && ["RESERVED", "PENDING"].contains($0.status) }) else { throw RPGError.message("Talep bulunamadı.") }
        if list[i].status == "RESERVED" && s.marketDay == s.day { s.marketUsed?[list[i].itemID, default: 0] -= list[i].qty }
        list[i].status = "CANCELLED"; s.requests = list
        s.note("MESSAGE", "Talep iptal · \(list[i].text)")
        return "İptal edildi."
    }

    // MARK: Görev ilerleyişi (çok aşamalı)
    /// Bir yürütme oturumunun ilerlemeye etkisi.
    static func progressDelta(success: Bool, critical: Bool) -> Int {
        switch (success, critical) {
        case (true, true): return 70
        case (true, false): return 40
        case (false, false): return 10
        default: return -20
        }
    }
    static func counterRisk(_ percent: Int) -> String {
        percent <= 5 ? "DÜŞÜK" : percent <= 15 ? "ORTA" : percent <= 20 ? "YÜKSEK" : "KRİTİK"
    }
}
