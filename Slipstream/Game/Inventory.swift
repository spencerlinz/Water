import Foundation
import simd

// The inventory, in every battle royale (the ring, Mech Royale and zombie mode).
//
// Four slots: the main gun, the sidearm, the explosive (frags, flashbangs, smoke, the rocket or grenade launcher, a
// mobile buy station) and the heal (patch kit, med pack, shield cell, shield battery). Everything else carried goes in
// twelve spaces, each a stack of one kind up to that kind's size: 60 light or heavy rounds, 15 marksman rounds, 4
// rockets, 6 patch kits or cells, 2 med packs or batteries, 2 frags, one flashbang, smoke or mobile station. The worn
// plate takes no space, nor do cash (straight into the money) and dog tags. The guns and the launcher are in their
// slots, not the spaces; what they fire comes out of them (the grenade launcher fires the frags carried).
//
// Walked over, loot tops up the stacks carried and fills free spaces, and no more. With no room, Use swaps it for a
// stack (`Game.swapPlan`). The inventory screen (`InventoryScreen.swift`) drops a stack, drops one, or splits one, and
// opens a death box (`Game.dropKit`): what the fallen carried, kept in a box where they fell, to take from.
//
// 5v5 and territory keep their buy menus. Their grenades live in the same bag (`Soldier.grenades`), nowhere near full.

/// Something that takes a space, and how many of it fill one.
enum BagItem: Int, CaseIterable {
    case lightAmmo = 0, heavyAmmo, marksmanAmmo, rockets, patch, medpack, cell, battery, frag, flash, smoke, station
    /// 12-gauge shells, for the shotguns (`Shotguns.swift`).
    case shells

    /// How many fill one space.
    var perSpace: Int { [60, 60, 15, 4, 6, 2, 6, 2, 2, 1, 1, 1, 24][rawValue] }
    /// The most that may be carried at all, whatever the room: one mobile station at a time.
    var cap: Int { self == .station ? 1 : Int.max / 2 }
    /// How many "drop one" puts down: one of anything, a handful of rounds.
    var dropStep: Int { self == .lightAmmo || self == .heavyAmmo ? 15 : self == .marksmanAmmo || self == .shells ? 5 : 1 }

    var loot: LootType {
        [LootType.lightAmmo, .heavyAmmo, .marksmanAmmo, .rockets, .patch, .medpack, .cell, .battery, .frag, .flash, .smoke, .station, .shells][rawValue]
    }

    init?(_ t: LootType) {
        guard let i = BagItem.allCases.first(where: { $0.loot == t }) else { return nil }
        self = i
    }

    static func of(_ a: AmmoType) -> BagItem { [BagItem.lightAmmo, .heavyAmmo, .marksmanAmmo, .rockets, .shells][a.rawValue] }
    static func of(_ c: Consumable) -> BagItem { [BagItem.patch, .medpack, .cell, .battery][c.rawValue] }

    var ammo: AmmoType? { rawValue <= 3 ? AmmoType(rawValue: rawValue) : self == .shells ? .shells : nil }
    var consumable: Consumable? { rawValue >= 4 && rawValue <= 7 ? Consumable(rawValue: rawValue - 4) : nil }

    var name: String {
        switch self {
        case .lightAmmo: return "LIGHT ROUNDS"
        case .heavyAmmo: return "HEAVY ROUNDS"
        case .marksmanAmmo: return "MARKSMAN ROUNDS"
        case .rockets: return "ROCKETS"
        case .patch: return "PATCH KIT"
        case .medpack: return "MED PACK"
        case .cell: return "SHIELD CELL"
        case .battery: return "SHIELD PACK"
        case .frag: return "FRAG"
        case .flash: return "FLASHBANG"
        case .smoke: return "SMOKE"
        case .station: return "MOBILE STATION"
        case .shells: return "SHOTGUN SHELLS"
        }
    }

    var color: float4 { loot.color }
}

/// One space's worth: what it is and how many.
struct BagStack: Equatable {
    var item: BagItem
    var count: Int
}

/// The twelve spaces.
struct Bag: Equatable {
    static let spaces = 12
    /// The stacks carried, one a space, kept in order: rounds, then heals, then explosives, the fuller stack of a kind first.
    private(set) var stacks: [BagStack] = []
    /// The map's own people: rounds without end for their guns, and nothing counted.
    var endless = false

