import Foundation
import simd

/// The wire format. Everything is little-endian. Hosts and clients of different versions refuse each other.
///
/// There is no separate reliable channel. Clients resend their recent commands in every packet; the host sends
/// a full state snapshot about 30 times a second, and each snapshot repeats every event the client hasn't yet
/// acknowledged. A lost packet costs nothing: the next one carries the same information, with none of the
/// stalls TCP suffers on Wi-Fi.
enum NetProtocol {
    static let magic: UInt32 = 0x4B525453 // "STRK"
    static let version: UInt8 = 97
    static let maxPlayers = 32

    enum Kind: UInt8 {
        case hello = 1, input, bye, chatSay   // client to host
        case lobby = 10, snapshot, weapons, chatLog, lootSync // host to client
        case voice = 20                             // both ways: the host passes each one on
        case none = 255
    }
}

struct ByteWriter {
    private(set) var data = Data()

    init(kind: NetProtocol.Kind) {
        data.reserveCapacity(1024)
        u32(NetProtocol.magic)
        u8(NetProtocol.version)
        u8(kind.rawValue)
    }

    mutating func u8(_ v: UInt8) { data.append(v) }
    mutating func i8(_ v: Int8) { data.append(UInt8(bitPattern: v)) }
    mutating func bool(_ v: Bool) { data.append(v ? 1 : 0) }
    mutating func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func i16(_ v: Int16) { u16(UInt16(bitPattern: v)) }
    mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
    mutating func i32(_ v: Int32) { u32(UInt32(bitPattern: v)) }
    mutating func f32(_ v: Float) { u32(v.bitPattern) }
    mutating func vec(_ v: float3) {
        f32(v.x)
        f32(v.y)
        f32(v.z)
    }
    mutating func string(_ s: String) {
        let bytes = Array(s.utf8.prefix(255))
        u8(UInt8(bytes.count))
        data.append(contentsOf: bytes)
    }
    var count: Int { data.count }
    mutating func append(_ other: Data) { data.append(other) }
}

/// Bounds-checked: a truncated or corrupt packet makes `ok` false instead of crashing.
struct ByteReader {
    private let bytes: [UInt8]
    private var at = 0
    private(set) var ok = true

    init(_ data: Data) {
        bytes = [UInt8](data)
    }

    private mutating func take(_ n: Int) -> ArraySlice<UInt8>? {
        guard ok, at + n <= bytes.count else {
            ok = false
            return nil
        }
        defer { at += n }
        return bytes[at..<(at + n)]
    }

    mutating func u8() -> UInt8 { take(1)?.first ?? 0 }
    mutating func i8() -> Int8 { Int8(bitPattern: u8()) }
    mutating func bool() -> Bool { u8() != 0 }
    mutating func u16() -> UInt16 {
        guard let s = take(2) else { return 0 }
        return UInt16(s[s.startIndex]) | UInt16(s[s.startIndex + 1]) << 8
    }
    mutating func i16() -> Int16 { Int16(bitPattern: u16()) }
    mutating func u32() -> UInt32 {
        guard let s = take(4) else { return 0 }
        var v: UInt32 = 0
        for (i, b) in s.enumerated() { v |= UInt32(b) << UInt32(8 * i) }
        return v
    }
    mutating func i32() -> Int32 { Int32(bitPattern: u32()) }
    mutating func f32() -> Float { Float(bitPattern: u32()) }
    mutating func vec() -> float3 {
        let x = f32(), y = f32(), z = f32()
        return float3(x, y, z)
    }
    mutating func string() -> String {
        let n = Int(u8())
        guard let s = take(n) else { return "" }
        return String(decoding: s, as: UTF8.self)
    }
    var remaining: Int { bytes.count - at }
    mutating func data(_ n: Int) -> Data {
        guard let s = take(n) else { return Data() }
        return Data(s)
    }

    /// Validates the header and returns the packet's kind.
    mutating func header() -> NetProtocol.Kind? {
        guard u32() == NetProtocol.magic, u8() == NetProtocol.version else { return nil }
        return NetProtocol.Kind(rawValue: u8())
    }
}

// MARK: client to host

struct HelloPacket: Equatable {
    var name: String
    var characterId: String
    /// A `MapPick` code for the map they'd like, or 0. Only a suggestion: the host decides.
    var nomination: UInt8
    /// Their level and stars as one number (`Career.rank`), for the others to see, and the finish on each of their
    /// guns.
    var level: UInt16
    var skins: [UInt8]
    /// The characters they have given a red bandana (`Career.bandanaMask`).
    var bandanas: UInt8 = 0
    /// The battle royale squad they'd like to be in, from 1; 0 for wherever there's room.
    var squad: UInt8 = 0
    /// What they'll play with (`InputDevice`): 0 the keyboard and mouse, 1 a controller. For the lobby's list.
    var input: UInt8 = 0

    func encode() -> Data {
        var w = ByteWriter(kind: .hello)
        w.string(name)
        w.string(characterId)
        w.u8(nomination)
        w.u16(level)
        for i in 0..<WeaponKind.allCases.count { w.u8(i < skins.count ? skins[i] : 0) }
        w.u8(bandanas)
        w.u8(squad)
        w.u8(input)
        return w.data
    }

    init(name: String, characterId: String, nomination: UInt8 = 0, level: UInt16 = 1, skins: [UInt8] = [], bandanas: UInt8 = 0, squad: UInt8 = 0,
         input: UInt8 = 0) {
        self.bandanas = bandanas
        self.squad = squad
        self.input = input
        self.name = name
        self.characterId = characterId
        self.nomination = nomination
        self.level = level
        self.skins = Game.cleanSkins(skins)
    }

    init?(_ r: inout ByteReader) {
        name = r.string()
        characterId = r.string()
        nomination = r.u8()
        level = r.u16()
        skins = Game.cleanSkins((0..<WeaponKind.allCases.count).map { _ in r.u8() })
        bandanas = r.u8()
        squad = r.u8()
        input = Swift.min(r.u8(), 1)
        // No more bandanas than times at the top.
        if bandanas.nonzeroBitCount > Int(level >> 8) { bandanas = 0 }
        if !r.ok { return nil }
    }
}

/// One frame of a player's input. Mirrors UserCmd, with the time it covers so the host can replay it exactly.
struct NetCommand: Equatable {
    struct Buttons: OptionSet {
        let rawValue: UInt32
        static let jump = Buttons(rawValue: 1)
        static let crouch = Buttons(rawValue: 2)
        static let walk = Buttons(rawValue: 4)
        static let fire = Buttons(rawValue: 8)
        static let reload = Buttons(rawValue: 16)
        static let use = Buttons(rawValue: 32)
        static let scope = Buttons(rawValue: 64)
        static let drop = Buttons(rawValue: 128)
        static let grenade = Buttons(rawValue: 256)
        static let flash = Buttons(rawValue: 512)
        /// The anti-mech suit's grapple: fired, or let go of.
        static let grapple = Buttons(rawValue: 1024)
        /// The knife (`Knife.swift`), pressed. A high bit, clear of the next ones taken in order.
        static let melee = Buttons(rawValue: 1 << 14)
        /// The anti-mech suit's katana (`Katana.swift`), drawn or put away.
        static let katana = Buttons(rawValue: 2048)
        /// The katana on guard (`Katana.swift`), held.
        static let katanaGuard = Buttons(rawValue: 4096)
        /// Flying SYLVARA's barrel roll (`MechSylvara.swift`), to the left or the right, pressed.
        static let rollLeft = Buttons(rawValue: 1 << 13)
        static let rollRight = Buttons(rawValue: 1 << 15)
        /// A smoke grenade thrown at once (`Smoke.swift`).
        static let smoke = Buttons(rawValue: 1 << 16)
        /// The gun's attachment input, tapped and held (`Attachments.swift`).
        static let attachment = Buttons(rawValue: 1 << 17)
        static let lightSwitch = Buttons(rawValue: 1 << 18)
        /// Their frags go off on what they hit (`UserCmd.impactFuse`).
        static let impactFuse = Buttons(rawValue: 1 << 19)
        /// They pilot from over the shoulder (`UserCmd.shoulderView`). An older host ignores it.
        static let shoulderView = Buttons(rawValue: 1 << 20)
    }

    var seq: UInt32 = 0
    var dt: Float = 0
    var forward: Int8 = 0
    var strafe: Int8 = 0
    var yaw: Float = 0
    var pitch: Float = 0
    var buttons: UInt32 = 0
    var selectSlot: Int8 = -1
    var buy: UInt8 = 0
    /// Royale: a heal to start (`Consumable`), or -1.
    var heal: Int8 = -1
    /// Royale: something done in the inventory screen (`InvAction.code`), or 0.
    var inv: UInt32 = 0
    /// A ping, or taking one down (`Comms.swift`): one byte when there is none.
    var ping: PingRequest?
    /// The moment on the host's clock (ms) the player's screen was showing everyone else at (`LagCompensation.swift`),
    /// or 0.
    var view: UInt32 = 0

    func encode(_ w: inout ByteWriter) {
        w.u32(seq)
        w.u32(view)
        w.f32(dt)
        w.i8(forward)
        w.i8(strafe)
        w.f32(yaw)
        w.f32(pitch)
        w.u32(buttons)
        w.i8(selectSlot)
        w.u8(buy)
        w.i8(heal)
        w.u32(inv)
        if let p = ping {
            w.u8(1)
            w.u8(p.kind.rawValue)
            w.vec(p.pos)
            w.u32(UInt32(bitPattern: p.target))
            w.string(p.label)
        } else {
            w.u8(0)
        }
    }

    init() {}

    init(_ r: inout ByteReader) {
        seq = r.u32()
        view = r.u32()
        dt = r.f32()
        forward = r.i8()
        strafe = r.i8()
        yaw = r.f32()
        pitch = r.f32()
        buttons = r.u32()
        selectSlot = r.i8()
        buy = r.u8()
        heal = r.i8()
        inv = r.u32()
        if r.u8() == 1 {
            let kind = r.u8(), pos = r.vec(), target = Int32(bitPattern: r.u32()), label = r.string()
            if let k = PingKind(rawValue: kind) { ping = PingRequest(kind: k, pos: pos, target: target, label: label) }
        }
    }
}

struct InputPacket: Equatable {
    var ackEvent: UInt32 = 0
    var ackSnapshot: UInt32 = 0
    /// The latest royale loot catch-up taken in whole (its event number), or 0: someone who joined part way.
    var lootSynced: UInt32 = 0
    /// Oldest first; each packet repeats recent commands in case earlier packets were lost.
    var commands: [NetCommand] = []

    func encode() -> Data {
        var w = ByteWriter(kind: .input)
        w.u32(ackEvent)
        w.u32(ackSnapshot)
        w.u32(lootSynced)
        w.u8(UInt8(min(commands.count, 255)))
        for c in commands.suffix(255) { c.encode(&w) }
        return w.data
    }

    init() {}

    init?(_ r: inout ByteReader) {
        ackEvent = r.u32()
        ackSnapshot = r.u32()
        lootSynced = r.u32()
        let n = Int(r.u8())
        commands.reserveCapacity(n)
        for _ in 0..<n { commands.append(NetCommand(&r)) }
        if !r.ok { return nil }
    }
}

