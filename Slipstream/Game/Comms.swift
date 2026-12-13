import Foundation
import simd

// Squad communication without voice, as Apex Legends made standard: pings, the callouts they make, and the bots'
// part in it. A ping is a marker in the world with a word for it ("Going here", "Enemy!", "Shield plate II here"),
// seen only by the pinger's own side: their squad in a battle royale, their team in the other modes.
//
// The host decides: a ping asked for (by the local player, a bot, or someone over the network in their input) is
// checked against a rate limit, given a number and told to the pinger's side (`NetEvent.ping`, events 60-62). Each
// machine keeps its side's pings, ages them and lets them go when their time is up, so expiry needs no message.
// The HUD draws them (`HUDComms.swift`); `PingInput` turns the ping key's taps and holds into what to ping.

/// What a ping says.
enum PingKind: UInt8, CaseIterable {
    /// A place: on the ground ("Going here") or on a wall or far off ("Looking here").
    case going = 0, looking
    /// At an enemy soldier, or at an enemy mech or someone in the anti-mech suit.
    case enemy, enemyMech
    /// Something on the ground worth having; a buy station; a mech of the pinger's own side.
    case loot, station, ourMech
    /// The double tap: danger at a place. And the wheel's choices.
    case danger, enemyHere, looting, defending, watching, needAmmo, needHealing
    /// A bot answering a "Going here": a callout only, with no marker.
    case onMyWay
    /// Not a ping: the request to take one of your own markers down again.
    case cancel = 255

    /// The callout, after the pinger's name.
    var text: String {
        switch self {
        case .going: return "Going here"
        case .looking: return "Looking here"
        case .enemy: return "Enemy!"
        case .enemyMech: return "Enemy mech!"
        case .loot: return "Loot here"
        case .station: return "Buy station"
        case .ourMech: return "Our mech"
        case .danger: return "Enemy spotted here"
        case .enemyHere: return "Enemy here"
        case .looting: return "Looting here"
        case .defending: return "Defending here"
        case .watching: return "Watching here"
        case .needAmmo: return "Need ammo"
        case .needHealing: return "Need healing"
        case .onMyWay: return "On my way"
        case .cancel: return ""
        }
    }

    /// The wheel's name for it.
    var wheelTitle: String {
        switch self {
        case .enemyHere: return "ENEMY HERE"
        default: return text.uppercased()
        }
    }

    /// Red, with the enemy sound.
    var isEnemy: Bool { self == .enemy || self == .enemyMech || self == .danger || self == .enemyHere }

    /// Seconds it stays up. An enemy moves on, so a mark on one is short.
    var life: Float {
        switch self {
        case .enemy, .enemyMech: return 6
        case .needAmmo, .needHealing: return 8
        case .onMyWay, .cancel: return 0
        default: return 15
        }
    }

    /// A place pinged: each person has one, and a new one takes the old one's place.
    var holdsPlace: Bool {
        switch self {
        case .going, .looking, .danger, .enemyHere, .looting, .defending, .watching: return true
        default: return false
        }
    }

    /// Drawn in the world and on the compass (a callout alone otherwise).
    var hasMarker: Bool { self != .onMyWay && self != .cancel }

    /// Over the pinger's head, going where they go.
    var followsOwner: Bool { self == .needAmmo || self == .needHealing }

    /// The wheel, clockwise from the top.
    static let wheel: [PingKind] = [.going, .enemyHere, .looting, .defending, .watching, .needAmmo, .needHealing]
}

/// The sound a ping makes for its side: a place or thing, an enemy, a bot's answer, a marker taken down.
enum PingCue {
    case location, enemy, reply, cancel
}

/// What the ping key asked for: a tap, a double tap, or a choice on the wheel.
enum PingIntent: Equatable {
    case quick, danger
    case wheel(PingKind)
}

