import Foundation

struct RPGIndependentJob: Codable {
    var actor:String
    var title:String
    var start:Int
    var due:Int
    var consent:Int
    var result:Int
    var status:String
}
struct RPGWorldEvent: Codable {
    var check:Int
    var minute:Int
    var zone:String
    var category:String
    var value:Int
    var consequence:String? = nil
}
struct RPGWitnessMemory: Codable {
    var actor:String
    var minute:Int
    var text:String
}
// SAVE1 [C/D]: persisted sector and actor records; no player-level scaling.
struct RPGSectorState: Codable {
    var id:String
    var function:String
    var populationBefore:Int
    var deaths:Int
    var missing:Int
    var damage:String
    var lastCheck:Int
}
struct RPGActorState: Codable {
    var id:String
    var name:String
    var agenda:String
    var boundary:String
    var state:String = "DORMANT"
    var location:String? = nil
    var hp:Int? = nil
    var maxHP:Int? = nil
    var profileHP:Int? = nil
    var energy:Int? = nil
    var lastReview:Int? = nil
    var nextReview:Int? = nil
    var activity:String = "UNINTRODUCED"
    var initiativeCount:Int? = nil
    var trust:Int = 0
    var respect:Int = 0
    var romance:Int = 0
}
struct RPGActorInitiative: Codable {
    var actorID:String
    var actorName:String
    var activity:String
    var check:Int
    var value:Int
    var threshold:Int
}
enum RPGWorldLedger {
    // Intent and roll are saved before the model writes. No invented gear, access or orders to the player.
    static func initiatives(_ s:RPGState) -> [RPGActorInitiative] {
        let candidates=(s.actors ?? []).filter {
            $0.state=="ACTIVE" && (s.present ?? []).contains($0.name)
                && $0.location==s.location && ($0.hp ?? 1)>0
        }.sorted { a,b in
            let x=a.initiativeCount ?? 0,y=b.initiativeCount ?? 0
            return x==y ? a.id<b.id : x<y
        }
        return candidates.prefix(2).map { a in
            let ai=a.id=="N002" || a.id=="N035"
            let stage=(a.initiativeCount ?? 0)%4
            let physical=["Kendi güvenliği için görünür çevredeki mevcut ipucunu değerlendir.", "Mevcut kanıt ve kendi uzmanlığıyla bağımsız bir açıklama veya plan geliştir.", "Erişebildiği mevcut araç ya da bilgiyle plana uygun küçük bir somut hazırlık yap.", "Önceki hazırlığı gözden geçir; yeni gerçek kanıt veya uygulanabilir alternatif varsa onu kullan."]
            let digital=["Sadece erişimi doğrulanmış mevcut veriyi incele.", "Önceki gözlemleri karşılaştır, bir hipotez kur veya belirsizliği açıkla.", "Mevcut bağlantıdan diğer erişilebilir aktörle bilgi karşılaştır.", "Önceki bulgunun güvenilirliğini yeniden değerlendir; yoktan yeni veri yaratma."]
            return RPGActorInitiative(actorID:a.id,actorName:a.name,activity:(ai ? digital : physical)[stage],check:stage,value:Int.random(in:1...100),threshold:ai ? 35 : 45)
        }
    }

