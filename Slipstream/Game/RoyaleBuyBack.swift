import Foundation
import simd

// Buying a squadmate back, in a battle royale.
//
// A squadmate who is out (dead, not just knocked down) can be bought back at any buy station while someone in their
// squad is still in the match, by whoever carries their dog tag: it drops where they fell, and a squadmate picks it up
// by walking over it (anyone carrying tags who falls drops them too). They drop in from the sky over that station, as
// they did off the ship, with a pistol and a magazine, and steer themselves down. Their squad is told, and so are they.
// Not once the ring is down to its last two circles: by then it is too late.

extension Royale {
    static let buyBackPrice = 1500
    /// Shop codes for buying back: this, plus the squadmate's place in their squad.
    static let buyBackCode = 200
    /// How high over the station they start falling, and how far off to one side.
    static let buyBackHeight: Float = 260
    static let buyBackOffset: Float = 18
    /// Seconds a notice of someone coming back stays on screen.
    static let noticeTime: Float = 4.5
}

/// A line across the middle of the screen for a few seconds: someone in the squad is back.
struct RoyaleNotice {
    var title: String
    var sub: String
    var age: Float = 0
}

extension Game {
    /// A squad's members in a fixed order, by id: the shop names a squadmate by their place in it.
    func squadMembers(_ squad: Int) -> [Soldier] { soldiers.filter { $0.squad == squad && !$0.npc } }

    /// Whether the ring still lets anyone be bought back. In Mech Royale, until the final ring is down to a quarter
    /// of its size.
    var buyBackOpen: Bool {
        guard let r = royale, r.phase == .live else { return false }
        if let hx = r.hexes { return hx.phase != .final || hx.finalProgress < 0.75 }
        return r.stage < r.stages.count - 2
    }

    /// Squadmates of `s` who are out and could be bought back, with the shop code for each.
    func buyBackChoices(for s: Soldier) -> [(mate: Soldier, code: Int)] {
        // (Downpour brings everyone back by itself while their side has lives.)
        guard let r = royale, !r.solo, r.phase != .ended, r.downpour == nil else { return [] }
        // Mech Royale: not someone cut off in a hex left behind and bombed.
        let lost = r.hexes?.lost ?? []
        return squadMembers(s.squad).enumerated().compactMap { i, m in
            m !== s && !m.alive && !lost.contains(m.id) ? (m, Royale.buyBackCode + i) : nil
        }
    }

    /// Whether `s` carries `m`'s dog tag, which buying them back takes.
    func holdsTag(_ s: Soldier, of m: Soldier) -> Bool { s.kit.tags.contains(m.id) }

    /// Brings a squadmate back, falling from the sky over a station, with a P9 and a magazine: more than the knife
    /// everyone lands with, since they were paid for. Their tag is spent. On the host.
    func buyBack(_ v: Soldier, over st: BuyStation, by buyer: Soldier) {
        guard royale != nil, !v.alive else { return }
        buyer.kit.tags.removeAll { $0 == v.id }
        let a = randf(0, 2 * .pi)
        v.alive = true
        v.health = 100
        v.armor = 0
        v.deadFor = 0
        v.streak = 0
        v.primary = nil
        v.sidearm = .pistol
        v.hasSidearm = true
        v.launcher = nil
        v.slot = 1
        v.mag = [0, WeaponDef.pistol.magazine, 0]
        v.reserve = [0, 0, 0]
        v.mods = [GunMods(), GunMods(), GunMods()]
        v.grenades = 0
        v.flashbangs = 0
        v.kit = RoyaleKit()
        v.kit.ammo[AmmoType.light.rawValue] = 24
        v.mechID = nil
        v.lockMech = nil
        v.lockT = 0
        v.scoped = false
        v.reloadT = 0
        v.cooldown = 0
        v.grenadeInHand = 0
        v.blind = 0
        v.deaf = 0
        v.hurtFlash = 0
        v.lastHitFrom = nil
        v.crouch = 0
        v.motion = Motion()
        v.pos = st.pos + float3(cos(a), 0, sin(a)) * Royale.buyBackOffset + float3(0, Royale.buyBackHeight, 0)
        // In Mech Royale, in the station's hex: by a wall, the drop starts on the station's side of it.
        if let hx = royale?.hexes, let h = hx.board.hex(at: float2(st.pos.x, st.pos.z)) {
            v.kit.hex = h
            if !hx.board.contains(h, float2(v.pos.x, v.pos.z), margin: 2) {
                let inward = normalize(hx.board.centers[h] - float2(st.pos.x, st.pos.z))
                let q = float2(st.pos.x, st.pos.z) + inward * Royale.buyBackOffset
                v.pos = float3(q.x, v.pos.y, q.y)
            }
        }
        let toward = st.pos - v.pos
        v.yaw = atan2(-toward.x, -toward.z)
        v.pitch = -0.9
        v.anim.reset()
        v.brain?.reset()
        // A bot steers down to land by the station (and a gun near it, if there is one).
        if !isHuman(v) { v.kit.dropTarget = st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * 5 }
        beginSkydive(v, velocity: float3(0, -15, 0))
        onNetEvent?(.respawn(soldier: UInt8(clamping: v.id)))
        royaleBackIn(v, by: buyer)
    }

    /// Someone has been bought back: they, and their squad, are told. On every Mac (the host, and a client from the
    /// `respawn` event), so `buyer` is known only on the host.
    func royaleBackIn(_ v: Soldier, by buyer: Soldier?) {
        // Mech Killstreak brings the fallen back itself, and says so (`MechKillstreak.swift`).
        if royale?.killstreak != nil { killstreakBackIn(v); return }
        // Downpour brings everyone back all match long: nothing to say (`Downpour.swift`).
        if royale?.downpour != nil { return }
        // Zombie mode brings the fallen back itself, and says so (`Zombies.swift`).
        guard let me = player, v.squad == me.squad, royale?.zombies == nil else { return }
        if v === me {
            royaleNotice = RoyaleNotice(title: "YOU'RE BACK IN",
                                        sub: buyer.map { "\($0.name) bought you back. Steer down to the buy station." } ?? "Your squad bought you back. Steer down to the buy station.")
            onSound?(.roundStart)
        } else {
            royaleNotice = RoyaleNotice(title: "\(v.name.uppercased()) IS BACK",
                                        sub: buyer.map { $0 === me ? "Dropping in over the station." : "\($0.name) bought them back." } ?? "Dropping in over a buy station.")
        }
    }
}
