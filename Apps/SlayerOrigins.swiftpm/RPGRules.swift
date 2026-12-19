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
        let level = skill.flatMap { state.skills[$0] } ?? 6
        return effectiveThreshold(base: base, skill: level, level: state.level)
    }

    static func effectiveThreshold(base: Int, skill: Int, level: Int, modifier: Int = 0) -> Int {
        min(95, max(10, base - Int(floor(0.35 * Double(skill - 6))) - Int(floor(0.1 * Double(level - 2))) + modifier))
    }

    static func gainSkill(_ name: String, amount: Int, state: inout RPGState) {
        guard var level = state.skills[name], level < 100,
              !["Argent", "Astral", "İlahi", "Şeytani"].contains(name) else { return }
        var points = state.skillXP[name, default: 0] + amount
        let before = level
        while level < 100 {
            let cost = level < 20 ? 10 : level < 40 ? 15 : level < 60 ? 25 : level < 80 ? 40 : level < 90 ? 60 : 100
            guard points >= cost else { break }
            points -= cost
            level += 1
        }
        state.skills[name] = level
        state.skillXP[name] = points
        if level != before { state.note("TRAINING", "\(name): \(before) → \(level)") }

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
        var targetHP: Int? = nil
        var actorHealth: [String:Int] = [:]
        var actorBrief: [String] = []
        var actorDeaths: Set<String> = []
        var energyCost = 0
        var targetProtection:RPGProtection? = nil
        var resources:RPGResources? = nil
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
        let rk = rank(risk)

        if let action = p.combatAction {
            // Çatışma turu
            let parts = action.components(separatedBy: "|")
            let primary = parts.first ?? "ATTACK"
            let target = parts.count > 1 ? parts[1] : ""
            var resources=p.resources ?? RPGResources(loadout:s.loadout ?? RPGLoadout(),inventory:s.inventory)
            var protection=RPGCombatBalance.protection(target,state:s)
            if ["ATTACK","FIRING RETREAT"].contains(primary), let attack=p.attack, !target.isEmpty {
                let attacks=p.dice.filter{$0.threshold != nil && !$0.subject.hasPrefix("ENEMY: ") && $0.subject != "RETREAT"}
                for die in attacks where protection.hp>0 {
                    o.energyCost += attack.energy
                    if let id=attack.weaponID, let cost=attack.cost, cost>0 {
                        if id=="GR01" { for _ in 0..<cost {RPGPhysiology.consume(s.draft.equipment,inventory:&resources.inventory)} }
                        else {resources.loadout.magazines[id,default:0]=max(0,resources.loadout.magazines[id,default:0]-cost)}
                    }
                    if die.result=="SUCCESS" || die.result=="CRITICAL SUCCESS" {
                        let damage=die.result=="CRITICAL SUCCESS" ? Int((Double(attack.damage)*1.5).rounded(.toNearestOrAwayFromZero)) : attack.damage
                        protection.hit(damage)
                    }
                }
                o.targetHP=protection.hp
                o.targetProtection=protection
                if protection.hp==0 {o.killed=target;o.kills=1;o.xp=s.statBank?.enemy(target)?.xp ?? RPGCombatBalance.reward(target)}
            }
            if primary=="RETREAT" {o.energyCost=3}
            if primary=="FIRING RETREAT" {
                o.energyCost+=3
                let retreat=p.dice.first{$0.subject=="RETREAT"}
                o.success=retreat?.result=="SUCCESS" || retreat?.result=="CRITICAL SUCCESS"
            }
            if primary=="DEFEND" {o.energyCost = -(o.success ? (o.critical ? 5:3):1)}
            var player=RPGProtection(hp:s.hp,ap:resources.loadout.ap,sp:resources.loadout.sp,resistance:0,absorption:resources.loadout.absorption)
            if !(["RETREAT","FIRING RETREAT"].contains(primary) && o.success) {
                for die in p.dice where die.subject.hasPrefix("ENEMY: ") {
                    let name=String(die.subject.dropFirst(7))
                    if name==o.killed {continue}
                    if die.result=="SUCCESS" || die.result=="CRITICAL SUCCESS" {
                        let damage=s.statBank?.enemy(name)?.damage ?? RPGCombatBalance.enemyDamage(name)
                        let amount=die.result=="CRITICAL SUCCESS" ? Int((Double(damage)*1.5).rounded(.toNearestOrAwayFromZero)):damage
                        if let actorID=die.targetActor,let actor=s.actors?.first(where:{$0.id==actorID}),let original=actor.hp {
                            let before=o.actorHealth[actorID] ?? original
                            guard before>0 else {continue}
                            let after=max(0,before-amount)
                            o.actorHealth[actorID]=after
                            o.actorBrief.append(actor.name+(after==0 ? " yere düştü, ölüm henüz kesinleşmedi." : " kendi savunmasına rağmen isabet aldı."))
                        } else if player.hp>0 {player.hit(amount)}
                    }
                }
            }
            for die in p.dice where die.subject.hasPrefix("NPC BLEED: ") {
                let id=String(die.subject.dropFirst("NPC BLEED: ".count))
                if let actor=s.actors?.first(where:{$0.id==id}),
                   (actor.state=="DOWN" || o.actorHealth[id]==0), die.value<=35 {
                    o.actorDeaths.insert(id)
                    o.actorBrief.append(actor.name+" kan kaybı kontrolünde öldü; kalıcı ölüm.")
                }
            }
            resources.loadout.ap=player.ap;resources.loadout.sp=player.sp
            o.hp=player.hp-s.hp
            o.resources=resources
        } else if check != nil {
            if o.success {
                o.xp = [2, 5, 12, 25, 40][rk] + (o.critical ? 10 : 0)
            } else {
                o.xp = [1, 2, 4, 8, 12][rk]            // başarısızlıktan da öğrenilir
                // A failed abstract check is not automatically physical damage.
                o.hp = 0
            }
        } else if !p.opening && !p.gmOnly {
            o.xp = 0 // Routine actions cannot farm XP.
        }
        if p.counterContractID != nil { o.hp = 0; o.xp = min(o.xp, 5) }   // pazarlık yaralamaz
        o.narratorBrief = brief(o, risk: risk, check: check != nil, combat: p.combatAction != nil)
        if !o.actorBrief.isEmpty {o.narratorBrief += "\nNPC motor sonucu (yalnız bu yaralanmalar geçerli): "+o.actorBrief.joined(separator:" ")}
        if let hp = o.targetHP, hp > 0 { o.narratorBrief += "\nHedef isabet aldı fakat hâlâ yaşıyor; öldüğünü veya kaybolduğunu yazma." }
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