    static func seedActors(_ master:String) -> [RPGActorState] {
        let lines=master.components(separatedBy:.newlines)
        let profiles=lines.compactMap { line -> (String,Int)? in
            let f=line.components(separatedBy:" | ")
            guard f.count>=3, f[0].range(of:#"^P\d{2}$"#,options:.regularExpression) != nil,
                  f[2].hasPrefix("H0 "), let hp=Int(f[2].dropFirst(3)),hp>0 else {return nil}
            return (f[1].components(separatedBy:" / ").first ?? f[1],hp)
        }
        return lines.compactMap { line in
            let f=line.components(separatedBy:" | ").map{$0.trimmingCharacters(in:.whitespaces)}
            guard f.count>=7, f[0].range(of:#"^(N\d{3}|OPT\d{2})$"#,options:.regularExpression) != nil else {return nil}
            var actor=RPGActorState(id:f[0],name:f[1],agenda:f[2],boundary:f[5])
            let key=RPGCodex.norm(f[1])
            actor.profileHP=profiles.first{ key==RPGCodex.norm($0.0) || key.hasPrefix(RPGCodex.norm($0.0)+" ") }?.1
            return actor
        }
    }

    static func seedSectors() -> [RPGSectorState] {
        let functions=["Analitik kimya","Fizik ve enerji","Reaktör","Robotik","Biyoloji","Tıp","Askerî","Sanayi","Metro","Sivil","Tarım","Lojistik","Veri","Uzay limanı","Yaşam destek","Araştırma","Üniversite","Pazar","Lojman","Su","Madencilik","İletişim","İmalat","Yüzey"]
        let weights=[5,5,3,3,4,5,4,5,6,12,3,5,2,4,3,2,5,6,13,3,2,2,3,4]
        let total=weights.reduce(0,+)
        var remaining=250000
        return functions.enumerated().map { i, function in
            let population=i==functions.count-1 ? remaining : 250000*weights[i]/total
            remaining-=population
            let damage=["S01","S02","S03","S08","S16"].contains(String(format:"S%02d",i+1)) ? "AĞIR" : (i%5==0 ? "DÜŞMÜŞ" : i%3==0 ? "KORUNMUŞ" : "HASARLI")
            let percent=damage=="AĞIR" ? 30 : damage=="DÜŞMÜŞ" ? 55 : damage=="KORUNMUŞ" ? 2 : 12
            let deaths=population*percent/100
            return RPGSectorState(id:String(format:"S%02d",i+1),function:function,populationBefore:population,deaths:deaths,missing:(population-deaths)/10,damage:damage,lastCheck:420)
        }
    }

    static func observeActors(_ s:inout RPGState) {
        guard var actors=s.actors else {return}
        let present=Set(s.present ?? [])
        for i in actors.indices where present.contains(actors[i].name) && s.knownNPCs.contains(actors[i].name) {
            guard actors[i].state != "DEAD" else {continue}
            if actors[i].state=="DORMANT" {
                let ai=actors[i].id=="N002" || RPGCodex.norm(actors[i].name)=="red queen"
                let scientist=RPGCodex.norm(actors[i].agenda).contains("fizikokimya")
                actors[i].state="ACTIVE"
                actors[i].maxHP=ai ? nil : (actors[i].profileHP ?? (scientist ? 90 : nil))
                actors[i].hp=actors[i].maxHP
                actors[i].energy=actors[i].maxHP == nil ? nil : 100
                actors[i].lastReview=s.minute
                actors[i].nextReview=s.minute+30
                actors[i].activity="İlk doğrulanmış temas"
            }
            actors[i].location=s.location
        }
        s.actors=actors
    }

    static func reviewActors(_ s:inout RPGState) {
        guard var actors=s.actors else {return}
        for i in actors.indices where actors[i].state=="ACTIVE" {
            let local=(s.present ?? []).contains(actors[i].name)
            let interval=local ? 30 : 180
            guard let due=actors[i].nextReview, due<=s.minute else {continue}
            let steps=(s.minute-due)/interval+1
            let last=due+(steps-1)*interval
            let name=actors[i].name
            if let work=(s.jobs ?? []).last(where:{$0.actor==name && $0.status=="ACTIVE"}) {
                actors[i].activity="Görev: "+work.title
            } else {
                actors[i].activity="NO CHANGE · "+actors[i].agenda
            }
            actors[i].lastReview=last
            actors[i].nextReview=last+interval
        }
        s.actors=actors
    }

    static func advance(_ s:inout RPGState,pending:RPGPending) {
        var jobs=(s.jobs ?? [])+(pending.jobs ?? [])
        for i in jobs.indices where jobs[i].status=="ACTIVE" && jobs[i].due<=s.minute {
            jobs[i].status=jobs[i].result>=55 ? "DONE":"FAILED"
            s.note("OPERATION","Bağımsız görev · "+jobs[i].actor+" · "+jobs[i].title+" · "+jobs[i].status)
        }
        s.jobs=jobs
        if var actors=s.actors {
            for plan in pending.initiatives ?? [] {
                guard let i=actors.firstIndex(where:{$0.id==plan.actorID && $0.state=="ACTIVE"}) else {continue}
                actors[i].initiativeCount=(actors[i].initiativeCount ?? 0)+1
                let success=plan.value>=plan.threshold
                actors[i].activity=(success ? "Bağımsız eylem: " : "Bağımsız girişim sonuçsuz: ")+plan.activity
                actors[i].lastReview=s.minute
                actors[i].nextReview=s.minute+30
                s.note("NPC KNOWLEDGE",plan.actorName+" · "+actors[i].activity)
            }
            s.actors=actors
        }
        var events=s.worldEvents ?? []
        var sectors=s.sectors ?? seedSectors()
        if sectors.isEmpty {sectors=seedSectors()}
        for die in pending.dice where die.threshold==nil && die.subject.hasPrefix("WORLD DAY") {
            guard !events.contains(where:{$0.check==die.id}) else {continue}
            let zoneRoll=pending.dice.first{$0.minute==die.minute && $0.subject=="WORLD SECTOR"}
            let index=((zoneRoll?.value ?? die.value)-1)%sectors.count
            let zone=sectors[index].id
            var consequence="NO CHANGE"
            if die.value<=55, let loss=pending.dice.first(where:{$0.minute==die.minute && $0.subject=="WORLD LOSS"}) {
                let exposed=max(0,sectors[index].populationBefore-sectors[index].deaths-sectors[index].missing)
                let damage=sectors[index].damage
                let vulnerable=damage != "KORUNMUŞ"
                if vulnerable {
                    let fraction=loss.value<=15 ? 0 : loss.value<=45 ? 1 : loss.value<=80 ? 4 : 8
                    let killed=min(exposed,exposed*fraction/100)
                    sectors[index].deaths+=killed
                    consequence=loss.value<=15 ? "TUTTU" : loss.value<=45 ? "BEDEL" : loss.value<=80 ? "YARILMA" : "DÜŞÜŞ"
                    if loss.value>80 {sectors[index].damage="DÜŞMÜŞ"}
                    else if loss.value>45 && damage != "DÜŞMÜŞ" {sectors[index].damage="AĞIR"}
                } else { consequence="Korunmuş bölge: altyapı baskısı; doğrulanmış nüfus kaybı yok" }
            }
            sectors[index].lastCheck=die.minute
            events.append(RPGWorldEvent(check:die.id,minute:die.minute,zone:zone,category:RPGEngine.category(die.value),value:die.value,consequence:consequence))
        }
        s.sectors=sectors
        s.worldEvents=events
        reviewActors(&s)
    }
}
