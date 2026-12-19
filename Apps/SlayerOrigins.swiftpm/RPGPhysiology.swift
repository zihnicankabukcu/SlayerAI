import Foundation

struct RPGPhysiology: Codable {
    var hunger=15
    var thirst=15
    var sleepNeed=20
    var physicalFatigue=10
    var mentalFatigue=10
    var clarity=75
    var stress=30
    var morale=50
    var pain=0
    var hygiene=75
    var waterML=0
    var minuteRemainder=0

    mutating func advance(_ minutes:Int,combat:Bool,damage:Int) {
        let span=minuteRemainder+max(0,minutes)
        let ticks=span/30;minuteRemainder=span%30
        hunger=min(100,hunger+ticks*2);thirst=min(100,thirst+ticks*3)
        sleepNeed=min(100,sleepNeed+ticks)
        physicalFatigue=min(100,physicalFatigue+ticks+(combat ? 2:0))
        mentalFatigue=min(100,mentalFatigue+ticks)
        hygiene=max(0,hygiene-ticks)
        if combat {stress=min(100,stress+3)}
        if damage<0 {pain=min(100,pain+min(100,-damage));stress=min(100,stress+5)}
    }
    static func item(_ inventory:[String:Int],ids:[String],aliases:[String])->String? {
        inventory.keys.sorted().first { key in
            let n=RPGCodex.norm(key)
            return (inventory[key] ?? 0)>0 && (ids.contains(where:{RPGCodex.norm($0)==n}) || aliases.contains(where:{n.contains($0)}))
        }
    }
    static func consume(_ key:String,inventory:inout [String:Int]) {
        let left=inventory[key,default:0]-1
        if left<=0 {inventory.removeValue(forKey:key)} else {inventory[key]=left}
    }
    static func perform(_ action:String,state s:inout RPGState)throws->Int {
        var phys=s.physiology ?? RPGPhysiology()
        var en=s.energy ?? 100
        var load=s.loadout ?? RPGLoadout()
        var minutes=5
        func require(_ ids:[String],_ aliases:[String])throws->String {
            guard let key=item(s.inventory,ids:ids,aliases:aliases) else {throw RPGError.message("Gerekli kaynak envanterde yok.")}
            return key
        }
        switch action {
        case "Dinlen 5 dk": en=min(100,en+3);phys.physicalFatigue=max(0,phys.physicalFatigue-2)
        case "Dinlen 30 dk": minutes=30;en=min(100,en+12);phys.physicalFatigue=max(0,phys.physicalFatigue-8)
        case "Öğün":
            let k=try require(["FOOD-MEAL"],["hazir ogun"]);consume(k,inventory:&s.inventory)
            minutes=15;en=min(100,en+10);phys.hunger=max(0,phys.hunger-30)
        case "Su":
            if phys.waterML<250 {
                let k=try require(["FOOD-WATER"],["icme suyu"]);consume(k,inventory:&s.inventory);phys.waterML+=1000
            }
            phys.waterML-=250;phys.thirst=max(0,phys.thirst-20)
        case "Medkit":
            guard s.hp<s.maxHP,en>=1 else {throw RPGError.message("HP dolu veya EN yetersiz.")}
            let k=try require(["MED01","MED02"],["standart medkit","gelismis medkit"])
            let advanced=RPGCodex.norm(k).contains("gelismis") || RPGCodex.norm(k)=="med02"
            consume(k,inventory:&s.inventory);s.hp=min(s.maxHP,s.hp+(advanced ? 28:14));en-=1
        case "Zırh onar":
            let cap=["AR01":75,"AR02":120,"AR03":150][load.armor ?? ""] ?? 0
            guard load.ap<cap else {throw RPGError.message("Zırh yok veya AP dolu.")}
            let k=try require(["KIT-A1"],["zirh onarim kiti"]);consume(k,inventory:&s.inventory);load.ap=min(cap,load.ap+30)
        case "Kalkan şarj":
            let cap=["SH01":40,"SH02":80][load.shield ?? ""] ?? 0
            guard load.sp<cap else {throw RPGError.message("Kalkan yok veya SP dolu.")}
            let k=try require(["KIT-S1"],["kalkan sarj kiti"]);consume(k,inventory:&s.inventory);load.sp=min(cap,load.sp+20)
        default:throw RPGError.message("Bilinmeyen rutin.")
        }
        phys.advance(minutes,combat:false,damage:0)
        s.physiology=phys;s.loadout=load;s.energy=en
        return minutes
    }
}