// MARK: host to client

struct LobbyPacket: Equatable {
    struct Player: Equatable {
        var name: String
        var characterId: String
        var isHost: Bool
        var nomination: UInt8 = 0
        var level: UInt16 = 1
        /// The royale squad they asked for, from 1, or 0 for any.
        var squad: UInt8 = 0
        /// What they play with (`InputDevice`): 0 the keyboard and mouse, 1 a controller.
        var input: UInt8 = 0
    }

    var hostName = ""
    var started = false
    /// Counts up with each match, so a late packet can't be mistaken for the current state.
    var matchId: UInt16 = 0
    var yourIndex: UInt8 = 0
    var mapIndex: UInt8 = 0
    var randomMap = false
    var pointsToWin: UInt8 = 8
    var teamAllowance: UInt8 = 2
    /// The host has the underdog bonus on.
    var underdog = false
    var botsAttackers: UInt8 = 0
    var botsDefenders: UInt8 = 0
    /// A battle royale's squad size: 1 for solo.
    var squadSize: UInt8 = 3
    /// How the last match ended, or empty. The winner is a Team, or 255.
    var lastResult = ""
    var lastWinner: UInt8 = 255
    /// The game master picks the matches, and this one (or the next, while `loading`) is as it made it up: it counts
    /// for badges.
    var gameMaster = false
    /// Between the game master's matches: the next is getting ready. Its title, the line on it, and how the last went.
    var loading = false
    var nextTitle = ""
    var nextDetail = ""
    /// The weather the map is under now (`Weather`'s number, 0 for the map's own light), and what the host picked
    /// (`WeatherPick.code`).
    var weather: UInt8 = 0
    var weatherPick: UInt8 = WeatherPick.random.code
    var players: [Player] = []

    /// People on each team, optionally leaving one of them out.
    static func people(_ players: [Player], excluding index: Int? = nil) -> [Int] {
        var counts = [0, 0]
        for (i, p) in players.enumerated() where i != index {
            counts[(CharacterRoster.character(id: p.characterId)?.team ?? .attackers).rawValue] += 1
        }
        return counts
    }

    func encode() -> Data {
        var w = ByteWriter(kind: .lobby)
        w.string(hostName)
        w.bool(started)
        w.u16(matchId)
        w.u8(yourIndex)
        w.u8(mapIndex)
        w.bool(randomMap)
        w.u8(pointsToWin)
        w.u8(teamAllowance)
        w.bool(underdog)
        w.u8(botsAttackers)
        w.u8(botsDefenders)
        w.u8(squadSize)
        w.string(lastResult)
        w.u8(lastWinner)
        w.bool(gameMaster)
        w.bool(loading)
        w.string(nextTitle)
        w.string(nextDetail)
        w.u8(weather)
        w.u8(weatherPick)
        w.u8(UInt8(players.count))
        for p in players {
            w.string(p.name)
            w.string(p.characterId)
            w.bool(p.isHost)
            w.u8(p.nomination)
            w.u16(p.level)
            w.u8(p.squad)
            w.u8(p.input)
        }
        return w.data
    }

    init() {}

    init?(_ r: inout ByteReader) {
        hostName = r.string()
        started = r.bool()
        matchId = r.u16()
        yourIndex = r.u8()
        mapIndex = r.u8()
        randomMap = r.bool()
        pointsToWin = r.u8()
        teamAllowance = r.u8()
        underdog = r.bool()
        botsAttackers = r.u8()
        botsDefenders = r.u8()
        squadSize = r.u8()
        lastResult = r.string()
        lastWinner = r.u8()
        gameMaster = r.bool()
        loading = r.bool()
        nextTitle = r.string()
        nextDetail = r.string()
        weather = r.u8()
        weatherPick = r.u8()
        let n = Int(r.u8())
        for _ in 0..<n {
            let name = r.string(), id = r.string(), host = r.bool(), nomination = r.u8(), level = r.u16(), squad = r.u8(), input = Swift.min(r.u8(), 1)
            players.append(Player(name: name, characterId: id, isHost: host, nomination: nomination, level: level, squad: squad, input: input))
        }
        if !r.ok { return nil }
    }
}

/// A battle royale's loot as it is now, for someone who joined part way: every item no longer as the seed left it.
/// Sent in parts, again and again until the client says it has all of them (`InputPacket.lootSynced`). `seq` is the
/// last event it already includes, so the client goes on from the next.
struct LootSyncPacket: Equatable {
    struct Item: Equatable {
        var index: UInt32
        var type: UInt8
        var gun: UInt8
        var count: UInt16
        var taken: Bool
        var pos: float3
        /// A gun's gunsmith work (`GunMods.packed`): a scope lying on its FAL.
        var mods: UInt16 = 0
        /// The death box it lies in (`LootItem.box`), or -1.
        var box: Int32 = -1
    }

    var matchId: UInt16 = 0
    var seq: UInt32 = 0
    var part: UInt8 = 0
    var parts: UInt8 = 1
    var items: [Item] = []
    /// What has been destroyed (`GameDestruction.swift`): cars blown up (prop indices) and holes in walls. They come
    /// in parts of their own after the loot's.
    var wrecks: [UInt32] = []
    var holes: [WallHole] = []
    /// What of each building has come down (`GameCollapse.swift`), after the holes.
    var buildings: [BuildingDown] = []
    /// And the doors that aren't shut and whole (`GameDoors.swift`), after those.
    var doors: [DoorRecord] = []
    /// And the windows broken (`GameGlass.swift`), after those.
    var glass: [UInt32] = []

    /// Items to a packet: about a thousand bytes. Wrecks and holes likewise, and buildings.
    static let perPart = 40
    static let wrecksPerPart = 220
    static let holesPerPart = 26
    static let buildingBytesPerPart = 1000
    static let doorsPerPart = 250
    static let glassPerPart = 250

    func encode() -> Data {
        var w = ByteWriter(kind: .lootSync)
        w.u16(matchId)
        w.u32(seq)
        w.u8(part)
        w.u8(parts)
        w.u16(UInt16(clamping: items.count))
        for it in items.prefix(Int(UInt16.max)) {
            w.u32(it.index)
            w.u8(it.type)
            w.u8(it.gun)
            w.u16(it.count)
            w.bool(it.taken)
            w.vec(it.pos)
            w.u16(it.mods)
            w.i32(it.box)
        }
        w.u16(UInt16(clamping: wrecks.count))
        for c in wrecks.prefix(Int(UInt16.max)) { w.u32(c) }
        w.u8(UInt8(clamping: holes.count))
        for h in holes.prefix(255) { h.encode(&w) }
        // (Only in a part that carries some: the others stay the size they were.)
        if !buildings.isEmpty || !doors.isEmpty || !glass.isEmpty {
            w.u8(UInt8(clamping: buildings.count))
            for b in buildings.prefix(255) { b.encode(&w) }
        }
        if !doors.isEmpty || !glass.isEmpty {
            w.u8(UInt8(clamping: doors.count))
            for d in doors.prefix(255) {
                w.u16(d.door)
                w.u8(d.state)
            }
        }
        if !glass.isEmpty {
            w.u8(UInt8(clamping: glass.count))
            for k in glass.prefix(255) { w.u32(k) }
        }
        return w.data
    }

    init() {}

    init?(_ r: inout ByteReader) {
        matchId = r.u16()
        seq = r.u32()
        part = r.u8()
        parts = r.u8()
        let n = Int(r.u16())
        guard n <= 4096 else { return nil }
        for _ in 0..<n {
            let index = r.u32(), type = r.u8(), gun = r.u8(), count = r.u16(), taken = r.bool(), pos = r.vec(), mods = r.u16(), box = r.i32()
            items.append(Item(index: index, type: type, gun: gun, count: count, taken: taken, pos: pos, mods: mods, box: box))
        }
        let w = Int(r.u16())
        guard w <= 4096 else { return nil }
        for _ in 0..<w { wrecks.append(r.u32()) }
        for _ in 0..<Int(r.u8()) { holes.append(WallHole(&r)) }
        if r.remaining > 0 { for _ in 0..<Int(r.u8()) { buildings.append(BuildingDown(&r)) } }
        if r.remaining > 0 {
            for _ in 0..<Int(r.u8()) {
                let k = r.u16()
                doors.append(DoorRecord(door: k, state: r.u8()))
            }
        }
        if r.remaining > 0 { for _ in 0..<Int(r.u8()) { glass.append(r.u32()) } }
        if !r.ok || parts == 0 || part >= parts { return nil }
    }

    /// The parts that carry `items`, then `wrecks`, `holes` and `buildings`, all with the same match and event number.
    static func parts(matchId: UInt16, seq: UInt32, items: [Item], wrecks: [UInt32] = [], holes: [WallHole] = [],
                      buildings: [BuildingDown] = [], doors: [DoorRecord] = [], glass: [UInt32] = []) -> [LootSyncPacket] {
        var out: [LootSyncPacket] = stride(from: 0, to: Swift.max(items.count, 1), by: perPart).map { k in
            var p = LootSyncPacket()
            p.items = Array(items[k..<Swift.min(k + perPart, items.count)])
            return p
        }
        for k in stride(from: 0, to: wrecks.count, by: wrecksPerPart) {
            var p = LootSyncPacket()
            p.wrecks = Array(wrecks[k..<Swift.min(k + wrecksPerPart, wrecks.count)])
            out.append(p)
        }
        for k in stride(from: 0, to: holes.count, by: holesPerPart) {
            var p = LootSyncPacket()
            p.holes = Array(holes[k..<Swift.min(k + holesPerPart, holes.count)])
            out.append(p)
        }
        var p = LootSyncPacket(), bytes = 0
        for b in buildings {
            let size = 6 + b.down.count + b.doomed.count
            if !p.buildings.isEmpty && (bytes + size > buildingBytesPerPart || p.buildings.count == 255) {
                out.append(p)
                p = LootSyncPacket()
                bytes = 0
            }
            p.buildings.append(b)
            bytes += size
        }
        if !p.buildings.isEmpty { out.append(p) }
        for k in stride(from: 0, to: doors.count, by: doorsPerPart) {
            var p = LootSyncPacket()
            p.doors = Array(doors[k..<Swift.min(k + doorsPerPart, doors.count)])
            out.append(p)
        }
        for k in stride(from: 0, to: glass.count, by: glassPerPart) {
            var p = LootSyncPacket()
            p.glass = Array(glass[k..<Swift.min(k + glassPerPart, glass.count)])
            out.append(p)
        }
        // At most 255 parts: what doesn't fit is left out (some fifty thousand items).
        out = Array(out.prefix(255))
        for i in out.indices {
            out[i].matchId = matchId
            out[i].seq = seq
            out[i].part = UInt8(i)
            out[i].parts = UInt8(out.count)
        }
        return out
    }
}

