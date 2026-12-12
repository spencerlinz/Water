import Foundation
import simd

// Cheats, typed in chat, in your own match: offline, or a match you host (where everyone is told who used one).
// - !god: nothing hurts you (no death, no knock-down, your mech takes no damage) and your money doesn't run out.
//   Typed again, it goes off.
// - !all: one of every gun laid on the ground in a ring round you, each with its rounds (in a royale, a box of every
//   kind of ammunition beside them).

enum Cheat: String, CaseIterable {
    case god = "!god"
    case all = "!all"

    /// The cheat a chat line asks for, if it is one.
    static func parse(_ text: String) -> Cheat? {
        Cheat(rawValue: text.trimmingCharacters(in: .whitespaces).lowercased())
    }
}

extension Game {
    /// What god mode keeps their money at.
    static let godMoney = 50_000

    /// Every kind of gun `!all` puts down: everything a soldier can carry but the grenade.
    static let cheatGuns: [WeaponKind] = WeaponDef.all.map(\.kind).filter { $0 != .frag && !$0.retired }

    /// Runs a cheat for `s`, offline or on the host. Returns what happened, to be said in chat.
    @discardableResult
    func runCheat(_ c: Cheat, for s: Soldier) -> String {
        guard role != .client else { return "" }
        switch c {
        case .god:
            s.god.toggle()
            keepGod(s)
            return s.god ? "turned on god mode" : "turned off god mode"
        case .all:
            dropEveryGun(around: s)
            return "dropped every gun"
        }
    }

    /// For everyone in god mode, after everything else this tick: full health and their money topped up.
    func keepGods() {
        guard role != .client else { return }
        for s in soldiers where s.god { keepGod(s) }
    }

    private func keepGod(_ s: Soldier) {
        guard s.god, s.alive else { return }
        s.health = 100
        s.money = Game.godMoney
        if mode == .royale {
            if s.kit.downed {
                s.kit.downed = false
                s.kit.bleed = 0
                s.kit.reviver = -1
                s.kit.knockedBy = -1
            }
            s.kit.shield = Swift.max(s.kit.shield, s.kit.maxShield)
        }
        if let id = s.mechID, let m = mechs.first(where: { $0.id == id }) { m.health = Swift.max(m.health, m.maxHealth) }
    }

    /// One of every gun on the ground round `s`, a little apart, short of any wall in the way.
    private func dropEveryGun(around s: Soldier) {
        let kinds = Game.cheatGuns
        var spots: [float3] = []
        let from = s.pos + float3(0, 1.0, 0)
        let count = kinds.count + (royale != nil ? 4 : 0)
        for i in 0..<count {
            let a = s.yaw + Float(i) / Float(count) * 2 * .pi
            let dir = float3(-sin(a), 0, -cos(a))
            var reach: Float = 2.2
            if let hit = world.raycast(origin: from, dir: dir, maxT: reach) { reach = Swift.max(hit.t - 0.35, 0.4) }
            spots.append(s.pos + dir * reach)
        }
        if let r = royale {
            func put(_ item: LootItem, _ k: Int) {
                var it = item
                it.pos = spots[k]
                it.pos.y = world.groundHeight(at: spots[k] + float3(0, 1, 0))
                r.addLoot(it)
            }
            for (k, kind) in kinds.enumerated() { put(LootItem(type: .gun, gun: kind, pos: s.pos), k) }
            for (k, t) in [AmmoType.light, .heavy, .marksman, .rocket].enumerated() {
                put(LootItem(type: t.loot, count: t.perBox * 3, pos: s.pos), kinds.count + k)
            }
            return
        }
        for (k, kind) in kinds.enumerated() {
            let d = WeaponDef.def(kind)
            let mag = kind.isLauncher ? (kind == .rocketLauncher ? 1 : 0) : d.magazine
            spawnWorldWeapon(kind, mag: mag, reserve: kind.isLauncher ? 0 : d.reserve, near: spots[k], yaw: randf(0, 2 * .pi), droppedBy: s.id)
        }
    }
}
