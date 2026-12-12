import Foundation
import simd

/// The shotguns (`WeaponKind.isShotgun`):
///
/// - HOWDAH 12 (`pistolShotgun`): a double-barrelled 12-gauge pistol, carried as the sidearm. Two shells, one a barrel,
///   then the barrels tip down and two more go in.
/// - R-12 PUMP (`pumpShotgun`): ten pellets at 15, 150 if every one lands. Six in the tube, loaded a shell at a time
///   (`Game.singleLoadStep`, as the .50 loads its rounds): a pull of the trigger with a shell in stops the loading.
/// - AUTO-12 (`autoShotgun`): automatic from an 8-round box, ten pellets at 10.5, 70% of the pump's damage a shot.
///
/// Each pull fires `WeaponDef.pellets` pellets in a cone `pelletSpread` wide round where an ordinary shot would go,
/// each a bullet of its own (`Bullets.swift`) that the host tests and hurts with on its own. Pellets lose damage fast
/// with range (`rangeFalloff`), down to a tenth of it (`Shotguns.falloffFloor`), and fly no further than `range`. The
/// host tells the others of a shot once; they draw its cone of pellets themselves (`Game.showBullet`).
///
/// In a royale they take 12-gauge shells, a round type of their own (`AmmoType.shells`).
enum Shotguns {
    /// The pump's reload: the gun rolled over to its loading port, a shell pushed in each `pumpPerShell`, and the pump
    /// racked to chamber one.
    static let pumpOpen: Float = 0.4
    static let pumpPerShell: Float = 0.5
    static let pumpClose: Float = 0.45
    /// The HOWDAH's: the lever over, the barrels let fall and the spent hulls thrown out, then a shell at a time into each
    /// empty chamber, and the barrels snapped shut.
    static let howdahOpen: Float = 0.55
    static let howdahPerShell: Float = 0.45
    static let howdahClose: Float = 0.35
    /// After each shot the pump is racked: back and forward again over this much of its interval (first person,
    /// `Presenter`), with its sound a moment after the shot (`Sound.pump`).
    static let pumpRackStart: Float = 0.25
    static let pumpRackEnd: Float = 0.8
    /// The least a pellet keeps of its damage however far it goes, and how far it goes at most.
    static let falloffFloor: Float = 0.1
    static let range: Float = 90
    /// What it fires, for the round's push and hole: 00 buckshot, 8.4 mm and 3.5 g a pellet.
    static let pellet: (mm: Float, grams: Float) = (8.4, 3.5)
    /// Of a shot's pellets, every this many that strike a wall are told to the other players as a hole: they would
    /// rather hear of three than of ten.
    static let impactsEvery = 3
}

extension WeaponDef {
    /// A pellet's direction: the shot's own, turned by up to `pelletSpread`. Pellets are spread evenly over the cone
    /// (a ring of them, the rest inside) so a pattern is the same size every time, give or take.
    func pelletDirection(_ dir: float3, index: Int, jitter: (Float, Float) -> Float) -> float3 {
        guard pellets > 1, pelletSpread > 0 else { return dir }
        let right = normalize(cross(dir, abs(dir.y) > 0.98 ? float3(1, 0, 0) : float3(0, 1, 0)))
        let up = cross(right, dir)
        // A centre pellet, then two rings: an inner of a third of them, the outer the rest.
        let r: Float, a: Float
        if index == 0 {
            r = jitter(0, 0.15)
            a = jitter(0, 2 * .pi)
        } else {
            let inner = Swift.max(1, (pellets - 1) / 3)
            let ring = index <= inner ? 0 : 1
            let n = ring == 0 ? inner : pellets - 1 - inner
            let k = ring == 0 ? index - 1 : index - 1 - inner
            r = (ring == 0 ? 0.45 : 0.9) * jitter(0.85, 1.12)
            a = 2 * .pi * (Float(k) + jitter(-0.3, 0.3)) / Float(Swift.max(n, 1)) + (ring == 0 ? 0.4 : 0)
        }
        let t = tan(pelletSpread * Swift.min(r, 1.1))
        return normalize(dir + (right * cos(a) + up * sin(a)) * t)
    }
}

extension Soldier {
    /// The timeline of a reload a round at a time, for the gun in hand: the .50's bolt or the pump's tube, scaled for a
    /// veteran's quicker hands.
    var singleLoadTiming: (open: Float, round: Float, close: Float) {
        let k: Float = veteran ? Career.veteranReload : 1
        if weapon.kind == .pumpShotgun { return (Shotguns.pumpOpen * k, Shotguns.pumpPerShell * k, Shotguns.pumpClose * k) }
        if weapon.kind == .pistolShotgun { return (Shotguns.howdahOpen * k, Shotguns.howdahPerShell * k, Shotguns.howdahClose * k) }
        return (FiftyCal.open * k, FiftyCal.perRound * k, FiftyCal.close * k)
    }

    /// The rounds a reload a round at a time starting now will load: as many as there is room for, out of what is left.
    var singleLoadCount: Int { Swift.max(0, Swift.min(magazineSize - mag[slot], reserve[slot])) }

    /// The reload's whole length for `n` rounds.
    func singleLoadTime(rounds n: Int) -> Float {
        let t = singleLoadTiming
        return t.open + Float(n) * t.round + t.close
    }
}

extension Game {
    /// A reload under way a round at a time (`WeaponKind.loadsSingly`), each step in place of the magazine's. Every time
    /// the time left passes the end of a round's turn a round goes in, on the host; the gun is opened before the first and
    /// closed after the last. A fresh pull of the trigger with a round in ends the loading there.
    func singleLoadStep(_ s: Soldier, cmd: UserCmd, dt: Float) {
        let t = s.singleLoadTiming
        if cmd.fire && !s.triggerHeld && s.mag[s.slot] > 0 && s.reloadT > t.close {
            s.reloadT = t.close
            return
        }
        let before = s.reloadT
        s.reloadT = Swift.max(0, s.reloadT - dt)
        // A shell going home, heard by whoever is loading it, here and on every machine.
        if s === player && s.weapon.kind.isShotgun {
            let shells = s.singleLoadCount
            if (0..<shells).contains(where: { k in let end = t.close + Float(k) * t.round; return before > end && s.reloadT <= end }) {
                onSound?(.shellIn)
            }
        }
        guard role != .client else { return }
        // The turns end at close, close + round, close + 2 rounds... from the end; the k'th from the end is a round's
        // only while there are more than k still to load (the one above them all ends the opening).
        var k = 0
        while true {
            let end = t.close + Float(k) * t.round
            guard end < before else { break }
            if s.reloadT <= end && k < s.singleLoadCount {
                s.mag[s.slot] += 1
                s.reserve[s.slot] -= 1
                // In a territory match nobody runs out of pistol rounds; a royale's reserve is the bag's, put back in
                // `royaleAfter`.
            }
            k += 1
        }
    }

    /// A shot's damage at a distance, as a share of its full damage: down by `rangeFalloff` every 10 m, to 40% for a
    /// bullet and to `Shotguns.falloffFloor` for a pellet.
    static func rangeScale(_ w: WeaponDef, distance: Float) -> Float {
        Swift.max(w.kind.isShotgun ? Shotguns.falloffFloor : 0.4, 1 - w.rangeFalloff * distance / 10)
    }
}