/// A ping as asked for, before the host has it: what it is, where, and what it is on (an enemy's soldier id, a
/// mech's id, a loot item's index, a gun on the ground's id; for a cancel, the ping's number).
struct PingRequest: Equatable {
    var kind: PingKind
    var pos: float3
    var target: Int32 = -1
    /// The item's name, for loot.
    var label: String = ""
}

/// A ping that is up.
struct Ping {
    var id: UInt16
    var owner: Int
    var kind: PingKind
    var pos: float3
    var target: Int32
    var label: String
    var age: Float = 0
    var life: Float

    /// What the callout says after the pinger's name.
    var callout: String {
        if kind == .loot && !label.isEmpty { return "\(label) here" }
        return kind.text
    }
    /// How much of it is left, for fading out.
    var left: Float { life - age }
}

/// A line in the HUD: "Reyes: Enemy here".
struct PingCallout {
    var owner: Int
    var name: String
    var text: String
    var enemy: Bool
    var kind: PingKind
    var age: Float = 0
    static let showTime: Float = 5
    static let fadeTime: Float = 1
}

/// Everything about pings in a match. Kept by every machine; the host's has everyone's, a client's its own side's.
final class SquadComms {
    var pings: [Ping] = []
    var callouts: [PingCallout] = []
    var nextID: UInt16 = 1
    /// Seconds of comms, for the bots' timing.
    var clock: Float = 0
    /// Host: pings each soldier may still make straight away (by id). A full bucket is left out.
    var tokens: [Int: Float] = [:]
    /// Host: the ping each bot is heading for, the last time each bot pinged loot, and each side's last bot pings.
    var following: [Int: UInt16] = [:]
    var botLootAt: [Int: Float] = [:]
    var botLootScan: [Int: Float] = [:]
    var botSaidAt: [Int: Float] = [:]
    var sideEnemyAt: [Int: Float] = [:]
    var sideLootAt: [Int: Float] = [:]
    /// Host: loot the bots have called out already, so nobody hears of it twice.
    var lootCalled = Set<Int>()
    /// Which match and round the pings belong to: a new one starts with none.
    fileprivate var era = Era()

    struct Era: Equatable {
        var match = -1
        var round = -1
        var royale: ObjectIdentifier?
        var soldiers = -1
    }

    /// A burst of four, then one every 1.25 s.
    static let burst: Float = 4
    static let refillTime: Float = 1.25
    /// Markers one person may have up at once.
    static let maxPerOwner = 4
    /// How far a ping reaches.
    static let range: Float = 600
    static let maxCallouts = 6

    func clear() {
        pings.removeAll()
        callouts.removeAll()
        tokens.removeAll()
        following.removeAll()
        botLootAt.removeAll()
        botLootScan.removeAll()
        botSaidAt.removeAll()
        sideEnemyAt.removeAll()
        sideLootAt.removeAll()
        lootCalled.removeAll()
    }

    func ping(_ id: UInt16) -> Ping? { pings.first { $0.id == id } }
}

extension Game {
    // MARK: sides

    /// Who a soldier talks to: their squad in a royale (the map's own people talk to nobody), their team otherwise.
    func commsSide(_ s: Soldier) -> Int {
        if mode == .royale { return s.npc ? -1000 - s.id : 100 + s.squad }
        return s.team.rawValue
    }

    func sharesComms(_ a: Soldier, _ b: Soldier) -> Bool { commsSide(a) == commsSide(b) }

    /// The pings someone sees: their own side's.
    func pings(seenBy viewer: Soldier) -> [Ping] {
        comms.pings.filter { p in soldier(p.owner).map { sharesComms($0, viewer) } ?? false }
    }

    /// Where a mark on someone goes: just over their head, so the marker doesn't hide them.
    static func markOver(_ s: Soldier) -> float3 { s.headCenter + float3(0, s.kit.suit ? 0.6 : 0.3, 0) }
    /// On a mech, its chest: fifteen metres up, its top is off the screen from the street.
    static func markOver(_ m: Mech) -> float3 { m.shownPos + float3(0, Mech.hipHeight + Mech.waist * 2, 0) }

