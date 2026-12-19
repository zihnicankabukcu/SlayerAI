import Foundation

/// Fixed fictional RPG balance. These are game values, not real equipment specifications.
struct RPGAttackPlan: Codable {
    let damage: Int
    let threshold: Int
    let energy: Int
    let mode: String
    var weaponID: String? = nil
    var cost: Int? = nil
    var capacity: Int? = nil
    var skillName: String? = nil
}

enum RPGCombatBalance {
    static func protection(_ name:String,state:RPGState)->RPGProtection {
        if let existing=state.protections?[name] { return existing }
        let e=state.statBank?.enemy(name)
        return RPGProtection(hp:state.enemyHealth?[name] ?? e?.hp ?? health(name),ap:e?.ap ?? 0,sp:e?.sp ?? 0,resistance:e?.resistance ?? 0,absorption:1)
    }
    static func capacity(_ state:RPGState,skill:String)->Int {
        let c=Double(state.skills["Muharebe Yetkinliği"] ?? 5)
        let s=Double(state.skills[skill] ?? 5)
        let phy=["Kuvvet","Dayanıklılık","Çeviklik","Vücut Kontrolü"].map{Double(state.skills[$0] ?? 0)}.reduce(0,+)/4
        let index=0.50*c+0.30*s+0.20*phy
        let count=1+[35.0,60,80,95].filter{index >= $0}.count
        return max(0,count-((state.energy ?? 100)<=20 ? 1:0))
    }
    static func health(_ name: String) -> Int {
        let n = RPGCodex.norm(name)
        if n.contains("guvenlik") { return 48 }
        if n.contains("robot") { return 65 }
        if n.contains("mutant") { return 42 }
        if n.contains("zombi") || n.contains("enfekte") { return 35 }
        return 28
    }
    static func enemyDamage(_ name: String) -> Int {
        let n = RPGCodex.norm(name)
        if n.contains("robot") { return 16 }
        if n.contains("guvenlik") { return 14 }
        if n.contains("mutant") { return 11 }
        if n.contains("zombi") || n.contains("enfekte") { return 10 }
        return 8
    }
    static func reward(_ name: String) -> Int {
        let n = RPGCodex.norm(name)
        if n.contains("robot") { return 14 }
        if n.contains("guvenlik") { return 10 }
        if n.contains("mutant") { return 9 }
        if n.contains("zombi") || n.contains("enfekte") { return 7 }
        return 6
    }
    static func plan(_ equipment: String, mode: String, state: RPGState) -> RPGAttackPlan {
        let n = RPGCodex.norm(equipment)
        var damage = [7,11,15], energy = [1,2,3], threshold = 45
        var melee = true
        if n.contains("balta") { damage = [15,22,30] }
        else if n.contains("testere") { damage = [55,62,72]; energy = [2,3,5] }
        else if n.contains("pompali") || n.contains("shotgun") {
            damage = n.contains("super") || n.contains("agir") ? [40,60,80] : [30,45,60]
            energy = [2,3,4]; threshold = 52; melee = false
        } else if n.contains("tufek") || n.contains("rifle") {
            damage = [24,36,52]; energy = [2,3,4]; threshold = 52; melee = false
        } else if n.contains("tabanca") || n.contains("pistol") {
            damage = [8,11,15]; energy = [1,2,2]; threshold = 50; melee = false
        }
        let idx = mode == "INTENSIVE" ? 1 : mode.hasPrefix("ULTRA") ? 2 : 0
        let weapon=state.statBank?.weapon(equipment)
        var cost=0
        if let w=weapon {
            damage=[0,1,2].map{w.damage[min($0,w.damage.count-1)]}
            energy=[0,1,2].map{w.energy[min($0,w.energy.count-1)]}
            threshold=w.threshold
            cost=w.cost[min(idx,w.cost.count-1)]
            melee=w.id.hasPrefix("AX") || w.id=="UA01" || w.id=="W04"
        }
        let skillName=melee ? "Yakın Muharebe" : "Ateşli Silahlar"
        let skill = state.skills[skillName] ?? 6
        let skillFactor: Double = 0.015 * Double(skill - 6)
        let levelFactor: Double = 0.005 * Double(state.level - 2)
        let multiplier: Double = 1.0 + skillFactor + levelFactor
        let rawDamage: Double = Double(damage[idx]) * multiplier
        let d: Int = max(1, Int(rawDamage.rounded(.toNearestOrAwayFromZero)))
        let en = state.energy ?? 100
        let modifier = en <= 20 ? 8 : en <= 40 ? 3 : 0
        return RPGAttackPlan(damage: d, threshold: RPGRules.effectiveThreshold(base: threshold, skill: skill, level: state.level, modifier: modifier), energy: energy[idx], mode: ["NORMAL","INTENSIVE","ULTRA"][idx], weaponID:weapon?.id,cost:cost,capacity:weapon?.capacity,skillName:skillName)
    }
}