/// One soldier's state, as sent in every snapshot.
struct SoldierState: Equatable {
    var name = ""
    var outfit = ""
    var team: UInt8 = 0
    var pos = float3.zero
    var vel = float3.zero
    var yaw: Float = 0
    var pitch: Float = 0
    var crouch: Float = 0
    var flags: UInt8 = 0
    var health: Float = 0
    var armor: Float = 0
    var money: UInt16 = 0
    var kills: UInt16 = 0
    var deaths: UInt16 = 0
    var slot: UInt8 = 1
    var primary: Int8 = -1
    var sidearm: Int8 = 0
    var mag0: UInt8 = 0
    var mag1: UInt8 = 0
    var reserve0: UInt16 = 0
    var reserve1: UInt16 = 0
    var reloadT: Float = 0
    var drawT: Float = 0
    var plantT: Float = 0
    var defuseT: Float = 0
    var throwT: Float = 0
    /// How many times the main gun and the sidearm have been upgraded.
    /// What the gunsmith did to each gun (`GunMods.packed`).
    var mods0: UInt16 = 0
    var mods1: UInt16 = 0
    /// The launcher carried (a `WeaponKind`, -1 none) and what it has loaded.
    var launcher: Int8 = -1
    var mag2: UInt8 = 0
    /// The finish on each of their guns, by the gun's kind. Sent with the names.
    var skins = [UInt8](repeating: 0, count: WeaponKind.allCases.count)
    /// How many times they have reached level 100. Sent with the names.
    var stars: UInt8 = 0
    var bandanas: UInt8 = 0
    // Battle royale, and the new movement.
    var squad: UInt8 = 0
    var moveState: UInt8 = 0
    var moveBits: UInt8 = 0
    var mantleT: Float = 0
    var mantleTime: Float = 0
    var mantleToY: Float = 0
    var eyeDrop: Float = 0
    /// What they carry in the inventory's spaces (`Bag`), a stack a space: rounds, heals, grenades (in every mode), a
    /// mobile station.
    var bag: [BagStack] = []
    /// The heal picked for the healing slot (2 bits) and the explosive for the explosive slot (3 bits, shifted 2).
    var picks: UInt8 = 0
    var plate: UInt8 = 0
    var shield: Float = 0
    var using: Int8 = -1
    var useT: Float = 0
    var placement: UInt8 = 0
    /// Knocked down: what's left of their bleed, how far the revive has got (0 to 255 of `Royale.reviveTime`), and
    /// who is reviving them (255 nobody). `moveDowned` says they're down.
    var bleed: UInt8 = 0
    var revive: UInt8 = 0
    var reviver: UInt8 = 255
    /// The anti-mech suit (`Suit.swift`): `suitWorn` and the other bits below. Only while it is worn, the rest: where
    /// the hook is in the world (flying, or where it holds), the mech it holds (255 none), the grapple's cooldown in
    /// tenths of a second, the rocket pistol's rockets, and what is left of its reload in fiftieths of a second.
    var suit: UInt8 = 0
    var hook = float3.zero
    var hookMech: UInt8 = 255
    var grappleCool: UInt8 = 0
    var suitRockets: UInt8 = 0
    var rocketReload: UInt8 = 0
    /// The suit's own shield, 0 to `Suit.shieldMax`, and its battery, 0 to 255 full.
    var suitShield: UInt8 = 0
    var suitBattery: UInt8 = 0
    /// Royale: the dog tags of fallen squadmates they carry, by soldier id.
    var tags: [UInt8] = []

    static let suitWorn: UInt8 = 1
    static let suitHookFlying: UInt8 = 2
    static let suitHookHolding: UInt8 = 4
    static let suitAirJumped: UInt8 = 8
    /// The thrusters burning: a double jump a moment ago.
    static let suitBoosting: UInt8 = 16
    /// Up against a mech's hull, held there by the hook.
    static let suitRiding: UInt8 = 32
    /// Zombie mode: one of the dead swiping (`ZombieMind.swinging`).
    static let zombieSwinging: UInt8 = 128

    static let moveSprinting: UInt8 = 1
    static let moveLaunching: UInt8 = 2
    static let moveClimbing: UInt8 = 4
    static let moveAboard: UInt8 = 8
    static let moveDowned: UInt8 = 16
    /// The knife taken in hand, the guns put away.
    static let moveKnife: UInt8 = 32
    /// The anti-mech suit's katana out, its guns put away.
    static let moveKatana: UInt8 = 64
    /// The katana on guard: bullets glancing off it.
    static let moveKatanaGuard: UInt8 = 128

    /// In `slot`'s top bit: the charge taken in hand (`ChargeInHand.swift`).
    static let slotCharge: UInt8 = 0x80
    static let flagAlive: UInt8 = 1
    static let flagOnGround: UInt8 = 2
    static let flagScoped: UInt8 = 4
    static let flagBomb: UInt8 = 8
    static let flagHuman: UInt8 = 16
    static let flagNoSidearm: UInt8 = 32
    /// A grenade in hand to throw with the trigger: a frag, or a flashbang; both together, a smoke.
    static let flagFragInHand: UInt8 = 64
    static let flagFlashInHand: UInt8 = 128

    func encodedSize(full: Bool) -> Int {
        110 + 2 * Swift.min(bag.count, Bag.spaces) + Swift.min(tags.count, 255) + (suit & SoldierState.suitWorn != 0 ? 18 : 0) + (full ? 5 + name.utf8.count + outfit.utf8.count + WeaponKind.allCases.count : 0)
    }

    /// Names and outfits never change mid-round, so they are only sent in `full` snapshots.
    func encode(_ w: inout ByteWriter, full: Bool) {
        if full {
            w.string(name)
            w.string(outfit)
            w.u8(team)
            for i in 0..<WeaponKind.allCases.count { w.u8(i < skins.count ? skins[i] : 0) }
            w.u8(stars)
            w.u8(bandanas)
        }
        w.vec(pos)
        w.vec(vel)
        w.f32(yaw)
        w.f32(pitch)
        w.u8(UInt8(simd_clamp(crouch, 0, 1) * 255))
        w.u8(flags)
        w.i16(Int16(simd_clamp(health, -1000, 1000) * 10))
        w.i16(Int16(simd_clamp(armor, -1000, 1000) * 10))
        w.u16(money)
        w.u16(kills)
        w.u16(deaths)
        w.u8(slot)
        w.i8(primary)
        w.i8(sidearm)
        w.u8(mag0)
        w.u8(mag1)
        w.u16(reserve0)
        w.u16(reserve1)
        w.f32(reloadT)
        w.f32(drawT)
        w.f32(plantT)
        w.f32(defuseT)
        w.f32(throwT)
        w.u16(mods0)
        w.u16(mods1)
        w.i8(launcher)
        w.u8(mag2)
        w.u8(squad)
        w.u8(moveState)
        w.u8(moveBits)
        w.f32(mantleT)
        w.f32(mantleTime)
        w.f32(mantleToY)
        w.u8(UInt8(simd_clamp(eyeDrop, 0, 0.5) * 500))
        w.u8(picks)
        w.u8(UInt8(Swift.min(bag.count, Bag.spaces)))
        for st in bag.prefix(Bag.spaces) {
            w.u8(UInt8(st.item.rawValue))
            w.u8(UInt8(clamping: st.count))
        }
        w.u8(plate)
        w.u8(UInt8(simd_clamp(shield, 0, 255)))
        w.i8(using)
        w.f32(useT)
        w.u8(placement)
        w.u8(bleed)
        w.u8(revive)
        w.u8(reviver)
        w.u8(suit)
        if suit & SoldierState.suitWorn != 0 {
            w.vec(hook)
            w.u8(hookMech)
            w.u8(grappleCool)
            w.u8(suitRockets)
            w.u8(rocketReload)
            w.u8(suitShield)
            w.u8(suitBattery)
        }
        w.u8(UInt8(clamping: tags.count))
        for t in tags.prefix(255) { w.u8(t) }
    }

    /// `previous` supplies the identity fields when the snapshot isn't a full one.
    init(_ r: inout ByteReader, full: Bool, previous: SoldierState?) {
        if full {
            name = r.string()
            outfit = r.string()
            team = r.u8()
            skins = (0..<WeaponKind.allCases.count).map { _ in r.u8() }
            stars = r.u8()
            bandanas = r.u8()
        } else if let p = previous {
            name = p.name
            outfit = p.outfit
            team = p.team
            skins = p.skins
            stars = p.stars
            bandanas = p.bandanas
        }
        pos = r.vec()
        vel = r.vec()
        yaw = r.f32()
        pitch = r.f32()
        crouch = Float(r.u8()) / 255
        flags = r.u8()
        health = Float(r.i16()) / 10
        armor = Float(r.i16()) / 10
        money = r.u16()
        kills = r.u16()
        deaths = r.u16()
        slot = r.u8()
        primary = r.i8()
        sidearm = r.i8()
        mag0 = r.u8()
        mag1 = r.u8()
        reserve0 = r.u16()
        reserve1 = r.u16()
        reloadT = r.f32()
        drawT = r.f32()
        plantT = r.f32()
        defuseT = r.f32()
        throwT = r.f32()
        mods0 = r.u16()
        mods1 = r.u16()
        launcher = r.i8()
        mag2 = r.u8()
        squad = r.u8()
        moveState = r.u8()
        moveBits = r.u8()
        mantleT = r.f32()
        mantleTime = r.f32()
        mantleToY = r.f32()
        eyeDrop = Float(r.u8()) / 500
        picks = r.u8()
        for _ in 0..<Int(r.u8()) {
            let item = r.u8(), count = r.u8()
            if let i = BagItem(rawValue: Int(item)), count > 0 { bag.append(BagStack(item: i, count: Int(count))) }
        }
        plate = r.u8()
        shield = Float(r.u8())
        using = r.i8()
        useT = r.f32()
        placement = r.u8()
        bleed = r.u8()
        revive = r.u8()
        reviver = r.u8()
        suit = r.u8()
        if suit & SoldierState.suitWorn != 0 {
            hook = r.vec()
            hookMech = r.u8()
            grappleCool = r.u8()
            suitRockets = r.u8()
            rocketReload = r.u8()
            suitShield = r.u8()
            suitBattery = r.u8()
        }
        for _ in 0..<Int(r.u8()) { tags.append(r.u8()) }
    }

    init() {}
}