    init() {}
    /// As sent over the network (`SoldierState.bag`), in the order sent.
    init(stacks: [BagStack]) {
        self.stacks = Array(stacks.filter { $0.count > 0 }.prefix(Bag.spaces))
    }

    var used: Int { stacks.count }
    var free: Int { Swift.max(0, Bag.spaces - stacks.count) }
    var isEmpty: Bool { stacks.isEmpty }

    private func unending(_ i: BagItem) -> Bool { endless && (i == .lightAmmo || i == .heavyAmmo || i == .marksmanAmmo) }

    func count(_ i: BagItem) -> Int {
        if unending(i) { return 9999 }
        var n = 0
        for s in stacks where s.item == i { n += s.count }
        return n
    }

    /// How many more of a thing would fit: the stacks of it topped up, then free spaces.
    func room(for i: BagItem) -> Int {
        if unending(i) { return 0 }
        var r = free * i.perSpace
        for s in stacks where s.item == i { r += i.perSpace - s.count }
        return Swift.max(0, Swift.min(r, i.cap - count(i)))
    }

    /// The room there would be for a thing with one stack gone.
    func room(for i: BagItem, without k: Int) -> Int {
        guard stacks.indices.contains(k) else { return room(for: i) }
        var b = self
        b.stacks.remove(at: k)
        return b.room(for: i)
    }

    /// Puts as many in as fit, the stacks of it topped up first. How many went in.
    @discardableResult
    mutating func add(_ i: BagItem, _ n: Int) -> Int {
        guard n > 0, !unending(i) else { return 0 }
        let want = Swift.min(n, room(for: i))
        var left = want
        for k in stacks.indices where stacks[k].item == i && left > 0 {
            let g = Swift.min(i.perSpace - stacks[k].count, left)
            stacks[k].count += g
            left -= g
        }
        while left > 0 && free > 0 {
            let g = Swift.min(i.perSpace, left)
            stacks.append(BagStack(item: i, count: g))
            left -= g
        }
        tidy()
        return want - left
    }

    /// Takes up to `n` out, from the smallest stack of it first, so that a part stack goes before a full one and frees its
    /// space. How many came out.
    @discardableResult
    mutating func remove(_ i: BagItem, _ n: Int) -> Int {
        guard n > 0 else { return 0 }
        if unending(i) { return n }
        var left = n
        while left > 0 {
            var smallest = -1
            for k in stacks.indices where stacks[k].item == i && (smallest < 0 || stacks[k].count < stacks[smallest].count) { smallest = k }
            guard smallest >= 0 else { break }
            let g = Swift.min(stacks[smallest].count, left)
            stacks[smallest].count -= g
            left -= g
            if stacks[smallest].count == 0 { stacks.remove(at: smallest) }
        }
        tidy()
        return n - left
    }

    /// Makes it `n` of a thing, as near as the room allows.
    mutating func set(_ i: BagItem, _ n: Int) {
        let c = count(i)
        if n > c { add(i, n - c) } else if n < c { remove(i, c - n) }
    }

    /// Takes one space's stack out whole.
    mutating func takeStack(at k: Int) -> BagStack? {
        guard stacks.indices.contains(k) else { return nil }
        let s = stacks.remove(at: k)
        tidy()
        return s
    }

    /// Takes `n` out of one space's stack.
    mutating func take(_ n: Int, at k: Int) -> BagStack? {
        guard stacks.indices.contains(k), n > 0 else { return nil }
        let g = Swift.min(n, stacks[k].count)
        let item = stacks[k].item
        stacks[k].count -= g
        if stacks[k].count == 0 { stacks.remove(at: k) }
        tidy()
        return BagStack(item: item, count: g)
    }

    /// Splits a stack in two, into a free space: the bigger half stays.
    @discardableResult
    mutating func split(at k: Int) -> Bool {
        guard stacks.indices.contains(k), stacks[k].count >= 2, free > 0 else { return false }
        let half = stacks[k].count / 2
        stacks[k].count -= half
        stacks.append(BagStack(item: stacks[k].item, count: half))
        tidy()
        return true
    }

    mutating func clear() { stacks.removeAll() }

