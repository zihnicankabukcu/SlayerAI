import Foundation

/// Fixed fictional RPG balance. These are game values, not real equipment specifications.
struct RPGAttackPlan: Codable {
    let damage: Int
    let threshold: Int
    let energy: Int
    let mode: String
}

enum RPGCombatBalance {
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
        let skill = state.skills[melee ? "Yakın Muharebe" : "Ateşli Silahlar"] ?? 6
        let skillFactor: Double = 0.015 * Double(skill - 6)
        let levelFactor: Double = 0.005 * Double(state.level - 2)
        let multiplier: Double = 1.0 + skillFactor + levelFactor
        let rawDamage: Double = Double(damage[idx]) * multiplier
        let d: Int = max(1, Int(rawDamage.rounded(.toNearestOrAwayFromZero)))
        let en = state.energy ?? 100
        let modifier = en <= 20 ? 8 : en <= 40 ? 3 : 0
        return RPGAttackPlan(damage: d, threshold: RPGRules.effectiveThreshold(base: threshold, skill: skill, level: state.level, modifier: modifier), energy: energy[idx], mode: ["NORMAL","INTENSIVE","ULTRA"][idx])
    }
}