/// Something that happened at one moment, as opposed to state that persists.
enum NetEvent: Equatable {
    case shot(soldier: UInt8, weapon: UInt8, muzzle: float3, end: float3)
    /// A bullet's strike on the world: its hole half `size` mm across (`WeaponDef.holeSize`).
    case impact(pos: float3, normal: float3, metal: Bool, size: UInt8 = 55)
    case hitSmoke(pos: float3, dir: float3, headshot: Bool)
    case kill(killer: Int8, victim: UInt8, weapon: String, headshot: Bool)
    case hurt(victim: UInt8, from: float3)
    case hitConfirm(shooter: UInt8, headshot: Bool)
    case step(soldier: UInt8)
    case reload(soldier: UInt8)
    case planted
    case defused
    case explosion(pos: float3)
    case roundStart
    case roundEnd(winner: UInt8, banner: String, sub: String, matchOver: Bool, highlights: [RoundHighlight])
    case buy(soldier: UInt8)
    case pickup(soldier: UInt8)
    case grenadeThrown(id: UInt16, owner: UInt8, pos: float3, vel: float3, kind: GrenadeKind)
    case grenadeBlast(id: UInt16, pos: float3, kind: GrenadeKind)
    case money(soldier: UInt8, amount: UInt16, reason: UInt8)
    case respawn(soldier: UInt8)
    case areaTaken(area: UInt8, team: UInt8)
    /// Territory: a player's experience, advances taken, each class's level, and the gunsmith's work on each class gun.
    case progress(soldier: UInt8, xp: UInt16, taken: UInt8, levels: [UInt8], mods: [UInt16])
    /// Territory: the class gun a player will come back with (a `WeaponKind`, which says the class), and where.
    case classChosen(soldier: UInt8, gun: UInt8, spawn: Int8)
    /// Experience for a player's career: a `CareerReason`.
    case career(soldier: UInt8, reason: UInt8)
    /// A flashbang caught them: how long they can't see, in tenths of a second.
    case blinded(soldier: UInt8, tenths: UInt8)
    /// Ten kills without dying, in a territory match, earned them a flashbang.
    case flashEarned(soldier: UInt8)
    /// This team lost three rounds in a row and has the underdog bonus for the round now starting.
    case underdog(team: UInt8)
    /// This player reached level 100, and has this many stars now.
    case topReached(soldier: UInt8, stars: UInt8)
    /// Royale loot: an item's count changed (taken whole when `taken`), or a new one was put down. Both keep the
    /// client's list in step with the host's, index for index.
    case lootSet(index: UInt32, count: UInt16, taken: Bool)
    case lootAdd(index: UInt32, type: UInt8, gun: UInt8, count: UInt16, pos: float3, mods: UInt16, box: Int32)
    /// A jump, landing, slide and so on (`MoveSound`).
    case moveSound(soldier: UInt8, kind: UInt8)
    /// Royale: knocked down (not killed), and back on their feet.
    case knock(knocker: Int8, victim: UInt8, weapon: String, headshot: Bool)
    case revive(reviver: UInt8, victim: UInt8)
    /// Royale: a mech has hit the ground; a rocket left a mech's pod; a mech was wrecked.
    case mechLanded(id: UInt8, pos: float3)
    case rocket(kind: UInt8, pos: float3, vel: float3, target: UInt8)
    case mechWrecked(id: UInt8, pos: float3)
    /// Royale, the anti-mech suit: a soldier fired its rocket pistol (`rocket`), for its flash in their right hand.
    case suitShot(soldier: UInt8, rocket: Bool)
    /// A car blown up (`CityModel.props` index): left a burning wreck where it stood (tag 40).
    case carBlown(prop: UInt32, pos: float3)
    /// A hole blown through a building's wall (tag 41).
    case wallHole(WallHole)
    /// A stage of a building coming down (tag 42): what of it is down, and what is about to go (`GameCollapse.swift`).
    case buildingDown(BuildingDown)
    /// One of the city's doors, by its place in `DoorField.doors` (`GameDoors.swift`): 0 swings shut, 1 open inward, 2
    /// outward; and one broken, with what is gone of it (`DoorPose.gone`).
    case door(door: UInt16, state: UInt8)
    case doorBroken(door: UInt16, gone: UInt8)
    /// Windows broken, by their places in `GlassField.panes`, by something that came from a point (`GameGlass.swift`).
    case glassBroken(panes: [UInt32], from: float3)
    /// A red barrel on a team map gone up (tag 70), by its place in `GameMap.props`.
    case barrelBlown(prop: UInt16, pos: float3)
    /// Another barrel shoved (71): where it has got to, how it is sliding and turning, and how far over it has tipped
    /// toward which way, and how fast.
    case barrelPushed(prop: UInt16, offset: float3, vel: float2, turn: Float, spin: Float, tilt: Float, tiltVel: Float, tipDir: float2)
    /// A barrel dented (72): where, which way, how wide and deep, in the barrel's own space (`BarrelDent`).
    case barrelDented(prop: UInt16, at: float3, dir: float3, radius: Float, depth: Float)
    /// A ping for the pinger's side (tag 60): its number, who, what (`PingKind`), where, on what, and an item's name.
    case ping(id: UInt16, owner: UInt8, kind: UInt8, pos: float3, target: Int32, label: String)
    /// A ping taken down by whoever made it (61).
    case pingCancel(id: UInt16)
    /// Another side's ping, blanked out by the host for this player so the events still count the same (62).
    case pingHidden
    /// Royale, the ANVIL (`MechAnvil.swift`): a bolt left one of its plasma cannons (`side` 0 the right fist, 1 the left)
    /// (tag 50); a bolt struck something there, facing `normal` (tag 51); its ground smash landed there (tag 52).
    case plasmaShot(mech: UInt8, side: UInt8, pos: float3, vel: float3)
    case plasmaHit(pos: float3, normal: float3)
    case mechSmash(mech: UInt8, pos: float3)
    /// A mech's blow (or the suit's, or the spear) landed there, sparks thrown along `dir`, `size` in hundredths (tag 78).
    case meleeSparks(pos: float3, dir: float3, size: UInt8)
    /// SYLVARA's MK-Ultra Shot, from where to where, and the mech it took (255 none), tag 80; a mech commandeered by
    /// someone (won), or they were shaken off it, tag 81.
    case ultraShot(mech: UInt8, from: float3, to: float3, took: UInt8)
    /// One of SYLVARA's mend or surge rounds (`SylvaraRounds.swift`): from where to where, which round, and the mech or
    /// the soldier on foot it struck (255 none), tag 82.
    case sylvaraRound(mech: UInt8, round: UInt8, from: float3, to: float3, target: UInt8, soldier: UInt8)
    case commandeered(mech: UInt8, by: UInt8, won: Bool, back: Bool = false)
    /// One of PHASM's bomblets stuck to a mech, and where on it (`StuckTo`), tag 79.
    case grenadeStuck(id: UInt16, mech: UInt8, shape: UInt8, along: Float, out: float3)
    /// The knife (`Knife.swift`): someone started a slash (`MeleeState.code`: backhand, chained), tag 65; and where a
    /// blade struck something and what (`KnifeSound`: flesh, metal or a wall), tag 66.
    case melee(soldier: UInt8, swing: UInt8)
    case knifeHit(pos: float3, dir: float3, kind: UInt8)
    /// The anti-mech suit's katana (`Katana.swift`): someone started a cut (`Katana.Strike`), tag 73.
    case katana(soldier: UInt8, strike: UInt8)
    /// Royale, SYLVARA (`MechSylvara.swift`): its rifle fired, from its muzzle to where the shot landed (tag 74).
    case sylvaraShot(mech: UInt8, from: float3, to: float3)
    /// Mech Royale (`HexGame.swift`): a hex wall struck by a shot, where (tag 75); a bomb from the bombers going off over a
    /// hex left behind (tag 76).
    case wallPing(pos: float3)
    case hexBomb(pos: float3)
    /// A cleric's bubble struck (`Game.bubbleStruck`), whose and where (tag 77).
    case bubblePing(mech: UInt8, pos: float3)

    func encode(_ w: inout ByteWriter) {
        switch self {
        case let .shot(s, weapon, muzzle, end):
            w.u8(1); w.u8(s); w.u8(weapon); w.vec(muzzle); w.vec(end)
        case let .impact(pos, normal, metal, size):
            w.u8(2); w.vec(pos); w.vec(normal); w.bool(metal); w.u8(size)
        case let .hitSmoke(pos, dir, headshot):
            w.u8(3); w.vec(pos); w.vec(dir); w.bool(headshot)
        case let .kill(killer, victim, weapon, headshot):
            w.u8(4); w.i8(killer); w.u8(victim); w.string(weapon); w.bool(headshot)
        case let .hurt(victim, from):
            w.u8(5); w.u8(victim); w.vec(from)
        case let .hitConfirm(shooter, headshot):
            w.u8(6); w.u8(shooter); w.bool(headshot)
        case let .step(s):
            w.u8(7); w.u8(s)
        case let .reload(s):
            w.u8(8); w.u8(s)
        case .planted:
            w.u8(9)
        case .defused:
            w.u8(10)
        case let .explosion(pos):
            w.u8(11); w.vec(pos)
        case .roundStart:
            w.u8(12)
        case let .roundEnd(winner, banner, sub, matchOver, highlights):
            w.u8(13); w.u8(winner); w.string(banner); w.string(sub); w.bool(matchOver)
            w.u8(UInt8(clamping: highlights.count))
            for h in highlights {
                w.u8(h.kind.rawValue); w.u8(h.soldier); w.u16(h.kills); w.u16(h.damage); w.u16(h.headshots); w.u16(h.deaths)
            }
        case let .buy(s):
            w.u8(14); w.u8(s)
        case let .pickup(s):
            w.u8(15); w.u8(s)
        case let .grenadeThrown(id, owner, pos, vel, kind):
            w.u8(16); w.u16(id); w.u8(owner); w.vec(pos); w.vec(vel); w.u8(kind.rawValue)
        case let .grenadeBlast(id, pos, kind):
            w.u8(17); w.u16(id); w.vec(pos); w.u8(kind.rawValue)
        case let .money(s, amount, reason):
            w.u8(18); w.u8(s); w.u16(amount); w.u8(reason)
        case let .respawn(s):
            w.u8(19); w.u8(s)
        case let .areaTaken(area, team):
            w.u8(20); w.u8(area); w.u8(team)
        case let .progress(s, xp, taken, levels, mods):
            w.u8(21); w.u8(s); w.u16(xp); w.u8(taken)
            for i in 0..<SoldierClass.allCases.count { w.u8(i < levels.count ? levels[i] : 0) }
            for i in 0..<SoldierClass.choices.count { w.u16(i < mods.count ? mods[i] : 0) }
        case let .classChosen(s, gun, spawn):
            w.u8(22); w.u8(s); w.u8(gun); w.i8(spawn)
        case let .career(s, reason):
            w.u8(23); w.u8(s); w.u8(reason)
        case let .blinded(s, tenths):
            w.u8(24); w.u8(s); w.u8(tenths)
        case let .flashEarned(s):
            w.u8(25); w.u8(s)
        case let .underdog(team):
            w.u8(26); w.u8(team)
        case let .topReached(s, stars):
            w.u8(27); w.u8(s); w.u8(stars)
        case let .lootSet(i, count, taken):
            w.u8(28); w.u32(i); w.u16(count); w.bool(taken)
        case let .lootAdd(i, type, gun, count, pos, mods, box):
            w.u8(29); w.u32(i); w.u8(type); w.u8(gun); w.u16(count); w.vec(pos); w.u16(mods); w.i32(box)
        case let .moveSound(s, kind):
            w.u8(30); w.u8(s); w.u8(kind)
        case let .knock(k, v, weapon, headshot):
            w.u8(31); w.i8(k); w.u8(v); w.string(weapon); w.bool(headshot)
        case let .revive(m, v):
            w.u8(32); w.u8(m); w.u8(v)
        case let .mechLanded(id, pos):
            w.u8(33); w.u8(id); w.vec(pos)
        case let .rocket(kind, pos, vel, target):
            w.u8(34); w.u8(kind); w.vec(pos); w.vec(vel); w.u8(target)
        case let .mechWrecked(id, pos):
            w.u8(35); w.u8(id); w.vec(pos)
        case let .suitShot(s, rocket):
            w.u8(45); w.u8(s); w.bool(rocket)
        case let .carBlown(prop, pos):
            w.u8(40); w.u32(prop); w.vec(pos)
        case let .wallHole(h):
            w.u8(41); h.encode(&w)
        case let .buildingDown(e):
            w.u8(42); e.encode(&w)
        case let .door(door, state):
            w.u8(83); w.u16(door); w.u8(state)
        case let .doorBroken(door, gone):
            w.u8(84); w.u16(door); w.u8(gone)
        case let .glassBroken(panes, from):
            w.u8(85); w.u8(UInt8(clamping: panes.count))
            for k in panes.prefix(255) { w.u32(k) }
            w.vec(from)
        case let .barrelBlown(prop, pos):
            w.u8(70); w.u16(prop); w.vec(pos)
        case let .barrelPushed(prop, offset, vel, turn, spin, tilt, tiltVel, tipDir):
            w.u8(71); w.u16(prop); w.vec(offset); w.f32(vel.x); w.f32(vel.y); w.f32(turn); w.f32(spin)
            w.f32(tilt); w.f32(tiltVel); w.f32(tipDir.x); w.f32(tipDir.y)
        case let .barrelDented(prop, at, dir, radius, depth):
            w.u8(72); w.u16(prop); w.vec(at); w.vec(dir); w.f32(radius); w.f32(depth)
        case let .ping(id, owner, kind, pos, target, label):
            w.u8(60); w.u16(id); w.u8(owner); w.u8(kind); w.vec(pos); w.u32(UInt32(bitPattern: target)); w.string(label)
        case let .pingCancel(id):
            w.u8(61); w.u16(id)
        case .pingHidden:
            w.u8(62)
        case let .plasmaShot(m, side, pos, vel):
            w.u8(50); w.u8(m); w.u8(side); w.vec(pos); w.vec(vel)
        case let .plasmaHit(pos, normal):
            w.u8(51); w.vec(pos); w.vec(normal)
        case let .mechSmash(m, pos):
            w.u8(52); w.u8(m); w.vec(pos)
        case let .melee(s, swing):
            w.u8(65); w.u8(s); w.u8(swing)
        case let .knifeHit(pos, dir, kind):
            w.u8(66); w.vec(pos); w.vec(dir); w.u8(kind)
        case let .katana(s, strike):
            w.u8(73); w.u8(s); w.u8(strike)
        case let .sylvaraShot(m, from, to):
            w.u8(74); w.u8(m); w.vec(from); w.vec(to)
        case let .wallPing(pos):
            w.u8(75); w.vec(pos)
        case let .hexBomb(pos):
            w.u8(76); w.vec(pos)
        case let .bubblePing(m, pos):
            w.u8(77); w.u8(m); w.vec(pos)
        case let .meleeSparks(pos, dir, size):
            w.u8(78); w.vec(pos); w.vec(dir); w.u8(size)
        case let .grenadeStuck(id, mech, shape, along, out):
            w.u8(79); w.u16(id); w.u8(mech); w.u8(shape); w.f32(along); w.vec(out)
        case let .ultraShot(mech, from, to, took):
            w.u8(80); w.u8(mech); w.vec(from); w.vec(to); w.u8(took)
        case let .commandeered(mech, by, won, back):
            w.u8(81); w.u8(mech); w.u8(by); w.u8(won ? back ? 2 : 1 : 0)
        case let .sylvaraRound(mech, round, from, to, target, soldier):
            w.u8(82); w.u8(mech); w.u8(round); w.vec(from); w.vec(to); w.u8(target); w.u8(soldier)
        }
    }