    /// Rounds, then heals, then explosives; of one kind, the fuller stack first.
    private mutating func tidy() {
        stacks.sort { $0.item.rawValue != $1.item.rawValue ? $0.item.rawValue < $1.item.rawValue : $0.count > $1.count }
    }
}

/// What the explosive slot can hold. A rocket launcher is carried in the slot itself; the rest are in the spaces. The
/// grenade launcher is the one under the barrel of the gun in hand (`Attachments.swift`): picked, the explosive's input
/// fires it, as the attachment input does, with the frags carried.
enum Explosive: Int, CaseIterable {
    case frag = 0, flash, smoke, rocketLauncher, grenadeLauncher, station

    var name: String {
        switch self {
        case .frag: return "FRAG"
        case .flash: return "FLASHBANG"
        case .smoke: return "SMOKE"
        case .rocketLauncher: return "ROCKET LAUNCHER"
        case .grenadeLauncher: return "GRENADE LAUNCHER"
        case .station: return "MOBILE STATION"
        }
    }

    var item: BagItem? { [BagItem.frag, .flash, .smoke, nil, nil, .station][rawValue] }
    var launcher: WeaponKind? { self == .rocketLauncher ? .rocketLauncher : self == .grenadeLauncher ? .grenadeLauncher : nil }
    var color: float4 {
        switch self {
        case .frag: return LootType.frag.color
        case .flash: return LootType.flash.color
        case .smoke: return LootType.smoke.color
        case .rocketLauncher, .grenadeLauncher: return LootType.rockets.color
        case .station: return LootType.station.color
        }
    }
}

/// Something done in the inventory screen, sent with the command to the host, which does it (`Game.inventoryAction`).
/// On the wire, one number: what (4 bits), the space (4 bits), the item in it (4 bits: what the player saw there, in
/// case the pack changed on the host meanwhile) and a loot index (20 bits): the item taken, or the death box open that
/// what is put down goes into.
enum InvAction: Equatable {
    /// Puts a whole space's stack down.
    case dropStack(space: Int, item: BagItem, box: Int?)
    /// Puts one of it down (a handful of rounds: `BagItem.dropStep`).
    case dropSome(space: Int, item: BagItem, box: Int?)
    /// Splits a space's stack into a free space.
    case split(space: Int, item: BagItem)
    /// Takes something out of a death box (or anything else lying in reach), swapping a stack for it if there's no room.
    case take(loot: Int)
    /// Picks the heal in the healing slot (a `Consumable`) and the explosive in the explosive slot: the host's bots and
    /// the HUD of whoever watches go by them. Sent when changed.
    case pick(heal: Int, explosive: Int)

    private static let noLoot: UInt32 = 0xF_FFFF

    var code: UInt32 {
        func pack(_ op: UInt32, _ space: Int, _ item: Int, _ loot: Int?) -> UInt32 {
            let sp = UInt32(clamping: Swift.max(0, Swift.min(space, 15))), it = UInt32(clamping: Swift.max(0, Swift.min(item, 15)))
            return op << 28 | sp << 24 | it << 20 | (loot.map { Swift.min(UInt32(clamping: Swift.max(0, $0)), InvAction.noLoot) } ?? InvAction.noLoot)
        }
        switch self {
        case let .dropStack(space, item, box): return pack(1, space, item.rawValue, box)
        case let .dropSome(space, item, box): return pack(2, space, item.rawValue, box)
        case let .split(space, item): return pack(3, space, item.rawValue, nil)
        case let .take(loot): return pack(4, 0, 0, loot)
        case let .pick(heal, explosive): return pack(5, heal, explosive, nil)
        }
    }

    init?(code: UInt32) {
        let op = code >> 28, space = Int((code >> 24) & 15), it = Int((code >> 20) & 15), raw = code & InvAction.noLoot
        let loot: Int? = raw == InvAction.noLoot ? nil : Int(raw)
        switch op {
        case 1, 2, 3:
            guard let item = BagItem(rawValue: it) else { return nil }
            self = op == 1 ? .dropStack(space: space, item: item, box: loot) : op == 2 ? .dropSome(space: space, item: item, box: loot)
                : .split(space: space, item: item)
        case 4:
            guard let l = loot else { return nil }
            self = .take(loot: l)
        case 5: self = .pick(heal: space, explosive: it)
        default: return nil
        }
    }
}