    /// The name of a loot item, as a ping says it.
    static func lootName(_ item: LootItem) -> String {
        item.type == .gun ? WeaponDef.def(item.gun).name : item.type.name
    }

    // MARK: asking for a ping

    /// Takes in a ping (host or alone): rate-limited, numbered, kept, and told to the pinger's side. A cancel takes
    /// one of the pinger's own markers down. Returns the ping made, if one was.
    @discardableResult
    func requestPing(_ r: PingRequest, by s: Soldier) -> Ping? {
        guard role != .client, s.alive else { return nil }
        if r.kind == .cancel {
            if r.target >= 0 && r.target <= Int32(UInt16.max) { cancelPing(UInt16(r.target), by: s) }
            return nil
        }
        let finite = r.pos.x.isFinite && r.pos.y.isFinite && r.pos.z.isFinite
        guard finite, length(r.pos - s.pos) < 1500 else { return nil }
        let have = comms.tokens[s.id] ?? SquadComms.burst
        guard have >= 1 else { return nil }
        comms.tokens[s.id] = have - 1
        var kind = r.kind
        // An enemy mark on someone who isn't one is only a place.
        if kind == .enemy, let t = soldier(Int(r.target)), !isEnemy(t, s) { kind = .looking }
        let ping = Ping(id: comms.nextID, owner: s.id, kind: kind, pos: r.pos, target: r.target,
                        label: String(r.label.prefix(28)), life: kind.life)
        comms.nextID = comms.nextID == UInt16.max ? 1 : comms.nextID + 1
        addPing(ping)
        onNetEvent?(.ping(id: ping.id, owner: UInt8(clamping: s.id), kind: kind.rawValue, pos: ping.pos, target: ping.target, label: ping.label))
        if kind == .going && isHuman(s) { sendBots(to: ping, from: s) }
        return ping
    }

    /// Takes down one of `s`'s markers.
    func cancelPing(_ id: UInt16, by s: Soldier) {
        guard let i = comms.pings.firstIndex(where: { $0.id == id && $0.owner == s.id }) else { return }
        comms.pings.remove(at: i)
        if role != .client { onNetEvent?(.pingCancel(id: id)) }
        if let me = player, me === s { onSound?(.ping(.cancel)) }
    }

    /// Puts a ping up here, by the same rules on every machine: a place pinged takes the place of the pinger's last
    /// one, and nobody has more than four up. The player hears it and reads it if it is their side's.
    func addPing(_ ping: Ping) {
        if ping.kind.hasMarker {
            if ping.kind.holdsPlace { comms.pings.removeAll { $0.owner == ping.owner && $0.kind.holdsPlace } }
            comms.pings.append(ping)
            let mine = comms.pings.filter { $0.owner == ping.owner }
            if mine.count > SquadComms.maxPerOwner, let oldest = mine.first {
                comms.pings.removeAll { $0.id == oldest.id }
            }
        }
        // Not to one whose headset SYLVARA has (`HUD.hijacked`): they neither read nor hear it.
        guard let me = player, let owner = soldier(ping.owner), sharesComms(me, owner), !(me.alive && me.captive) else { return }
        comms.callouts.append(PingCallout(owner: owner.id, name: owner.name, text: ping.callout, enemy: ping.kind.isEnemy, kind: ping.kind))
        if comms.callouts.count > SquadComms.maxCallouts { comms.callouts.removeFirst(comms.callouts.count - SquadComms.maxCallouts) }
        onSound?(.ping(ping.kind.isEnemy ? .enemy : ping.kind == .onMyWay ? .reply : .location))
    }

    /// A client hears of a ping, or of one taken down.
    func applyPingEvent(_ e: NetEvent) {
        switch e {
        case let .ping(id, owner, kind, pos, target, label):
            guard let k = PingKind(rawValue: kind), k != .cancel, soldier(Int(owner)) != nil else { return }
            addPing(Ping(id: id, owner: Int(owner), kind: k, pos: pos, target: target, label: label, life: k.life))
        case let .pingCancel(id):
            if let p = comms.ping(id), let me = player, p.owner == me.id { onSound?(.ping(.cancel)) }
            comms.pings.removeAll { $0.id == id }
        default:
            break
        }
    }