    init?(_ r: inout ByteReader) {
        switch r.u8() {
        case 1:
            let s = r.u8(), wp = r.u8(), m = r.vec(), e = r.vec()
            self = .shot(soldier: s, weapon: wp, muzzle: m, end: e)
        case 2:
            let p = r.vec(), n = r.vec(), mt = r.bool(), size = r.u8()
            self = .impact(pos: p, normal: n, metal: mt, size: size)
        case 3:
            let p = r.vec(), d = r.vec(), h = r.bool()
            self = .hitSmoke(pos: p, dir: d, headshot: h)
        case 4:
            let k = r.i8(), v = r.u8(), wp = r.string(), h = r.bool()
            self = .kill(killer: k, victim: v, weapon: wp, headshot: h)
        case 5:
            let v = r.u8(), f = r.vec()
            self = .hurt(victim: v, from: f)
        case 6:
            let s = r.u8(), h = r.bool()
            self = .hitConfirm(shooter: s, headshot: h)
        case 7: self = .step(soldier: r.u8())
        case 8: self = .reload(soldier: r.u8())
        case 9: self = .planted
        case 10: self = .defused
        case 11: self = .explosion(pos: r.vec())
        case 12: self = .roundStart
        case 13:
            let wn = r.u8(), b = r.string(), s = r.string(), m = r.bool()
            var cards: [RoundHighlight] = []
            for _ in 0..<Int(r.u8()) {
                let kind = r.u8(), soldier = r.u8(), kills = r.u16(), damage = r.u16(), headshots = r.u16(), deaths = r.u16()
                guard let k = RoundHighlight.Kind(rawValue: kind) else { return nil }
                cards.append(RoundHighlight(kind: k, soldier: soldier, kills: kills, damage: damage, headshots: headshots, deaths: deaths))
            }
            self = .roundEnd(winner: wn, banner: b, sub: s, matchOver: m, highlights: cards)
        case 14: self = .buy(soldier: r.u8())
        case 15: self = .pickup(soldier: r.u8())
        case 16:
            let id = r.u16(), o = r.u8(), p = r.vec(), v = r.vec(), kind = GrenadeKind(rawValue: r.u8()) ?? .frag
            self = .grenadeThrown(id: id, owner: o, pos: p, vel: v, kind: kind)
        case 17:
            let id = r.u16(), p = r.vec(), kind = GrenadeKind(rawValue: r.u8()) ?? .frag
            self = .grenadeBlast(id: id, pos: p, kind: kind)
        case 18:
            let s = r.u8(), a = r.u16(), why = r.u8()
            self = .money(soldier: s, amount: a, reason: why)
        case 19: self = .respawn(soldier: r.u8())
        case 20:
            let a = r.u8(), t = r.u8()
            self = .areaTaken(area: a, team: t)
        case 21:
            let s = r.u8(), xp = r.u16(), taken = r.u8()
            let levels = SoldierClass.allCases.map { _ in r.u8() }
            self = .progress(soldier: s, xp: xp, taken: taken, levels: levels, mods: SoldierClass.choices.map { _ in r.u16() })
        case 22:
            let s = r.u8(), gun = r.u8(), spawn = r.i8()
            self = .classChosen(soldier: s, gun: gun, spawn: spawn)
        case 23:
            let s = r.u8(), reason = r.u8()
            self = .career(soldier: s, reason: reason)
        case 24:
            let s = r.u8(), tenths = r.u8()
            self = .blinded(soldier: s, tenths: tenths)
        case 25: self = .flashEarned(soldier: r.u8())
        case 26: self = .underdog(team: r.u8())
        case 27: self = .topReached(soldier: r.u8(), stars: r.u8())
        case 28:
            let i = r.u32(), c = r.u16(), t = r.bool()
            self = .lootSet(index: i, count: c, taken: t)
        case 29:
            let i = r.u32(), t = r.u8(), g = r.u8(), c = r.u16(), p = r.vec(), m = r.u16(), b = r.i32()
            self = .lootAdd(index: i, type: t, gun: g, count: c, pos: p, mods: m, box: b)
        case 30: self = .moveSound(soldier: r.u8(), kind: r.u8())
        case 31:
            let k = r.i8(), v = r.u8(), wp = r.string(), h = r.bool()
            self = .knock(knocker: k, victim: v, weapon: wp, headshot: h)
        case 32: self = .revive(reviver: r.u8(), victim: r.u8())
        case 33:
            let i = r.u8(), p = r.vec()
            self = .mechLanded(id: i, pos: p)
        case 34:
            let k = r.u8(), p = r.vec(), v = r.vec(), t = r.u8()
            self = .rocket(kind: k, pos: p, vel: v, target: t)
        case 35:
            let i = r.u8(), p = r.vec()
            self = .mechWrecked(id: i, pos: p)
        case 45:
            let s = r.u8(), rocket = r.bool()
            self = .suitShot(soldier: s, rocket: rocket)
        case 40:
            let i = r.u32(), p = r.vec()
            self = .carBlown(prop: i, pos: p)
        case 41:
            self = .wallHole(WallHole(&r))
        case 42:
            self = .buildingDown(BuildingDown(&r))
        case 83:
            let k = r.u16()
            self = .door(door: k, state: r.u8())
        case 84:
            let k = r.u16()
            self = .doorBroken(door: k, gone: r.u8())
        case 85:
            let ks = (0..<Int(r.u8())).map { _ in r.u32() }
            self = .glassBroken(panes: ks, from: r.vec())
        case 70:
            let prop = r.u16(), pos = r.vec()
            self = .barrelBlown(prop: prop, pos: pos)
        case 71:
            let prop = r.u16(), offset = r.vec(), vx = r.f32(), vz = r.f32(), turn = r.f32(), spin = r.f32()
            let tilt = r.f32(), tiltVel = r.f32(), tx = r.f32(), tz = r.f32()
            self = .barrelPushed(prop: prop, offset: offset, vel: float2(vx, vz), turn: turn, spin: spin, tilt: tilt, tiltVel: tiltVel, tipDir: float2(tx, tz))
        case 72:
            let prop = r.u16(), at = r.vec(), dir = r.vec(), radius = r.f32(), depth = r.f32()
            self = .barrelDented(prop: prop, at: at, dir: dir, radius: radius, depth: depth)
        case 60:
            let id = r.u16(), owner = r.u8(), kind = r.u8(), pos = r.vec(), target = Int32(bitPattern: r.u32()), label = r.string()
            self = .ping(id: id, owner: owner, kind: kind, pos: pos, target: target, label: label)
        case 61: self = .pingCancel(id: r.u16())
        case 62: self = .pingHidden
        case 50:
            let m = r.u8(), side = r.u8(), p = r.vec(), v = r.vec()
            self = .plasmaShot(mech: m, side: side, pos: p, vel: v)
        case 51:
            let p = r.vec(), n = r.vec()
            self = .plasmaHit(pos: p, normal: n)
        case 52:
            let m = r.u8(), p = r.vec()
            self = .mechSmash(mech: m, pos: p)
        case 65:
            let s = r.u8(), swing = r.u8()
            self = .melee(soldier: s, swing: swing)
        case 66:
            let p = r.vec(), d = r.vec(), k = r.u8()
            self = .knifeHit(pos: p, dir: d, kind: k)
        case 73:
            let s = r.u8(), strike = r.u8()
            self = .katana(soldier: s, strike: strike)
        case 74:
            let m = r.u8(), a = r.vec(), b = r.vec()
            self = .sylvaraShot(mech: m, from: a, to: b)
        case 75:
            self = .wallPing(pos: r.vec())
        case 76:
            self = .hexBomb(pos: r.vec())
        case 77:
            let m = r.u8()
            self = .bubblePing(mech: m, pos: r.vec())
        case 78:
            let p = r.vec(), d = r.vec()
            self = .meleeSparks(pos: p, dir: d, size: r.u8())
        case 79:
            let id = r.u16(), mech = r.u8(), shape = r.u8(), along = r.f32()
            self = .grenadeStuck(id: id, mech: mech, shape: shape, along: along, out: r.vec())
        case 80:
            let m = r.u8(), a = r.vec(), b = r.vec()
            self = .ultraShot(mech: m, from: a, to: b, took: r.u8())
        case 81:
            let m = r.u8(), by = r.u8(), won = r.u8()
            self = .commandeered(mech: m, by: by, won: won != 0, back: won == 2)
        case 82:
            let m = r.u8(), k = r.u8(), a = r.vec(), b = r.vec(), t = r.u8()
            self = .sylvaraRound(mech: m, round: k, from: a, to: b, target: t, soldier: r.u8())
        default: return nil
        }
        if !r.ok { return nil }
    }
}