extension Soldier {
    /// Whether the explosive slot has this to offer.
    func carries(_ e: Explosive) -> Bool {
        // The grenade launcher is the underbarrel one, there while the gun in hand has one fitted (it fires the frags).
        if e == .grenadeLauncher { return slot < 2 && mods[slot].hasLauncher(on: weapon) }
        if let l = e.launcher { return launcher == l }
        return e.item.map { kit.bag.count($0) > 0 } ?? false
    }

    /// What the explosive slot has to offer, in the wheel's order.
    var explosives: [Explosive] { Explosive.allCases.filter { carries($0) } }

    /// The explosive in the slot: the one picked while they still carry it, else the first they do.
    var explosive: Explosive? {
        if carries(explosivePick) { return explosivePick }
        return explosives.first
    }

    /// The heal in the healing slot: the one picked while they have any, else the first they have, else the one picked.
    var heal: Consumable {
        if kit.bag.count(BagItem.of(healPick)) > 0 { return healPick }
        return Consumable.allCases.first { kit.bag.count(BagItem.of($0)) > 0 } ?? healPick
    }

    /// The next heal they carry after the one in the slot, for the cycle key; the one in the slot if it's all they have.
    var nextHeal: Consumable {
        let all = Consumable.allCases
        let from = heal.rawValue
        for k in 1...all.count {
            let c = all[(from + k) % all.count]
            if kit.bag.count(BagItem.of(c)) > 0 { return c }
        }
        return heal
    }

    /// The rounds a stack is for are fired by a gun they carry (a grenade launcher fires the frags).
    func usesRounds(_ i: BagItem) -> Bool {
        switch i {
        case .lightAmmo, .heavyAmmo, .marksmanAmmo, .shells:
            return [primary, hasSidearm ? sidearm : nil].contains { k in k.map { !$0.isLauncher && AmmoType.of($0) == i.ammo } ?? false }
        case .rockets: return launcher == .rocketLauncher
        // An underbarrel launcher on either gun fires them (`Attachments.swift`).
        case .frag: return mods[0].underbarrel > 0 || mods[1].underbarrel > 0
        default: return false
        }
    }
}

extension Game {
    /// Whether this match keeps an inventory: every battle royale (the ring, Mech Royale, zombie mode).
    var hasInventory: Bool { mode == .royale }

    /// How much a stack is worth keeping, for choosing what a swap puts down: the lowest goes first. Rounds for no gun
    /// they carry first, then rockets with no launcher, then the extra stacks of whatever they have most of; a mobile
    /// station last of all.
    func keepWorth(_ st: BagStack, _ s: Soldier, stacksOfIt: Int) -> Float {
        let extra = Float(Swift.max(0, stacksOfIt - 1)) * 0.6
        switch st.item {
        case .lightAmmo, .heavyAmmo, .marksmanAmmo, .rockets, .shells:
            return s.usesRounds(st.item) ? 3.5 - extra : 0
        case .frag: return (s.usesRounds(.frag) ? 3.5 : 2.2) - extra
        case .flash, .smoke: return 2 - extra
        case .patch, .medpack: return 4.5 - extra
        case .cell, .battery: return (s.kit.plate > 0 || s.kit.suit ? 4 : 1.5) - extra
        case .station: return 9
        }
    }

    /// When a thing doesn't fit: the space whose stack Use (or taking it from a death box) puts down for it, so that it
    /// fits; nil when nothing would make room (one mobile station at a time), or it fits already.
    func swapPlan(for i: BagItem, _ s: Soldier) -> Int? {
        let bag = s.kit.bag
        guard bag.room(for: i) == 0, !bag.endless || i.ammo == nil else { return nil }
        var best: Int?
        var bestKey = (Float.greatestFiniteMagnitude, Int.max)
        for (k, st) in bag.stacks.enumerated() where st.item != i {
            guard bag.room(for: i, without: k) > 0 else { continue }
            let key = (keepWorth(st, s, stacksOfIt: bag.stacks.filter { $0.item == st.item }.count), st.count)
            if key.0 < bestKey.0 || (key.0 == bestKey.0 && key.1 < bestKey.1) {
                bestKey = key
                best = k
            }
        }
        return best
    }

