import Foundation
import Metal
import simd

/// `--inventory-test`: the battle royale inventory (`Inventory.swift`). How much goes in a space; twelve spaces and no
/// more; people walk over nothing but dog tags, Use tops up and fills free spaces only, and swaps when full; heals used from the healing slot; the
/// explosive slot and its wheel; the grenade launcher firing the frags carried; one mobile station; death boxes; bots
/// kept within the twelve spaces through a whole match; and the inventory as it goes over the network.
enum InventoryTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }

        // MARK: the pack on its own

        let sizes: [BagItem: Int] = [.lightAmmo: 60, .heavyAmmo: 60, .marksmanAmmo: 15, .rockets: 4, .patch: 6, .medpack: 2,
                                     .cell: 6, .battery: 2, .frag: 2, .flash: 1, .smoke: 1, .station: 1, .shells: 24]
        check("each thing's stack in a space: rounds 60, sniper rounds 15, rockets 4, patches and cells 6, med packs and batteries 2, frags 2, flash and smoke 1, shells 24",
              BagItem.allCases.allSatisfy { sizes[$0] == $0.perSpace }, BagItem.allCases.map { "\($0.name) \($0.perSpace)" }.joined(separator: ", "))
        var bag = Bag()
        let went = bag.add(.lightAmmo, 1000)
        check("twelve spaces and no more: 1000 light rounds, 720 go in", went == 720 && bag.used == 12 && bag.free == 0, "\(went) in, \(bag.used) spaces")
        check("full, nothing else goes in", bag.add(.patch, 1) == 0 && bag.room(for: .patch) == 0)
        bag = Bag()
        bag.add(.lightAmmo, 45)
        bag.add(.patch, 6)
        let top = bag.add(.lightAmmo, 30)
        check("a part stack is topped up first, the rest into a free space", top == 30 && bag.stacks.filter { $0.item == .lightAmmo }.map(\.count) == [60, 15],
              "\(bag.stacks.map { "\($0.item.name) \($0.count)" })")
        bag.remove(.lightAmmo, 10)
        check("rounds fired come off the smaller stack first", bag.stacks.filter { $0.item == .lightAmmo }.map(\.count) == [60, 5])
        bag = Bag()
        bag.add(.marksmanAmmo, 15)
        check("a stack splits in two, the bigger half staying", bag.split(at: 0) && bag.stacks.map(\.count) == [8, 7], "\(bag.stacks.map(\.count))")
        var one = Bag()
        one.add(.flash, 1)
        check("one of a thing doesn't split", !one.split(at: 0))
        var station = Bag()
        station.add(.station, 3)
        check("one mobile station at a time", station.count(.station) == 1 && station.room(for: .station) == 0)
        var npc = Bag()
        npc.endless = true
        check("the map's own people have rounds without end, and take up no space with them", npc.count(.heavyAmmo) == 9999 && npc.used == 0)

        // MARK: the wheel

        let input = ExplosiveInput()
        let dt: Float = 1 / 60
        func press(_ seconds: Float, move: float2 = .zero) -> ExplosiveIntent? {
            var got: ExplosiveIntent?
            for k in 0..<Int(seconds / dt) {
                if let i = input.step(down: true, look: k == Int(PingInput.holdTime / dt) + 2 ? move : .zero, dt: dt) { got = i }
            }
            return input.step(down: false, look: .zero, dt: dt) ?? got
        }
        check("the explosive button tapped uses the explosive selected", press(0.1) == .use)
        check("held, its wheel opens; let go in the middle and nothing changes", press(0.5) == nil)
        var wheelOK = true
        for e in Explosive.allCases {
            let a = Float(e.rawValue) * 2 * .pi / Float(Explosive.allCases.count)
            let got = press(0.5, move: float2(sin(a), -cos(a)) * PingInput.wheelTravel * 0.8)
            if got != .pick(e) { wheelOK = false; print("   pointing at \(e.name) chose \(String(describing: got))") }
        }
        check("held and pointed at each of the six, that one is chosen", wheelOK)

        // MARK: in a match

        let map = GameMap(id: .timberfall)
        if map.royale == nil { map.royale = RoyaleSim.makeTestLayout(map) }
        let game = Game(map: map)
        game.playerAutopilot = true
        game.setupRoyale(player: CharacterRoster.fallback, squads: 4, size: 1, seed: 4)
        // Played as a person: on autopilot the player counts as a bot, which takes from death boxes as it walks over them.
        game.playerAutopilot = false
        guard let r = game.royale else { return false }
        let spot = map.royale!.loot.first!.position
        func ground(_ p: float3) -> float3 { float3(p.x, game.world.groundHeight(at: p + float3(0, 2, 0)), p.z) }
        func reset() {
            game.startRoyale()
            r.phase = .live
            r.stages = []
            r.radius = 1e6
            for i in r.loot.indices { r.loot[i].taken = true }
            for (i, s) in game.soldiers.enumerated() {
                s.kit.aboard = false
                s.brain = nil
                s.pos = ground(spot + float3(Float(i) * 40, 0, 0))
                s.vel = .zero
                s.motion = Motion()
                s.onGround = true
            }
        }
        reset()
        let me = game.player!, other = game.soldiers[1]
        func step(_ seconds: Float, _ cmd: UserCmd? = nil, who: Soldier? = nil) {
            for _ in 0..<Swift.max(1, Int(seconds / dt)) {
                let s = who ?? me
                var c = cmd ?? UserCmd(yaw: s.yaw, pitch: s.pitch)
                game.simulate(s, cmd: &c, dt: dt)
                game.updateRoyale(dt: dt)
            }
        }
        func drop(_ type: LootType, _ count: Int, at p: float3) -> Int {
            r.addLoot(LootItem(type: type, count: count, pos: p))
            return r.loot.count - 1
        }
        func fill(_ s: Soldier, except keep: [BagStack] = []) {
            s.kit.bag.clear()
            for st in keep { s.kit.bag.add(st.item, st.count) }
            while s.kit.bag.free > 0 { s.kit.bag.add(.heavyAmmo, 60) }
        }
        check("the inventory is a battle royale's", game.hasInventory)

        // People take nothing by walking over it but a dog tag: heals, money and the rest wait for Use, which fills free
        // spaces and tops up stacks, no more.
        me.equip(.rifle, mag: WeaponDef.rifle.magazine, reserve: 0)
        me.kit.bag.clear()
        me.yaw = 0
        me.pitch = -0.6
        let heap = drop(.patch, 20, at: me.pos + float3(0, 0, -0.6))
        step(0.1)
        let heapTarget = game.royaleUseTarget(me)
        check("walked over, a heap of patch kits stays down, and Use points at it", me.kit.bag.count(.patch) == 0 && !r.loot[heap].taken && heapTarget == heap,
              "carried \(me.kit.bag.count(.patch)), target \(String(describing: heapTarget))")
        let tookHeap = game.royaleUse(me)
        check("Use picks the heap up into the spaces it needs", tookHeap && me.kit.bag.count(.patch) == 20 && me.kit.bag.used == 4 && r.loot[heap].taken,
              "\(me.kit.bag.count(.patch)) patches in \(me.kit.bag.used) spaces")
        let cash = drop(.cash, 350, at: me.pos + float3(0, 0, -0.6))
        let moneyBefore = me.bank ?? me.money
        step(0.1)
        check("money walked over stays down too", (me.bank ?? me.money) == moneyBefore && !r.loot[cash].taken && game.royaleUseTarget(me) == cash)
        let tookCash = game.royaleUse(me)
        check("and Use picks it up", tookCash && (me.bank ?? me.money) > moneyBefore && r.loot[cash].taken, "\(moneyBefore) -> \(me.bank ?? me.money)")
        // Rounds need Use, even with room for them.
        me.yaw = 0
        me.pitch = -0.6
        let rounds = drop(.heavyAmmo, 75, at: me.pos + float3(0, 0, -0.6))
        step(0.1)
        let roundsTarget = game.royaleUseTarget(me)
        check("rounds walked over stay down, and Use points at them", me.kit.bag.count(.heavyAmmo) == 0 && !r.loot[rounds].taken && roundsTarget == rounds,
              "carried \(me.kit.bag.count(.heavyAmmo)), target \(String(describing: roundsTarget))")
        let tookRounds = game.royaleUse(me)
        check("Use picks the rounds up", tookRounds && me.kit.bag.count(.heavyAmmo) == 75 && r.loot[rounds].taken, "carried \(me.kit.bag.count(.heavyAmmo))")
        fill(me, except: [BagStack(item: .patch, count: 4), BagStack(item: .lightAmmo, count: 50)])
        let few = drop(.lightAmmo, 30, at: me.pos + float3(0, 0, -0.6))
        let tookFew = game.royaleUse(me)
        check("with room for only some, Use takes what fits and leaves the rest", tookFew && me.kit.bag.count(.lightAmmo) == 60 && r.loot[few].count == 20 && !r.loot[few].taken,
              "carried \(me.kit.bag.count(.lightAmmo)), left \(r.loot[few].count)")
        r.loot[few].taken = true
        fill(me, except: [BagStack(item: .patch, count: 4)])
        let more = drop(.patch, 5, at: me.pos + float3(0, 0, -0.6))
        step(0.1)
        check("full, walked over: the patches stay down", me.kit.bag.count(.patch) == 4 && r.loot[more].count == 5)
        let toppedUp = game.royaleUse(me)
        check("full, Use: the patch stack is topped up to 6 and the rest left lying", toppedUp && me.kit.bag.count(.patch) == 6 && r.loot[more].count == 3
              && !r.loot[more].taken, "\(me.kit.bag.count(.patch)) carried, \(r.loot[more].count) left")
        r.loot[more].taken = true
        let cell = drop(.cell, 2, at: me.pos + float3(0, 0, -0.6))
        me.yaw = 0
        me.pitch = -0.6
        step(0.1)
        check("full, walked over: something not carried isn't taken", me.kit.bag.count(.cell) == 0 && !r.loot[cell].taken)

        // Use swaps: the stack worth least goes down for it. Heavy rounds for no gun carried go first.
        let plan = game.swapPlan(for: .cell, me)
        let target = game.royaleUseTarget(me)
        check("full: Use offers to swap, dropping a stack of rounds for no gun carried",
              plan.map { me.kit.bag.stacks[$0].item == .heavyAmmo } == true && target == cell, "plan \(String(describing: plan)), target \(String(describing: target))")
        let heavyBefore = me.kit.bag.count(.heavyAmmo)
        let swapped = game.royaleUse(me)
        check("the swap takes the cells and puts the heavy rounds down", swapped && me.kit.bag.count(.cell) == 2 && me.kit.bag.count(.heavyAmmo) == heavyBefore - 60
              && r.loot.contains { !$0.taken && $0.type == .heavyAmmo && $0.count == 60 && length($0.pos - me.pos) < 2 },
              "swapped \(swapped), cells \(me.kit.bag.count(.cell)), heavy \(heavyBefore) to \(me.kit.bag.count(.heavyAmmo))")
        step(0.3)
        check("what was put down isn't walked straight back up", me.kit.bag.count(.heavyAmmo) == heavyBefore - 60)
        var noRoom = Bag()
        noRoom.add(.station, 1)
        for _ in 0..<11 { noRoom.add(.medpack, 2) }
        me.kit.bag = noRoom
        check("nothing to swap for a second mobile station", game.swapPlan(for: .station, me) == nil)

        // The inventory screen's actions, as the host does them.
        me.kit.bag.clear()
        me.kit.bag.add(.lightAmmo, 100)
        me.kit.bag.add(.frag, 2)
        let lootBefore = r.loot.count
        game.inventoryAction(.dropSome(space: 0, item: .lightAmmo, box: nil), by: me)
        check("drop some: a handful of 15 rounds goes down", me.kit.bag.count(.lightAmmo) == 85 && r.loot.count == lootBefore + 1 && r.loot.last?.count == 15)
        game.inventoryAction(.split(space: 2, item: .frag), by: me)
        check("split: two frags become two spaces of one", me.kit.bag.stacks.filter { $0.item == .frag }.map(\.count) == [1, 1], "\(me.kit.bag.stacks.map { "\($0.item.name) \($0.count)" })")
        game.inventoryAction(.dropStack(space: 7, item: .lightAmmo, box: nil), by: me)
        check("drop a stack, by what was seen there if the pack moved meanwhile: a whole stack of light rounds goes down",
              me.kit.bag.count(.lightAmmo) == 40 && r.loot.last?.type == .lightAmmo && r.loot.last?.count == 45, "\(me.kit.bag.count(.lightAmmo)) left")
        let code = InvAction.dropStack(space: 3, item: .battery, box: 4321)
        let all: [InvAction] = [code, .dropSome(space: 11, item: .rockets, box: nil), .split(space: 5, item: .marksmanAmmo), .take(loot: 99_000), .pick(heal: 3, explosive: 5)]
        check("an inventory action comes back the same from its number", all.allSatisfy { InvAction(code: $0.code) == $0 })

        // Heals from the healing slot.
        me.kit.bag.clear()
        me.kit.bag.add(.patch, 3)
        me.kit.bag.add(.cell, 2)
        me.kit.plate = 2
        me.kit.shield = 0
        me.health = 60
        me.healPick = .cell
        check("the healing slot holds the heal picked, and the next heal is the other one carried", me.heal == .cell && me.nextHeal == .patch)
        var use = UserCmd(yaw: me.yaw, pitch: me.pitch)
        use.heal = me.heal.rawValue
        step(dt, use)
        step(Consumable.cell.useTime + 0.2)
        check("used from the slot: a shield cell", me.kit.bag.count(.cell) == 1 && me.kit.shield == 25, "cells \(me.kit.bag.count(.cell)), shield \(me.kit.shield)")
        me.kit.bag.remove(.cell, 1)
        check("none left of the heal picked: the slot shows the next one carried", me.heal == .patch)

        // The explosive slot.
        me.kit.bag.clear()
        me.launcher = nil
        me.kit.bag.add(.flash, 1)
        me.kit.bag.add(.station, 1)
        me.explosivePick = .frag
        check("the explosive slot: the one picked while carried, else the first carried", me.explosive == .flash && me.explosives == [.flash, .station])
        me.equip(.rocketLauncher, mag: 0, reserve: 0)
        me.kit.bag.add(.frag, 4)
        check("a launcher sits in the explosive slot, taking no space", me.carries(.rocketLauncher) && me.kit.bag.used == 4)
        // An underbarrel launcher on the main gun fires the frags in the pack.
        var underbarrel = GunMods()
        underbarrel.underbarrel = 1
        me.equip(.carbine, mag: 30, reserve: 0, mods: underbarrel)
        step(1.2)
        let fragsBefore = me.kit.bag.count(.frag)
        var fire = UserCmd(yaw: me.yaw, pitch: 0.3)
        fire.attachment = true
        step(dt, fire)
        step(1.5)
        check("the underbarrel launcher fires the frags carried", me.kit.bag.count(.frag) < fragsBefore, "\(fragsBefore) to \(me.kit.bag.count(.frag)), holding \(me.holding)")

        // Death boxes.
        reset()
        other.equip(.smg, mag: 20, reserve: 0)
        other.kit.bag.clear()
        other.kit.bag.add(.lightAmmo, 90)
        other.kit.bag.add(.battery, 1)
        other.kit.plate = 2
        other.money = 300
        other.pos = ground(me.pos + float3(2, 0, 0))
        game.kill(other, by: me, weapon: "rifle", headshot: false)
        let boxIndex = r.loot.lastIndex { $0.type == .box && !$0.taken }
        let contents = boxIndex.map { game.boxContents($0) } ?? []
        let types = contents.map { r.loot[$0].type }
        check("killed, what they had goes in a death box where they fell, each kind of thing once", boxIndex.map { r.loot[$0].count == other.id } == true
              && contents.filter { r.loot[$0].type == .lightAmmo }.map { r.loot[$0].count } == [90] && types.contains(.battery) && types.contains(.plate2) && types.contains(.gun) && types.contains(.cash),
              "box \(String(describing: boxIndex)): \(types)")
        guard let b = boxIndex else { return false }
        me.kit.bag.clear()
        me.yaw = atan2(-(r.loot[b].pos.x - me.pos.x), -(r.loot[b].pos.z - me.pos.z))
        me.pitch = -0.4
        let useTarget = game.royaleUseTarget(me)
        check("Use on a death box opens it, not picks it up", useTarget == b && !game.royaleUse(me),
              "target \(String(describing: useTarget)) (\(useTarget.map { "\(r.loot[$0].type)" } ?? "-")), box \(b) \(length(r.loot[b].pos - me.pos)) m off")
        step(0.3)
        check("people don't walk over what's in a death box", me.kit.bag.isEmpty)
        let battery = contents.first { r.loot[$0].type == .battery }!
        game.inventoryAction(.take(loot: battery), by: me)
        check("taken from the box in the inventory screen", me.kit.bag.count(.battery) == 1 && r.loot[battery].taken)
        me.kit.bag.add(.patch, 6)
        game.inventoryAction(.dropStack(space: me.kit.bag.stacks.firstIndex { $0.item == .patch }!, item: .patch, box: b), by: me)
        check("dropped with the box open, it goes into the box", game.boxContents(b).contains { r.loot[$0].type == .patch })

        // MARK: the screen, dragged with the mouse

        // A stack dragged off the pack is dropped as DROP ALL drops it: the same action, so online it goes to the host in
        // the input. Let go over the pack or the slots, or pressed and let go where it began, nothing drops.
        if let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() {
            let ui = UIBatch(atlas: FontAtlas(device: device, queue: queue))
            let screen = InventoryScreen(game: game, hud: HUD(game: game))
            var sent: [InvAction] = []
            screen.send = { sent.append($0) }
            func frame(_ m: float2, down: Bool = false, held: Bool) {
                screen.update(dt: dt)
                ui.begin(size: float2(1600, 900))
                screen.mouse = m
                screen.clicked = down
                screen.mouseHeld = held
                screen.draw(ui)
            }
            func centre(_ name: String) -> float2 {
                guard let rc = screen.rects[name] else { return float2(-1, -1) }
                return float2(rc.x + rc.z * 0.5, rc.y + rc.w * 0.5)
            }
            // Pressed on a space, moved to `to` in a few steps with the button held, and let go there.
            func dragged(_ space: Int, to: float2) -> (sent: [InvAction], seen: BagItem?) {
                sent = []
                let from = centre("space \(space)")
                frame(from, down: true, held: true)
                var seen: BagItem?
                for k in 1...6 {
                    frame(from + (to - from) * Float(k) / 6, held: true)
                    seen = seen ?? screen.dragging
                }
                frame(to, held: false)
                return (sent, seen)
            }
            me.kit.bag.clear()
            me.kit.bag.add(.heavyAmmo, 60)
            me.kit.bag.add(.patch, 6)
            me.kit.bag.add(.frag, 2)
            screen.open()
            frame(float2(-1, -1), held: false)
            let patchAt = centre("space 1")
            frame(patchAt, down: true, held: false)
            let chose = screen.selected
            frame(patchAt, down: true, held: false)
            check("a space clicked is chosen, clicked again let go, and nothing drops", chose == 1 && screen.selected == nil && sent.isEmpty,
                  "chosen \(String(describing: chose)), then \(String(describing: screen.selected))")
            let onPack = dragged(1, to: centre("space 6"))
            check("a stack dragged and let go over the pack isn't dropped", onPack.seen == .patch && onPack.sent.isEmpty && me.kit.bag.count(.patch) == 6,
                  "dragging \(String(describing: onPack.seen)), sent \(onPack.sent)")
            let onSlots = dragged(1, to: centre("heal 0"))
            check("nor let go over the slots", onSlots.seen == .patch && onSlots.sent.isEmpty, "sent \(onSlots.sent)")
            let away = float2(1400, 450)
            let off = dragged(1, to: away)
            check("a stack dragged off the pack is dropped whole", off.sent == [.dropStack(space: 1, item: .patch, box: nil)], "sent \(off.sent)")
            // Online: the action goes to the host in the input, and the host drops it.
            var cmd = UserCmd()
            cmd.inv = off.sent.first
            var input = InputPacket()
            input.commands = [NetCommand(cmd, dt: dt, seq: 7)]
            var rd = ByteReader(input.encode())
            _ = rd.header()
            let lootCount = r.loot.count
            if let a = InputPacket(&rd)?.commands.first.map({ UserCmd($0) })?.inv { game.inventoryAction(a, by: me) }
            check("dragged off online, the host drops the stack at their feet", me.kit.bag.count(.patch) == 0 && r.loot.count == lootCount + 1
                  && r.loot.last?.type == .patch && r.loot.last?.count == 6 && r.loot.last?.box == -1, "\(me.kit.bag.count(.patch)) patch kits left")
            screen.open(box: b)
            frame(float2(-1, -1), held: false)
            let frags = me.kit.bag.stacks.firstIndex { $0.item == .frag } ?? 0
            let into = dragged(frags, to: away)
            if let a = into.sent.first { game.inventoryAction(a, by: me) }
            check("with a death box open, a stack dragged off the pack goes into the box", into.sent == [.dropStack(space: frags, item: .frag, box: b)]
                  && me.kit.bag.count(.frag) == 0 && game.boxContents(b).contains { r.loot[$0].type == .frag }, "sent \(into.sent)")
        } else {
            check("the screen, dragged with the mouse (needs a Metal device)", false)
        }
        let far = game.soldiers[2]
        far.pos = ground(r.loot[b].pos + float3(30, 0, 0))
        check("out of reach, nothing comes out of it", !game.inventoryAction(.take(loot: game.boxContents(b)[0]), by: far))
        for i in game.boxContents(b) { r.loot[i].taken = true }
        game.inventoryAction(.take(loot: contents.first { r.loot[$0].type == .cash }!), by: me)
        check("emptied, the box goes", r.loot[b].taken || game.boxContents(b).isEmpty)

        // MARK: over the network

        let host = game.soldiers[2]
        host.kit.bag.clear()
        host.kit.bag.add(.lightAmmo, 130)
        host.kit.bag.add(.medpack, 3)
        host.kit.bag.add(.smoke, 1)
        host.healPick = .battery
        host.explosivePick = .rocketLauncher
        let st = host.netState(outfit: "rook")
        var snap = SnapshotPacket()
        snap.full = true
        let emptySize = snap.encode().count
        snap.soldiers = [st]
        snap.totalSoldiers = 1
        var rd = ByteReader(snap.encode())
        _ = rd.header()
        let seen = game.soldiers[3]
        let decoded = SnapshotPacket(&rd, previous: [])
        if let back = decoded?.soldiers.first {
            seen.applyNetState(back, isYou: false, keepWeaponState: false, firstOfRound: false)
        } else {
            print("   the snapshot didn't decode: \(decoded == nil ? "nil" : "\(decoded!.soldiers.count) soldiers")")
        }
        if let back = decoded?.soldiers.first, back != st { print("   decoded differently: bag \(back.bag.count) stacks, picks \(back.picks)") }
        let size: Int = snap.encode().count - emptySize
        check("a soldier's pack and picks go over the network and come back the same", seen.kit.bag.stacks == host.kit.bag.stacks
              && seen.healPick == .battery && seen.explosivePick == .rocketLauncher && size <= st.encodedSize(full: true),
              "\(seen.kit.bag.stacks.map { "\($0.item.name) \($0.count)" }), \(size) of \(st.encodedSize(full: true)) bytes")
        var mine = UserCmd()
        mine.inv = .take(loot: 1234)
        var packet = InputPacket()
        packet.commands = [NetCommand(mine, dt: 1 / 60, seq: 1)]
        var cr = ByteReader(packet.encode())
        _ = cr.header()
        let got = InputPacket(&cr)?.commands.first.map { UserCmd($0) }
        check("an inventory action goes to the host with the command", got?.inv == .take(loot: 1234))

        // MARK: bots, a whole match

        let botGame = Game(map: map)
        botGame.playerAutopilot = true
        simRandom.state = 99
        botGame.setupRoyale(player: CharacterRoster.fallback, squads: 8, size: 3, seed: 11)
        var worst = ""
        var over = 0
        var t: Float = 0
        while let br = botGame.royale, br.phase != .ended && t < 900 {
            botGame.update(dt: dt, playerCmd: nil)
            t += dt
            if Int(t * 60) % 60 == 0 {
                for s in botGame.soldiers where s.alive {
                    let bag = s.kit.bag
                    if bag.used > Bag.spaces || bag.stacks.contains(where: { $0.count > $0.item.perSpace || $0.count <= 0 }) || bag.count(.station) > 1 {
                        over += 1
                        worst = "\(s.name) at \(Int(t)) s: \(bag.stacks.map { "\($0.item.name) \($0.count)" })"
                    }
                }
            }
        }
        let carried = botGame.soldiers.map { $0.kit.bag.used }.max() ?? 0
        check("bots keep to the twelve spaces and the stack sizes through a match", over == 0, over == 0 ? "\(Int(t)) s, the fullest \(carried) spaces" : worst)

        print(failures == 0 ? "inventory test: all passed" : "inventory test: \(failures) failed")
        return failures == 0
    }
}