struct SnapshotPacket: Equatable {
    var tick: UInt32 = 0
    /// When the host took this, in milliseconds on its own clock: what a client times the others' movement by.
    var hostTime: UInt32 = 0
    /// Which match this belongs to. A late one from a match that has ended must not restart it.
    var matchId: UInt16 = 0
    /// Which soldier this client controls.
    var you: UInt8 = 0
    /// The newest of the client's commands the host has applied; prediction replays anything later.
    var ackCommand: UInt32 = 0
    var full = false
    /// Big teams don't fit one datagram, so a snapshot's soldiers may be spread across several packets.
    var map: UInt8 = 0
    var firstSoldier: UInt8 = 0
    var totalSoldiers: UInt8 = 0
    var phase: UInt8 = 0
    var phaseTime: Float = 0
    var timeLeft: Float = 0
    var roundNumber: UInt16 = 0
    var scoreA: UInt8 = 0
    var scoreD: UInt8 = 0
    var matchOver = false
    var bombPlanted = false
    var bombDropped = false
    var bombPos = float3.zero
    var bombTimer: Float = 0
    var bombSite: UInt8 = 0
    /// Territory: each area's owner and whoever is taking it (0 nobody, 1 attackers, 2 defenders) and how far along.
    struct Area: Equatable { var owner: UInt8, capturer: UInt8, progress: UInt8 }
    var areas: [Area] = []
    var waveTimer: Float = 0
    var ticketsA: UInt16 = 0
    var ticketsD: UInt16 = 0
    var soldiers: [SoldierState] = []
    /// When not everyone is in this snapshot (`SnapshotThinning`): whose each of `soldiers` is. Nil: a run of them from
    /// `firstSoldier`.
    var indices: [UInt8]?
    /// With `indices`: this is the snapshot's last part.
    var sparseLast = false
    /// The royale's state went in this tick's first part, and is not repeated here.
    var royaleAhead = false
    /// Mechs that didn't fit the first part (`RoyaleNet.roster`), in a part of their own.
    var moreMechs: [MechNet]?
    /// Whose `soldiers[k]` is.
    func index(of k: Int) -> Int { indices.map { Int($0[k]) } ?? Int(firstSoldier) + k }
    /// The last part of its tick: what completes the picture the others are blended from.
    var isLastPart: Bool { indices == nil ? Int(firstSoldier) + soldiers.count == Int(totalSoldiers) : sparseLast }
    /// The battle royale's shared state, in a royale match.
    var royale: RoyaleNet?
    /// Everything about how the receiving player is moving, when their soldier is in this part: what prediction
    /// replays their unacknowledged input from.
    var yourMotion: Motion?
    /// Sequence number of events[0]; later events follow in order.
    var firstEvent: UInt32 = 0
    var events: [NetEvent] = []

    /// Writes the state, then as many unacknowledged events as fit in one datagram.
    func encode(limit: Int = NetConfig.maxPacket) -> Data {
        var w = ByteWriter(kind: .snapshot)
        w.u32(tick)
        w.u32(hostTime)
        w.u16(matchId)
        w.u8(you)
        w.u32(ackCommand)
        w.bool(full)
        w.u8(map)
        w.u8(firstSoldier)
        w.u8(totalSoldiers)
        w.u8(phase)
        w.f32(phaseTime)
        w.f32(timeLeft)
        w.u16(roundNumber)
        w.u8(scoreA)
        w.u8(scoreD)
        w.u8((matchOver ? 1 : 0) | (bombPlanted ? 2 : 0) | (bombDropped ? 4 : 0) | (indices != nil ? 8 : 0) | (sparseLast ? 16 : 0) | (royaleAhead ? 32 : 0) | (moreMechs != nil ? 64 : 0))
        w.vec(bombPos)
        w.f32(bombTimer)
        w.u8(bombSite)
        w.u8(UInt8(areas.count))
        for a in areas { w.u8(a.owner); w.u8(a.capturer); w.u8(a.progress) }
        w.f32(waveTimer)
        w.u16(ticketsA)
        w.u16(ticketsD)
        w.u8(UInt8(soldiers.count))
        for (k, s) in soldiers.enumerated() {
            if let indices { w.u8(indices[k]) }
            s.encode(&w, full: full)
        }
        w.bool(royale != nil)
        royale?.encode(&w)
        w.bool(yourMotion != nil)
        yourMotion?.encode(&w)
        if let moreMechs {
            w.u8(UInt8(Swift.min(moreMechs.count, 255)))
            for m in moreMechs.prefix(255) { m.encode(&w) }
        }
        w.u32(firstEvent)
        // Whatever doesn't fit stays unacknowledged and goes out with the next snapshot.
        var body = Data()
        var fitted: UInt8 = 0
        for e in events where fitted < 255 {
            var one = ByteWriter(kind: .snapshot)
            let headerSize = one.count
            e.encode(&one)
            let payload = one.data.dropFirst(headerSize)
            if w.count + 1 + body.count + payload.count > limit { break }
            body.append(payload)
            fitted += 1
        }
        w.u8(fitted)
        w.append(body)
        return w.data
    }

    init() {}

    init?(_ r: inout ByteReader, previous: [SoldierState]) {
        tick = r.u32()
        hostTime = r.u32()
        matchId = r.u16()
        you = r.u8()
        ackCommand = r.u32()
        full = r.bool()
        map = r.u8()
        firstSoldier = r.u8()
        totalSoldiers = r.u8()
        phase = r.u8()
        phaseTime = r.f32()
        timeLeft = r.f32()
        roundNumber = r.u16()
        scoreA = r.u8()
        scoreD = r.u8()
        let bits = r.u8()
        matchOver = bits & 1 != 0
        bombPlanted = bits & 2 != 0
        bombDropped = bits & 4 != 0
        let sparse = bits & 8 != 0
        sparseLast = bits & 16 != 0
        royaleAhead = bits & 32 != 0
        bombPos = r.vec()
        bombTimer = r.f32()
        bombSite = r.u8()
        for _ in 0..<Int(r.u8()) {
            let o = r.u8(), c = r.u8(), p = r.u8()
            areas.append(Area(owner: o, capturer: c, progress: p))
        }
        waveTimer = r.f32()
        ticketsA = r.u16()
        ticketsD = r.u16()
        let n = Int(r.u8())
        // A delta snapshot can't be read without a full one to supply names first.
        if !full && previous.count != Int(totalSoldiers) { return nil }
        if !sparse && Int(firstSoldier) + n > Int(totalSoldiers) { return nil }
        soldiers.reserveCapacity(n)
        if sparse { indices = [] }
        for i in 0..<n {
            var index = Int(firstSoldier) + i
            if sparse {
                let k = r.u8()
                guard Int(k) < Int(totalSoldiers) else { return nil }
                indices?.append(k)
                index = Int(k)
            }
            soldiers.append(SoldierState(&r, full: full, previous: index < previous.count ? previous[index] : nil))
        }
        if r.bool() { royale = RoyaleNet(&r) }
        if r.bool() { yourMotion = Motion(&r) }
        if bits & 64 != 0 { moreMechs = (0..<Int(r.u8())).map { _ in MechNet(&r) } }
        firstEvent = r.u32()
        let m = Int(r.u8())
        for _ in 0..<m {
            guard let e = NetEvent(&r) else { return nil }
            events.append(e)
        }
        if !r.ok { return nil }
    }
}

/// The guns lying on the ground. Sent whole whenever it changes and a few times a second anyway, so a lost
/// packet or a late joiner catches up by itself.
struct WeaponsPacket: Equatable {
    struct Item: Equatable {
        var id: UInt16
        var kind: UInt8
        var pos: float3
        var yaw: Float
        var mods: UInt16 = 0
    }

    var revision: UInt32 = 0
    var items: [Item] = []

    func encode() -> Data {
        var w = ByteWriter(kind: .weapons)
        w.u32(revision)
        w.u8(UInt8(min(items.count, 70)))
        for i in items.prefix(70) {
            w.u16(i.id)
            w.u8(i.kind)
            w.vec(i.pos)
            w.f32(i.yaw)
            w.u16(i.mods)
        }
        return w.data
    }

    init() {}

    init?(_ r: inout ByteReader) {
        revision = r.u32()
        let n = Int(r.u8())
        for _ in 0..<n {
            let id = r.u16(), kind = r.u8(), pos = r.vec(), yaw = r.f32(), mods = r.u16()
            items.append(Item(id: id, kind: kind, pos: pos, yaw: yaw, mods: mods))
        }
        if !r.ok { return nil }
    }
}

/// Decides which events a client hasn't seen yet. The host keeps a rolling log; each snapshot repeats everything
/// past the client's acknowledgement.
struct EventLog {
    private(set) var events: [NetEvent] = []
    private(set) var firstSeq: UInt32 = 1
    private let capacity = 512

    var nextSeq: UInt32 { firstSeq + UInt32(events.count) }

    mutating func append(_ e: NetEvent) {
        events.append(e)
        if events.count > capacity {
            let extra = events.count - capacity
            events.removeFirst(extra)
            firstSeq += UInt32(extra)
        }
    }

    /// Events after `ack`, with the sequence number of the first.
    func unacknowledged(after ack: UInt32) -> (first: UInt32, events: ArraySlice<NetEvent>) {
        let start = max(ack + 1, firstSeq)
        let offset = Int(start - firstSeq)
        guard offset < events.count else { return (nextSeq, []) }
        return (start, events[offset...])
    }
}