    /// The death box an item lies in, if any: its index in the loot, while it stands.
    func box(of item: LootItem) -> Int? {
        guard item.box >= 0, let r = royale, item.box < r.loot.count, r.loot[item.box].type == .box else { return nil }
        return item.box
    }

    /// What is in a death box still, by loot index, in the order it went in.
    func boxContents(_ box: Int) -> [Int] {
        guard let r = royale, box < r.loot.count else { return [] }
        var out: [Int] = []
        r.eachLoot(near: r.loot[box].pos, within: 1.5) { i in
            if r.loot[i].box == box && r.loot[i].type != .box { out.append(i) }
        }
        return out.sorted()
    }

    /// How near a death box has to be to take from it.
    static let boxReach: Float = 3.2

    /// Whether a soldier is near enough a death box to take from it or put into it.
    func canReach(box: Int, _ s: Soldier) -> Bool {
        guard let r = royale, box < r.loot.count, r.loot[box].type == .box, !r.loot[box].taken, s.alive, !s.kit.downed else { return false }
        let b = r.loot[box].pos
        return length(float2(b.x - s.pos.x, b.z - s.pos.z)) < Game.boxReach && abs(b.y - s.pos.y) < 2.2
    }

    /// Puts something down for a soldier: at their feet, or into the death box they have open. On the host. Its index.
    @discardableResult
    func putDown(_ st: BagStack, by s: Soldier, into box: Int?, at given: float3? = nil) -> Int? {
        guard let r = royale, st.count > 0 else { return nil }
        var item = LootItem(type: st.item.loot, count: st.count, pos: s.pos)
        if let b = box, canReach(box: b, s) {
            item.pos = r.loot[b].pos
            item.box = b
        } else {
            let fwd = float3(-sin(s.yaw), 0, -cos(s.yaw))
            var p = given ?? s.pos + fwd * 0.7 + float3(Float(r.loot.count % 3) - 1, 0, 0) * 0.18
            p.y = lootRest(p) + 0.02
            item.pos = p
        }
        r.addLoot(item)
        let i = r.loot.count - 1
        // Not walked straight back up: they walk away from it first (`royaleAfter`).
        s.kit.dropped.append(i)
        return i
    }

    /// Does an inventory action, on the host (or offline). False if it couldn't be done.
    @discardableResult
    func inventoryAction(_ a: InvAction, by s: Soldier) -> Bool {
        guard hasInventory, role != .client, let r = royale, s.alive else { return false }
        if case let .pick(heal, explosive) = a {
            if let c = Consumable(rawValue: heal) { s.healPick = c }
            if let e = Explosive(rawValue: explosive) { s.explosivePick = e }
            return true
        }
        guard !s.kit.downed, !s.kit.aboard else { return false }
        // The space the player meant: the one they saw it in, or, if the pack moved round meanwhile, where that is now.
        func space(_ k: Int, _ item: BagItem) -> Int? {
            let stacks = s.kit.bag.stacks
            if k < stacks.count && stacks[k].item == item { return k }
            return stacks.firstIndex { $0.item == item }
        }
        switch a {
        case let .dropStack(k, item, box):
            guard let k = space(k, item), let st = s.kit.bag.takeStack(at: k) else { return false }
            putDown(st, by: s, into: box)
        case let .dropSome(k, item, box):
            guard let k = space(k, item), let st = s.kit.bag.take(item.dropStep, at: k) else { return false }
            putDown(st, by: s, into: box)
        case let .split(k, item):
            guard let k = space(k, item), s.kit.bag.split(at: k) else { return false }
        case let .take(i):
            guard i < r.loot.count, !r.loot[i].taken, r.loot[i].type != .box else { return false }
            let item = r.loot[i]
            // From a death box in reach, or something lying within reach of their hands.
            if let b = box(of: item) {
                guard canReach(box: b, s) else { return false }
            } else {
                guard length(item.pos - s.pos) < 2.6 else { return false }
            }
            guard takeLoot(i, by: s, swapping: true) else { return false }
        case .pick:
            break
        }
        if s === player { onSound?(.pickup) }
        if s.remoteControlled { onNetEvent?(.pickup(soldier: UInt8(clamping: s.id))) }
        return true
    }
}