    /// What the host sends one player: other sides' pings blanked out, so the numbering of events still holds.
    func commsFiltered(_ events: [NetEvent], for receiver: Int) -> [NetEvent] {
        guard let me = soldier(receiver) else { return events }
        return events.map { e in
            if case let .ping(_, owner, _, _, _, _) = e, let o = soldier(Int(owner)), !sharesComms(o, me) { return .pingHidden }
            return e
        }
    }

    /// Every frame, host and client: pings age and go, markers on people follow them, the limit refills. A new match
    /// or round starts with none.
    func updateComms(dt: Float) {
        let c = comms
        let era = SquadComms.Era(match: matchSerial, round: mode == .royale ? 0 : roundNumber,
                                 royale: royale.map { ObjectIdentifier($0) }, soldiers: soldiers.count)
        if era != c.era {
            c.era = era
            c.clear()
        }
        c.clock += dt
        for i in c.pings.indices {
            c.pings[i].age += dt
            if c.pings[i].kind.followsOwner, let o = soldier(c.pings[i].owner), o.alive {
                c.pings[i].pos = o.pos + float3(0, Body.standHeight + 0.5, 0)
            }
        }
        c.pings.removeAll { $0.age >= $0.life }
        for i in c.callouts.indices { c.callouts[i].age += dt }
        c.callouts.removeAll { $0.age > PingCallout.showTime + PingCallout.fadeTime }
        if !c.tokens.isEmpty {
            for (k, v) in c.tokens {
                let next = v + dt / SquadComms.refillTime
                c.tokens[k] = next >= SquadComms.burst ? nil : next
            }
        }
        if !c.following.isEmpty {
            for (bot, id) in c.following where c.ping(id) == nil { c.following[bot] = nil }
        }
    }

    // MARK: what the crosshair is on

    /// What a ping from `eye` along `dir` would be: a tap is about whatever the crosshair is on (one of the
    /// pinger's own markers to take it down, an enemy, a mech, loot, a buy station, else the place it meets); a double
    /// tap is danger there; the wheel's choices are at the place, or on the pinger for ammo and healing. Nil when there
    /// is nothing in reach to ping (the sky).
    func resolvePing(_ intent: PingIntent, by s: Soldier, eye: float3, dir: float3) -> PingRequest? {
        guard s.alive, length_squared(dir) > 1e-6 else { return nil }
        let d = normalize(dir)
        if intent == .quick, let mine = ownMarker(by: s, eye: eye, dir: d) {
            return PingRequest(kind: .cancel, pos: mine.pos, target: Int32(mine.id))
        }
        let hit = world.raycast(origin: eye, dir: d, maxT: SquadComms.range)
        switch intent {
        case let .wheel(kind):
            if kind.followsOwner { return PingRequest(kind: kind, pos: s.pos + float3(0, Body.standHeight + 0.5, 0)) }
            if kind == .enemyHere, let t = pingTarget(by: s, eye: eye, dir: d, hit: hit), t.kind == .enemy || t.kind == .enemyMech {
                return PingRequest(kind: kind, pos: t.pos)
            }
            guard let h = hit else { return nil }
            return PingRequest(kind: kind, pos: h.position + h.normal * 0.05)
        case .danger:
            if let t = pingTarget(by: s, eye: eye, dir: d, hit: hit), t.kind == .enemy || t.kind == .enemyMech {
                return PingRequest(kind: .danger, pos: t.pos)
            }
            guard let h = hit else { return nil }
            return PingRequest(kind: .danger, pos: h.position + h.normal * 0.05)
        case .quick:
            if let t = pingTarget(by: s, eye: eye, dir: d, hit: hit) { return t }
            guard let h = hit else { return nil }
            // Floors are where you go; walls, and anything far off, are what you look at.
            let floor: Bool = h.normal.y > 0.6 && h.t < 150
            return PingRequest(kind: floor ? .going : .looking, pos: h.position + h.normal * 0.05)
        }
    }