/// The battle royale's state as the host sends it in every snapshot: enough for a client, which has built the same
/// loot from the same seed, to show the ship, the ring and the standings.
struct RoyaleNet: Equatable {
    var seed: UInt64 = 0
    var squads: UInt8 = 0
    var size: UInt8 = 0
    var players: UInt8 = 0
    var phase: UInt8 = 0
    var time: Float = 0
    var shipT: Float = 0
    var shipStart = float3.zero
    var shipEnd = float3.zero
    var stage: UInt8 = 0
    var stageT: Float = 0
    var shrinking = false
    var stageShrink: Float = 0
    var center = float2.zero
    var radius: Float = 0
    var fromCenter = float2.zero
    var fromRadius: Float = 0
    var nextCenter = float2.zero
    var nextRadius: Float = 0
    var damage: Float = 0
    var squadsLeft: UInt8 = 0
    var winner: Int8 = -1
    /// Whether the mechs and the empty suits are in this part of a snapshot. They go once a tick, in its first part;
    /// with a big royale's soldiers spread over several, every part carrying them all made some too big for one Wi-Fi
    /// frame.
    var mechsHere = true
    var mechs: [MechNet] = []
    /// When there are too many mechs for one part (a Mech Royale with everyone in one), `mechs` is only the first of
    /// them and the rest follow in parts of their own (`SnapshotPacket.moreMechs`); this is every mech's number, so a
    /// client knows which have gone. Nil: `mechs` is all of them.
    var roster: [UInt8]?
    /// Anti-mech suits standing empty.
    var suits: [SuitNet] = []
    /// Mobile buy stations planted (`Game.plantStation`).
    var planted: [PlantedNet] = []
    /// Mech Royale's clock, in a Mech Royale (`HexRoyale.swift`).
    var hex: HexNet?
    /// Zombie mode's wave, in zombie mode (`Zombies.swift`).
    var zombies: ZombieNet?
    /// Mech Killstreak's streaks and comebacks, in Mech Killstreak (`MechKillstreak.swift`).
    var killstreak: KillstreakNet?
    /// Downpour's score, meters and river, in Downpour (`Downpour.swift`).
    var downpour: DownpourNet?

    func encode(_ w: inout ByteWriter) {
        w.u32(UInt32(truncatingIfNeeded: seed))
        w.u32(UInt32(truncatingIfNeeded: seed >> 32))
        w.u8(squads); w.u8(size); w.u8(phase)
        w.f32(time); w.f32(shipT); w.vec(shipStart); w.vec(shipEnd)
        w.u8(stage); w.f32(stageT); w.bool(shrinking); w.f32(stageShrink)
        w.f32(center.x); w.f32(center.y); w.f32(radius)
        w.f32(fromCenter.x); w.f32(fromCenter.y); w.f32(fromRadius)
        w.f32(nextCenter.x); w.f32(nextCenter.y); w.f32(nextRadius)
        w.f32(damage); w.u8(squadsLeft); w.i8(winner); w.u8(players)
        // 255 mechs: the mechs and the empty suits are in another part of this tick (`mechsHere`).
        if mechsHere {
            w.u8(UInt8(Swift.min(mechs.count, 254)))
            for m in mechs.prefix(254) { m.encode(&w) }
            w.u8(roster.map { UInt8(Swift.min($0.count, 254)) } ?? 255)
            for id in (roster ?? []).prefix(254) { w.u8(id) }
            w.u8(UInt8(clamping: suits.count))
            for s in suits.prefix(255) { s.encode(&w) }
            w.u8(UInt8(clamping: planted.count))
            for p in planted.prefix(255) { p.encode(&w) }
        } else {
            w.u8(255)
        }
        w.bool(hex != nil)
        hex?.encode(&w)
        w.bool(zombies != nil)
        zombies?.encode(&w)
        w.bool(killstreak != nil)
        killstreak?.encode(&w)
        w.bool(downpour != nil)
        downpour?.encode(&w)
    }

    init() {}

    init(_ r: inout ByteReader) {
        seed = UInt64(r.u32()) | UInt64(r.u32()) << 32
        squads = r.u8(); size = r.u8(); phase = r.u8()
        time = r.f32(); shipT = r.f32(); shipStart = r.vec(); shipEnd = r.vec()
        stage = r.u8(); stageT = r.f32(); shrinking = r.bool(); stageShrink = r.f32()
        center = float2(r.f32(), r.f32()); radius = r.f32()
        fromCenter = float2(r.f32(), r.f32()); fromRadius = r.f32()
        nextCenter = float2(r.f32(), r.f32()); nextRadius = r.f32()
        damage = r.f32(); squadsLeft = r.u8(); winner = r.i8(); players = r.u8()
        let mechCount = Int(r.u8())
        if mechCount == 255 {
            mechsHere = false
        } else {
            for _ in 0..<mechCount { mechs.append(MechNet(&r)) }
            let rosterCount = Int(r.u8())
            if rosterCount != 255 { roster = (0..<rosterCount).map { _ in r.u8() } }
            for _ in 0..<Int(r.u8()) { suits.append(SuitNet(&r)) }
            for _ in 0..<Int(r.u8()) { planted.append(PlantedNet(&r)) }
        }
        if r.bool() { hex = HexNet(&r) }
        if r.bool() { zombies = ZombieNet(&r) }
        if r.bool() { killstreak = KillstreakNet(&r) }
        if r.bool() { downpour = DownpourNet(&r) }
    }
}

/// Zombie mode's night as the host has it (`ZombieState`): the wave, whether it is on or a breather (`ZombiePhase`),
/// the breather's seconds left, the wave's dead still to put down and all of them, and how many the squad has put down.
struct ZombieNet: Equatable {
    var wave: UInt16 = 0
    var phase: UInt8 = 0
    var timer: Float = 0
    var left: UInt16 = 0
    var total: UInt16 = 0
    var killed: UInt16 = 0

    func encode(_ w: inout ByteWriter) {
        w.u16(wave); w.u8(phase); w.f32(timer); w.u16(left); w.u16(total); w.u16(killed)
    }

    init() {}

    init(_ r: inout ByteReader) {
        wave = r.u16(); phase = r.u8(); timer = r.f32(); left = r.u16(); total = r.u16(); killed = r.u16()
    }
}

/// Mech Royale's clock as the host has it (`HexState`): the plan itself a client works out from the seed. Which stage,
/// phase and ring, whether it is closing, how far into it, the move's length, the hexes waiting for the bombers and
/// those bombed flat (a bit each), and who was cut off and can't be bought back.
struct HexNet: Equatable {
    var stage: UInt8 = 0
    var phase: UInt8 = 0
    var ring: UInt8 = 0
    var closing = false
    var t: Float = 0
    var window: Float = 0
    var doomed: UInt32 = 0
    var flattened: UInt32 = 0
    var lost: [UInt8] = []

    func encode(_ w: inout ByteWriter) {
        w.u8(stage); w.u8(phase); w.u8(ring); w.bool(closing)
        w.f32(t); w.f32(window)
        w.u32(doomed); w.u32(flattened)
        w.u8(UInt8(clamping: lost.count))
        for id in lost.prefix(255) { w.u8(id) }
    }

    init() {}

    init(_ r: inout ByteReader) {
        stage = r.u8(); phase = r.u8(); ring = r.u8(); closing = r.bool()
        t = r.f32(); window = r.f32()
        doomed = r.u32(); flattened = r.u32()
        for _ in 0..<Int(r.u8()) { lost.append(r.u8()) }
    }
}

/// A mobile buy station planted: where it stands, which way it faces, and who planted it.
struct PlantedNet: Equatable {
    var pos = float3.zero
    var yaw: Float = 0
    var owner: UInt8 = 0

    func encode(_ w: inout ByteWriter) {
        w.vec(pos); w.f32(yaw); w.u8(owner)
    }

    init() {}

    init(_ r: inout ByteReader) {
        pos = r.vec(); yaw = r.f32(); owner = r.u8()
    }
}

/// A mech as the host sends it, in the royale's state: enough to draw and pose it, and for its pilot's screen.
/// An anti-mech suit standing empty (`EmptySuit`): its number, where it stands and faces, its battery (255 full) and
/// shield, and its rocket pistol's rockets.
struct SuitNet: Equatable {
    var id: UInt16 = 0
    var pos = float3.zero
    var yaw: Float = 0
    var battery: UInt8 = 0
    var shield: UInt8 = 0
    var rockets: UInt8 = 0

    func encode(_ w: inout ByteWriter) {
        w.u16(id); w.vec(pos); w.f32(yaw)
        w.u8(battery); w.u8(shield); w.u8(rockets)
    }

    init() {}

    init(_ r: inout ByteReader) {
        id = r.u16(); pos = r.vec(); yaw = r.f32()
        battery = r.u8(); shield = r.u8(); rockets = r.u8()
    }
}

struct MechNet: Equatable {
    var id: UInt8 = 0
    var owner: UInt8 = 0
    var squad: UInt8 = 0
    /// Its pilot's soldier, or 255 for empty.
    var pilot: UInt8 = 255
    var pos = float3.zero
    var vel = float3.zero
    var yaw: Float = 0
    var pitch: Float = 0
    var legYaw: Float = 0
    /// Its armour, in twos (a mend shield over GABRIEL's tide armour comes to 72,000).
    var health: UInt16 = 0
    var dropT: Float = 0
    /// Bought and still coming down out of the sky (`SkyDrop.swift`): how high over the ground it hangs before it falls
    /// (0 for the old quick drop, and once it is down), and its hidden bubble, in twos. Sent only while it comes.
    var skyH: UInt16 = 0
    var skyShield: UInt16 = 0
    var stride: Float = 0
    /// 1 firing (SYLVARA: charging), 2 too hot; 8 SYLVARA held up by its thrusters, 16 climbing, 32 rolling (64: to the
    /// right), 128 hovering.
    var flags: UInt8 = 0
    /// Dashes in fiftieths, heat and the climb in from 0 to 255, the rockets' reload in twentieths of a second.
    var dashes: UInt8 = 0
    var heat: UInt8 = 0
    var embark: UInt8 = 0
    var rocketCool: UInt8 = 0
    /// What has been bought for it (`Mech.Features`), and how far through a sword stroke (or punch) it is, in 255ths.
    var features: UInt8 = 0
    var swing: UInt8 = 0
    /// How far each of those has been taken (`Mech.Marks`), and whether it is on the tide (`Mech.tide`).
    var marks: UInt16 = 0
    var tide = false
    /// Which kind it is (`Mech.Kind`), and for the ANVIL, how long its plasma cannons have still to vent their heat, in
    /// fiftieths of a second (flag 4: its punch is thrown with the left fist). For SYLVARA, `vent` is how far its rifle
    /// has charged, in fiftieths of a second, `heat` its flight's fuel and `rocketCool` the rifle's reload.
    var kind: UInt8 = 0
    var vent: UInt8 = 0
    /// What its own pilot's Mac needs to play their input on from where the host has it (`reconcileMech`): how much of
    /// a dash is left and which way (in 200ths of a second, and 256ths of a turn); SYLVARA's roll so far and the wait
    /// before the next (200ths of a second); and the time since Jump was last pressed (100ths, for a double tap).
    var dashT: UInt8 = 0
    var dashDir: UInt8 = 0
    var rollT: UInt8 = 0
    var rollWait: UInt8 = 0
    var jumpTap: UInt8 = 0
    /// Its states (`Game.statesByte`, `MechStates.swift`): 1 in a hop breaking free; above that, which way it falls
    /// wrecked, in 128ths of a turn.
    var states: UInt8 = 0
    /// Mind control (`MindControl.swift`): who rides helpless in it, or for a SYLVARA whose pilot's mind is away, whose
    /// (255 nobody), and the time left in fifths of a second. Commandeering (`Commandeer.swift`): who is at it (255
    /// nobody), and how near they are, in 255ths.
    var bound: UInt8 = 255
    var trance: UInt8 = 0
    var contestBy: UInt8 = 255
    var contest: UInt8 = 0
    /// Whoever on foot is fighting them for one standing empty (255 nobody).
    var contestRival: UInt8 = 255
    /// SYLVARA's MK-Ultra Shot: its charge (hundredths of a second) and wait (quarters).
    var ultra: UInt8 = 0
    var ultraCool: UInt8 = 0
    /// SYLVARA's special rounds (`SylvaraRounds.swift`): the one loaded, and the mend's and surge's waits (quarters of a
    /// second); and on any mech, a surge round's electricity left in it (twentieths).
    var round: UInt8 = 0
    var mendCool: UInt8 = 0
    var surgeCool: UInt8 = 0
    var surge: UInt8 = 0
    /// The cleric's shield, spear and bubble (`MechCleric.swift`): sent only for a cleric.
    var cleric: ClericNet?
    /// PHASM's own (`PhasmNet.swift`): sent for that kind only.
    var phasm: PhasmState?
    /// THE SEEKER's own (`MechSeeker.swift`): sent for that kind only.
    var seeker: SeekerNet?
    /// RAIJIN's own (`MechRaijin.swift`): sent for that kind only.
    var raijin: RaijinNet?

