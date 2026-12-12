// The grenade launcher's pieces from the rest of the game, as they were at main 5ccde80 before it was retired.
// Not compiled: nothing outside Slipstream/ is in the build (project.yml).

// ---- Game/Soldier.swift: its WeaponDef (still in WeaponDef.all, so every kind keeps its number)
    /// Six frags as fast as the trigger is pulled, lobbed and going off where they land.
    static let grenadeLauncher = WeaponDef(
        kind: .grenadeLauncher, name: "GRENADE LAUNCHER", model: "grenade_launcher",
        damage: 0, headMultiplier: 1, rangeFalloff: 0,
        interval: 0.55, automatic: false, magazine: 6, reserve: 0,
        reloadTime: 3, drawTime: 0.8, price: 1400,
        spreadBase: 0, spreadMove: 0, heatPerShot: 0, heatMax: 0, kick: 0.04,
        moveScale: 0.85, killReward: 250,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.1117, 0.0595, 0),
        muzzle: float3(0.4842, 0.2165, 0),
        support: float3(0.3292, 0.1125, 0),
        viewOffset: float3(0.19, -0.25, -0.42), viewYaw: 0.07, viewPitch: 0.03)

// ---- Game/Royale.swift: on the ground, a floor in a building on a map with mechs
805-                } else if roll < 0.075 + 0.025 * Float(tier), let q = beside(spots[0].position) {
806:                    r.addLoot(LootItem(type: .gun, gun: .grenadeLauncher, pos: q))
807-                } else if roll < 0.14 + 0.03 * Float(tier), let q = beside(spots[spots.count - 1].position) {

// ---- Game/RoyaleShop.swift: sold at a buy station
            add(.grenadeLauncher, "GRENADE LAUNCHER", WeaponDef.grenadeLauncher.price,
                s.launcher == .grenadeLauncher ? "You have one." : "Fires the frags you carry. Carried as well as your guns.",
                s.launcher != .grenadeLauncher && !s.kit.suit)

// ---- Game/HUDInventory.swift: its magazine read as the frags carried
41:                let mag = wpn.kind == .grenadeLauncher ? p.grenades : p.mag[p.slot]
44:                let spare = wpn.kind == .grenadeLauncher ? "FRAGS" : wpn.kind.ownRounds ? "/ \(p.reserve[p.slot])" : "/ \(p.kit.bag.count(AmmoType.of(wpn.kind).item))"
130:        let pic = slotIcon(ui, e.icon, color: e.color, x: x, y: y, wide: e == .rocketLauncher || e == .grenadeLauncher, alpha: inHand ? 1 : 0.85)
135:        case .grenadeLauncher: count = "\(p.grenades) FRAGS"
232:        case .grenadeLauncher: return "GRENADE L."
284:        case .grenadeLauncher: return "gun_grenade_launcher"
295:        case .grenadeLauncher: return WeaponKind.grenadeLauncher.icon