    /// One of `s`'s own markers under the crosshair, which a tap takes down.
    func ownMarker(by s: Soldier, eye: float3, dir: float3) -> Ping? {
        var best: (p: Ping, off: Float)?
        for p in comms.pings where p.owner == s.id && p.kind.hasMarker {
            let to = p.pos - eye
            let dist = length(to)
            guard dist > 0.3 else { continue }
            let off = acos(simd_clamp(dot(to / dist, dir), -1, 1))
            let tol = Swift.max(atan(1.2 / dist), 0.026)
            if off < tol && (best == nil || off < best!.off) { best = (p, off) }
        }
        return best?.p
    }

    /// The thing under the crosshair worth a ping of its own, nearest the middle for its size: an enemy soldier (or
    /// one in the suit), a mech, loot or a gun on the ground, a buy station. Each must be in sight.
    func pingTarget(by s: Soldier, eye: float3, dir: float3, hit: RayHit?) -> PingRequest? {
        let wallT: Float = hit?.t ?? SquadComms.range
        let hitPos: float3? = hit?.position
        var best: (score: Float, req: PingRequest)?
        func consider(_ point: float3, radius: Float, minAngle: Float, reach: Float, priority: Float, _ make: () -> PingRequest) {
            let to = point - eye
            let dist = length(to)
            guard dist > 0.8, dist < reach, dist < wallT + radius * 2 + 1 else { return }
            let off = acos(simd_clamp(dot(to / dist, dir), -1, 1))
            let tol = Swift.max(atan(radius / dist), minAngle)
            guard off < tol else { return }
            let score = off / tol - priority
            if let b = best, b.score <= score { return }
            // In sight: nothing between, or the crosshair's ray stopped on the thing itself (a mech, a station). Not
            // through a smoke cloud (`Smoke.swift`): what is in it or behind it can't be pointed at.
            let onIt: Bool = hitPos.map { length($0 - point) < radius * 1.3 } ?? false
            guard onIt || world.lineOfSight(eye, point), world.smoke.isEmpty || !world.smoke.blocks(eye, point) else { return }
            best = (score, make())
        }
        for e in soldiers where e !== s && e.alive && !e.kit.aboard && e.mechID == nil && isEnemy(e, s) {
            let c = e.chest
            let over = Game.markOver(e)
            consider(c, radius: 0.75, minAngle: 0.017, reach: SquadComms.range, priority: 0.6) {
                PingRequest(kind: e.kit.suit ? .enemyMech : .enemy, pos: over, target: Int32(e.id))
            }
        }
        for m in mechs where m.id != s.mechID {
            let c = m.shownPos + float3(0, Mech.hipHeight, 0)
            let ours: Bool
            if mode == .royale {
                ours = m.squad == s.squad
            } else {
                ours = soldier(m.owner).map { $0.team == s.team } ?? false
            }
            // A cloaked one isn't there to point at.
            if !ours && (m.cloaked || m.inRift) { continue }
            let chest = Game.markOver(m)
            consider(c, radius: Mech.radius * 1.5, minAngle: 0.02, reach: 900, priority: 0.5) {
                PingRequest(kind: ours ? .ourMech : .enemyMech, pos: chest, target: Int32(m.id))
            }
        }
        if let r = royale {
            // Loot within 75 m along the line.
            let mid = eye + dir * 36
            r.eachLoot(near: mid, within: 40) { i in
                let item = r.loot[i]
                let p = item.pos + float3(0, 0.2, 0)
                consider(p, radius: 0.45, minAngle: 0.013, reach: 75, priority: 0.2) {
                    PingRequest(kind: .loot, pos: p, target: Int32(i), label: Game.lootName(item))
                }
            }
            for (i, st) in r.stations.enumerated() {
                let p = st.pos + float3(0, 1.3, 0)
                consider(p, radius: 1.7, minAngle: 0.014, reach: 900, priority: 0.1) {
                    PingRequest(kind: .station, pos: p + float3(0, 1.2, 0), target: Int32(i))
                }
            }
        } else {
            for w in worldWeapons {
                let p = w.pos + float3(0, 0.15, 0)
                consider(p, radius: 0.5, minAngle: 0.013, reach: 60, priority: 0.2) {
                    PingRequest(kind: .loot, pos: p, target: Int32(w.id), label: WeaponDef.def(w.kind).name)
                }
            }
        }
        return best?.req
    }

