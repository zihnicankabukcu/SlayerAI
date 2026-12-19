import Foundation

// Fixed numerical design data read from the player's selected, SHA-verified root constitution.
struct RPGEnemyType: Codable {
    let id: String
    let name: String
    let hp: Int
    let ap: Int
    let sp: Int
    let resistance: Int
    let damage: Int
    let threshold: Int
    let capacity: Int
    let xp: Int
}
struct RPGWeaponType: Codable {
    let id: String
    let name: String
    let damage: [Int]
    let threshold: Int
    let energy: [Int]
    let cost: [Int]
    let capacity: Int
}
struct RPGStatBank: Codable {
    var enemies: [RPGEnemyType] = []
    var weapons: [RPGWeaponType] = []
    static func parse(_ text: String) -> RPGStatBank {
        var bank = RPGStatBank()
        func nums(_ val: String) -> [Int] {
            val.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        for line in text.components(separatedBy:.newlines) {
            let f = line.components(separatedBy:"|").map { $0.trimmingCharacters(in:.whitespaces) }
            guard let key = f.first else { continue }
            if key.range(of:#"^E\d{2}$"#,options:.regularExpression) != nil, f.count == 10 {
                let v = f.dropFirst(2).compactMap { Int($0) }
                if v.count == 8, v[0]>0, v[1]>=0, v[2]>=0, (0...100).contains(v[3]), v[4]>0, (1...100).contains(v[5]), (1...20).contains(v[6]), v[7]>=0, !bank.enemies.contains(where:{$0.id==key}) {
                    bank.enemies.append(RPGEnemyType(id:key,name:f[1],hp:v[0],ap:v[1],sp:v[2],resistance:v[3],damage:v[4],threshold:v[5],capacity:v[6],xp:v[7]))
                }
            } else if key.range(of:#"^(W\d{2}|WP\d{2}|AX\d{2}|UA\d{2}|GR\d{2})$"#,options:.regularExpression) != nil, f.count == 7 {
                let d=nums(f[2]), t=nums(f[3]), en=nums(f[4]), cost=nums(f[5]), cap=nums(f[6])
                // Remove the numeric suffix of the T0 label.
                guard let threshold=t.last, (1...100).contains(threshold), !d.isEmpty, !en.isEmpty, !cost.isEmpty,!bank.weapons.contains(where:{$0.id==key}) else { continue }
                bank.weapons.append(RPGWeaponType(id:key,name:f[1],damage:d,threshold:threshold,energy:en,cost:cost,capacity:cap.last ?? (key=="GR01" ? 1:0)))
            }
        }
        return bank
    }
    func enemy(_ label:String) -> RPGEnemyType? {
        let n=RPGCodex.norm(label)
        let tokens=n.split(whereSeparator:{!$0.isLetter && !$0.isNumber}).map(String.init)
        if let exact=enemies.first(where:{tokens.contains($0.id.lowercased())}) {return exact}
        return enemies.sorted{$0.name.count>$1.name.count}.first { n.contains(RPGCodex.norm($0.name)) }
    }
    func weapon(_ label:String) -> RPGWeaponType? {
        let n=RPGCodex.norm(label)
        let tokens=n.split(whereSeparator:{!$0.isLetter && !$0.isNumber}).map(String.init)
        if let exact=weapons.first(where:{tokens.contains($0.id.lowercased())}) {return exact}
        if let exact=weapons.sorted(by:{$0.name.count>$1.name.count}).first(where:{n.contains(RPGCodex.norm($0.name))}) {return exact}
        let id:String
        if n.isEmpty || n.contains("silahsiz") {id="UA01"}
        else if n.contains("cift") && n.contains("balta") {id="AX02"}
        else if n.contains("balta") {id="AX01"}
        else if n.contains("testere") || n.contains("chainsaw") {id="W04"}
        else if n.contains("super") && (n.contains("shotgun") || n.contains("pompali")) {id="W05"}
        else if n.contains("pompali") || n.contains("shotgun") {id="W02"}
        else if n.contains("plazma") || n.contains("plasma") {id="W03"}
        else if n.contains("tabanca") || n.contains("pistol") {id="WP01"}
        else if n.contains("launcher") {id="W06"}
        else if n.contains("tufek") || n.contains("rifle") {id="W01"}
        else {return nil}
        return weapons.first{$0.id==id}
    }
}
struct RPGProtection: Codable {
    var hp: Int
    var ap: Int
    var sp: Int
    var resistance: Int
    var absorption: Double
    mutating func hit(_ damage:Int) {
        let reduced=Int((Double(max(0,damage)) * max(0,1-Double(resistance)/100)).rounded(.toNearestOrAwayFromZero))
        let shield=min(sp,reduced);sp-=shield
        let remainder=reduced-shield
        let armor=min(ap,Int(floor(Double(remainder)*absorption)));ap-=armor
        hp=max(0,hp-(remainder-armor))
    }
}
struct RPGLoadout: Codable {
    var magazines:[String:Int] = [:]
    var reserves:[String:Int] = [:]
    var condition:[String:Int] = [:]
    var armor: String? = nil
    var shield: String? = nil
    var ap=0
    var sp=0
    var absorption=0.0
}
struct RPGResources: Codable {
    var loadout:RPGLoadout
    var inventory:[String:Int]
}
enum RPGArmory {
    static func ammo(_ weapon:String)->(id:String,pack:Int,aliases:[String])? {
        switch weapon {
        case "WP01":return ("AM-WP01",12,["tabanca muhimmati"])
        case "W01":return ("AM-W01",24,["tufek muhimmati","taarruz muhimmati"])
        case "W02","W05":return ("AM-W02-W05",8,["pompali muhimmati","shotgun muhimmati"])
        case "W03":return ("AM-W03",30,["plazma kaynagi","plazma muhimmati"])
        case "W04":return ("CELL-W04",100,["testere hucresi"])
        case "W06":return ("AM-W06",4,["launcher kaynagi"])
        default:return nil
        }
    }
    static func reload(_ weapon:RPGWeaponType,resources:inout RPGResources) -> Int {
        guard let a=ammo(weapon.id),weapon.capacity>0 else {return 0}
        let old=resources.loadout.magazines[weapon.id,default:0]
        let needed=max(0,weapon.capacity-old)
        guard needed>0 else {return 0}
        // Inventory stores purchased packs. Unpack only as needed; remaining units stay in reserve.
        while resources.loadout.reserves[a.id,default:0]<needed {
            guard let item=resources.inventory.keys.sorted().first(where:{key in
                let n=RPGCodex.norm(key)
                return (resources.inventory[key] ?? 0)>0 && (n==a.id.lowercased() || a.aliases.contains(where:{n.contains($0)}))
            }) else {break}
            let count=resources.inventory[item,default:0]-1
            if count==0 {resources.inventory.removeValue(forKey:item)} else {resources.inventory[item]=count}
            resources.loadout.reserves[a.id,default:0]+=a.pack
        }
        let moved=min(needed,resources.loadout.reserves[a.id,default:0])
        resources.loadout.reserves[a.id,default:0]-=moved
        resources.loadout.magazines[weapon.id,default:0]+=moved
        return moved
    }
    static func equipProtection(inventory:[String:Int],loadout:inout RPGLoadout) {
        // Explicit selection is required; never magically refill already equipped protection.
        if loadout.armor==nil {
            for (id,alias,ap,absorb) in [("AR03","ileri kompozit",150,0.65),("AR02","agir guvenlik zirhi",120,0.60),("AR01","temel guvenlik zirhi",75,0.60)] {
                if inventory.keys.contains(where:{RPGCodex.norm($0).contains(alias)||RPGCodex.norm($0)==id.lowercased()}) {
                    loadout.armor=id;loadout.ap=ap;loadout.absorption=absorb;break
                }
            }
        }
        if loadout.shield==nil {
            for (id,alias,sp) in [("SH02","gelismis kalkan",80),("SH01","kisisel enerji kalkani",40)] {
                if inventory.keys.contains(where:{RPGCodex.norm($0).contains(alias)||RPGCodex.norm($0)==id.lowercased()}) {
                    loadout.shield=id;loadout.sp=sp;break
                }
            }
        }
    }
}