    /// How many bytes it takes up.
    var encodedSize: Int {
        var w = ByteWriter(kind: .snapshot)
        let header = w.count
        encode(&w)
        return w.count - header
    }

    func encode(_ w: inout ByteWriter) {
        w.u8(id); w.u8(owner); w.u8(squad); w.u8(pilot)
        w.vec(pos); w.vec(vel)
        w.f32(yaw); w.f32(pitch); w.f32(legYaw)
        w.u16(health); w.f32(dropT); w.f32(stride)
        w.u8(flags); w.u8(dashes); w.u8(heat); w.u8(embark); w.u8(rocketCool)
        w.u8(features); w.u8(swing)
        // What few mechs have is sent only for those that do.
        let mind = bound != 255 || trance != 0, fight = contestBy != 255 || contest != 0, shot = ultra != 0 || ultraCool != 0
        let rounds = round != 0 || mendCool != 0 || surgeCool != 0 || surge != 0
        let sky = skyH != 0
        w.u16(marks); w.u8((tide ? 1 : 0) | (mind ? 2 : 0) | (fight ? 4 : 0) | (shot ? 8 : 0) | (rounds ? 16 : 0) | (sky ? 32 : 0))
        w.u8(kind); w.u8(vent)
        w.u8(dashT); w.u8(dashDir); w.u8(rollT); w.u8(rollWait); w.u8(jumpTap)
        w.u8(states)
        if mind { w.u8(bound); w.u8(trance) }
        if fight { w.u8(contestBy); w.u8(contest); w.u8(contestRival) }
        if shot { w.u8(ultra); w.u8(ultraCool) }
        if rounds { w.u8(round); w.u8(mendCool); w.u8(surgeCool); w.u8(surge) }
        if sky { w.u16(skyH); w.u16(skyShield) }
        if kind == Mech.Kind.cleric.rawValue { (cleric ?? ClericNet()).encode(&w) }
        if kind == Mech.Kind.phasm.rawValue { (phasm ?? PhasmState()).encode(&w) }
        if kind == Mech.Kind.seeker.rawValue { (seeker ?? SeekerNet()).encode(&w) }
        if kind == Mech.Kind.raijin.rawValue { (raijin ?? RaijinNet()).encode(&w) }
    }

    init() {}

    init(_ r: inout ByteReader) {
        id = r.u8(); owner = r.u8(); squad = r.u8(); pilot = r.u8()
        pos = r.vec(); vel = r.vec()
        yaw = r.f32(); pitch = r.f32(); legYaw = r.f32()
        health = r.u16(); dropT = r.f32(); stride = r.f32()
        flags = r.u8(); dashes = r.u8(); heat = r.u8(); embark = r.u8(); rocketCool = r.u8()
        features = r.u8(); swing = r.u8()
        marks = r.u16()
        let more = r.u8()
        tide = more & 1 != 0
        kind = r.u8(); vent = r.u8()
        dashT = r.u8(); dashDir = r.u8(); rollT = r.u8(); rollWait = r.u8(); jumpTap = r.u8()
        states = r.u8()
        if more & 2 != 0 { bound = r.u8(); trance = r.u8() }
        if more & 4 != 0 { contestBy = r.u8(); contest = r.u8(); contestRival = r.u8() }
        if more & 8 != 0 { ultra = r.u8(); ultraCool = r.u8() }
        if more & 16 != 0 { round = r.u8(); mendCool = r.u8(); surgeCool = r.u8(); surge = r.u8() }
        if more & 32 != 0 { skyH = r.u16(); skyShield = r.u16() }
        if kind == Mech.Kind.phasm.rawValue { phasm = PhasmState(&r) }
        if kind == Mech.Kind.cleric.rawValue { cleric = ClericNet(&r) }
        if kind == Mech.Kind.seeker.rawValue { seeker = SeekerNet(&r) }
        if kind == Mech.Kind.raijin.rawValue { raijin = RaijinNet(&r) }
    }
}

/// A cleric's own (`MechCleric.swift`): its shield held up (flag 1) and how far raised, in 255ths; its spear's phase
/// (`ClericSpear.Phase`), grip and the way its tip points (yaw and pitch in 10,000ths of a radian); how far through a
/// throw, a jab and taking the spear back as it's caught (200ths of a second); the spear's wait (tenths
/// of a second), the bubble's time left (sevenths) and wait (quarters); what the bubble can still take of what's fired into it.
struct ClericNet: Equatable {
    var flags: UInt8 = 0
    var guardK: UInt8 = 0
    var phase: UInt8 = 0
    var spearAt = float3.zero
    var spearYaw: Int16 = 0
    var spearPitch: Int16 = 0
    var throwT: UInt8 = 0
    var jabT: UInt8 = 0
    var catchT: UInt8 = 255
    var spearCool: UInt8 = 0
    var bubbleT: UInt8 = 0
    var bubbleCool: UInt8 = 0
    var bubbleHP: UInt16 = 0

    func encode(_ w: inout ByteWriter) {
        w.u8(flags); w.u8(guardK); w.u8(phase)
        w.vec(spearAt); w.i16(spearYaw); w.i16(spearPitch)
        w.u8(throwT); w.u8(jabT); w.u8(catchT); w.u8(spearCool); w.u8(bubbleT); w.u8(bubbleCool); w.u16(bubbleHP)
    }

    init() {}

    init(_ r: inout ByteReader) {
        flags = r.u8(); guardK = r.u8(); phase = r.u8()
        spearAt = r.vec(); spearYaw = r.i16(); spearPitch = r.i16()
        throwT = r.u8(); jabT = r.u8(); catchT = r.u8(); spearCool = r.u8(); bubbleT = r.u8(); bubbleCool = r.u8(); bubbleHP = r.u16()
    }
}

extension Motion {
    /// How many fields `Motion` has, all of them sent. A new one has to be sent too, or the client's prediction starts
    /// from it as nothing every time the host's word comes (as the sprint's wind-up once did: no client ever sprinted).
    static let fieldsSent = 53

    /// Every field, for prediction on the client to start from exactly where the host's movement was.
    func encode(_ w: inout ByteWriter) {
        w.u8(state.rawValue)
        var bits: UInt8 = 0
        for (i, b) in [sprinting, jumpHeld, crouchHeld, useHeld, jumped, climbing, climbUsed, launching].enumerated() where b { bits |= 1 << UInt8(i) }
        w.u8(bits)
        for f in [jumpBuffer, airT, slideT, slideCooldown, wallT, kickT, kickSide, climbT, mantleT, mantleTime,
                  zipAlong, zipDir, zipSpeed, zipCooldown, landPenalty, landSpeed, landT, eyeDrop, stateT, sprintWind] { w.f32(f) }
        for v in [wallNormal, wallApproach, lastKickNormal, mantleFrom, mantleTo, mantleExit] { w.vec(v) }
        w.u8(UInt8(clamping: wallKicks))
        w.i16(Int16(clamping: zip))
        // The anti-mech suit's double jump and grapple.
        w.u8(UInt8(clamping: airJumps))
        w.u8(hook.rawValue)
        w.i16(Int16(clamping: hookMech))
        for f in [boostT, hookT, hookRide, grappleCool] { w.f32(f) }
        w.vec(hookAt)
        w.vec(hookDir)
        // One of the dead climbing like a spider (`spiderSlice`): never a joiner's own, but sent all the same.
        w.bool(spider)
        w.vec(spiderNormal)
        for f in [spiderOut, spiderFrom, spiderTop, spiderOutY, spiderStuck] { w.f32(f) }
    }

    init(_ r: inout ByteReader) {
        self.init()
        state = MoveState(rawValue: r.u8()) ?? .ground
        let bits = r.u8()
        func bit(_ i: UInt8) -> Bool { bits & (1 << i) != 0 }
        sprinting = bit(0); jumpHeld = bit(1); crouchHeld = bit(2); useHeld = bit(3)
        jumped = bit(4); climbing = bit(5); climbUsed = bit(6); launching = bit(7)
        jumpBuffer = r.f32(); airT = r.f32(); slideT = r.f32(); slideCooldown = r.f32(); wallT = r.f32()
        kickT = r.f32(); kickSide = r.f32(); climbT = r.f32(); mantleT = r.f32(); mantleTime = r.f32()
        zipAlong = r.f32(); zipDir = r.f32(); zipSpeed = r.f32(); zipCooldown = r.f32(); landPenalty = r.f32()
        landSpeed = r.f32(); landT = r.f32(); eyeDrop = r.f32(); stateT = r.f32(); sprintWind = r.f32()
        wallNormal = r.vec(); wallApproach = r.vec(); lastKickNormal = r.vec()
        mantleFrom = r.vec(); mantleTo = r.vec(); mantleExit = r.vec()
        wallKicks = Int(r.u8())
        zip = Int(r.i16())
        airJumps = Int(r.u8())
        hook = Hook(rawValue: r.u8()) ?? .none
        hookMech = Int(r.i16())
        boostT = r.f32(); hookT = r.f32(); hookRide = r.f32(); grappleCool = r.f32()
        hookAt = r.vec()
        hookDir = r.vec()
        spider = r.bool()
        spiderNormal = r.vec()
        spiderOut = r.f32(); spiderFrom = r.f32(); spiderTop = r.f32(); spiderOutY = r.f32(); spiderStuck = r.f32()
    }
}