    // MARK: bots

    /// A human's "Going here": the bots of their side head there when they aren't fighting. In a royale that is the
    /// whole squad; in a team match the two teammates nearest the pinger. The nearest says it is on its way.
    private func sendBots(to ping: Ping, from s: Soldier) {
        var bots = soldiers.filter { b in
            b !== s && b.alive && !b.kit.downed && !b.npc && !isHuman(b) && b.brain != nil && b.mechID == nil && sharesComms(b, s)
        }
        if mode != .royale {
            bots = Array(bots.filter { length($0.pos - s.pos) < 90 }.sorted { length($0.pos - s.pos) < length($1.pos - s.pos) }.prefix(2))
        }
        for b in bots { comms.following[b.id] = ping.id }
        let nearest = bots.min { length($0.pos - ping.pos) < length($1.pos - ping.pos) }
        if let b = nearest, comms.clock - (comms.botSaidAt[b.id] ?? -100) > 8 {
            comms.botSaidAt[b.id] = comms.clock
            requestPing(PingRequest(kind: .onMyWay, pos: b.pos), by: b)
        }
    }

    /// Where a bot is heading for a squadmate's "Going here", if it is: until it gets there or the ping goes.
    func pingGoal(for s: Soldier) -> float3? {
        guard let id = comms.following[s.id] else { return nil }
        guard let p = comms.ping(id) else {
            comms.following[s.id] = nil
            return nil
        }
        let flat = length(float2(p.pos.x - s.pos.x, p.pos.z - s.pos.z))
        if flat < 4 && abs(p.pos.y - s.pos.y) < 4 {
            comms.following[s.id] = nil
            return nil
        }
        return p.pos
    }

    /// A bot has just seen an enemy: it tells its side, if there is someone on it to hear, nobody has marked that one
    /// already, and the side hasn't had a bot's mark in the last few seconds.
    func botSpotted(_ bot: Soldier, _ enemy: Soldier) {
        guard role != .client, bot.alive, !bot.kit.downed, !enemy.npc, enemy.alive else { return }
        let side = commsSide(bot)
        let gap: Float = mode == .royale ? 3 : 6
        if let last = comms.sideEnemyAt[side], comms.clock - last < gap { return }
        guard soldiers.contains(where: { $0 !== bot && $0.alive && isHuman($0) && commsSide($0) == side }) else { return }
        var pos = Game.markOver(enemy)
        if let m = mech(piloting: enemy) { pos = Game.markOver(m) }
        guard length(pos - bot.pos) < 150 else { return }
        let marked = comms.pings.contains { p in
            p.kind.isEnemy && p.age < 4 && length(p.pos - pos) < 15 && (soldier(p.owner).map { commsSide($0) == side } ?? false)
        }
        if marked { return }
        let kind: PingKind = enemy.mechID != nil || enemy.kit.suit ? .enemyMech : .enemy
        if requestPing(PingRequest(kind: kind, pos: pos, target: Int32(enemy.id)), by: bot) != nil { comms.sideEnemyAt[side] = comms.clock }
    }
}

extension Game {
    /// A ping in someone's input: the host takes it in; on a client it has already gone to the host with the command.
    func takePing(_ s: Soldier, _ cmd: inout UserCmd) {
        guard let r = cmd.ping else { return }
        cmd.ping = nil
        if role != .client { requestPing(r, by: s) }
    }
}
