"""How loud each sound is in the game: its loudest 0.4 s in LUFS, before the volume the game plays it at (`Audio.swift`).

The sounds these took the place of had been balanced by ear over months, so each is as loud as the one before it, but for
those out of line with the rest: the interface and pieces of buildings brought down, footsteps and bullets striking up.
`make.py` writes what each file needs to get there into `Assets/audio/sfx/levels.json`.
"""

GAME = {
    "armed": -13.5, "beep": -12.6, "boom": -6.3, "buy": -17.8, "c.reactor": -11.1, "c.servo": -6.1, "c.spin": -12.7,
    "confirm": -20.5, "d.engine": -12.2, "defused": -13.4, "ding": -14.5, "dry": -21.5, "flashbang": -10.5, "frag": -9.6,
    "gun.carbine.close": -15.8, "gun.carbine.distant": -18.2, "gun.carbine.far": -17, "gun.carbine.mid": -18.2,
    "gun.carbine.own": -15.1, "gun.fal.close": -12.1, "gun.fal.distant": -17.2, "gun.fal.far": -14.8, "gun.fal.mid": -13.8,
    "gun.fal.own": -11.8, "gun.fifty.close": -12.3, "gun.fifty.distant": -16.8, "gun.fifty.far": -14.2, "gun.fifty.mid": -13.3,
    "gun.fifty.own": -10.2, "gun.grenadeLauncher.close": -16, "gun.grenadeLauncher.distant": -19.5,
    "gun.grenadeLauncher.far": -18, "gun.grenadeLauncher.mid": -19, "gun.grenadeLauncher.own": -14.5,
    "gun.heavyPistol.close": -13.7, "gun.heavyPistol.distant": -16.6, "gun.heavyPistol.far": -14.9, "gun.heavyPistol.mid": -15,
    "gun.heavyPistol.own": -12.4, "gun.machineGun.close": -14.4, "gun.machineGun.distant": -18.1, "gun.machineGun.far": -16.3,
    "gun.machineGun.mid": -15.7, "gun.machineGun.own": -14, "gun.marksman.close": -13.5, "gun.marksman.distant": -16.7,
    "gun.marksman.far": -15.1, "gun.marksman.mid": -15, "gun.marksman.own": -11.7, "gun.pistol.close": -18.3,
    "gun.pistol.distant": -19.6, "gun.pistol.far": -17.4, "gun.pistol.mid": -20.1, "gun.pistol.own": -18.2,
    "gun.rifle.close": -14, "gun.rifle.distant": -16.9, "gun.rifle.far": -15.5, "gun.rifle.mid": -15.2, "gun.rifle.own": -13.2,
    "gun.rocketLauncher.close": -13, "gun.rocketLauncher.distant": -16.5, "gun.rocketLauncher.far": -15,
    "gun.rocketLauncher.mid": -16, "gun.rocketLauncher.own": -11, "gun.smg.close": -19.2, "gun.smg.distant": -19,
    "gun.smg.far": -17.2, "gun.smg.mid": -20.6, "gun.smg.own": -19, "headshot": -14.1,
    "k.flesh": -15.5, "k.metal": -16.4, "k.swing": -14, "k.wall": -18.3, "katanaDeflect": -11, "katanaDraw": -10,
    "katanaSwing": -12, "kill": -15.9, "knock": -17, "knockedDown": -13.5,
    "locked": -15.8, "locking": -21.8, "lose": -14.7, "m.hardland": -13.9, "m.jump": -17.3, "m.kick": -17.2, "m.land": -22.9,
    "m.launch": -10.6, "m.mantle": -17.5, "m.scrape": -9.8, "m.slide": -17, "m.splash": -13.6, "m.wind": -7.4, "m.zip": -18,
    "m.zipwhine": -14.4, "mech.buildingCrash.near": -3.6, "mech.buildingGroan.near": -4, "mech.cannon.far": -13.3, "mech.cannon.mid": -13.7,
    "mech.cannon.near": -12.5, "mech.cannon.own": -12.5, "mech.hullHit0.near": -17.5, "mech.hullHit1.near": -13.7,
    "mech.hullHit2.near": -8.3, "mech.land0.near": -12.1, "mech.land1.near": -13.6,
    "mech.land2.near": -12.1, "mech.land3.near": -13.5, "mech.land4.near": -11.8, "mech.mechCollapse.near": -7.1,
    "mech.mechPunch.near": -8.3, "mech.mechRocket.near": -8.7, "mech.mechSwing.near": -8.5,
    "mech.mechSword.near": -8, "mech.pieceMetal.near": -5.2, "mech.pieceStone.near": -7.1, "mech.pieceWood.near": -7.7,
    "mech.step0.near": -14.1, "mech.step1.near": -14.1, "mech.step2.near": -13.8, "mech.step3.near": -14,
    "mech.step4.near": -14.7, "mechTargeted": -14, "megaboom": -5, "pickup": -20, "pin": -18.4, "ping": -17,
    "pingCancel": -20.4, "pingEnemy": -17, "pingPlace": -14.9, "pingReply": -21.8, "plasma": -12.8, "plasmaHit": -13.1,
    "radio": -11.6, "reload": -19.7, "revived": -15.1, "smoke.hiss": -11.5, "smoke.pop": -13.2, "sniperShot": -9.1, "step": -20, "step.metal": -19, "step.rubble": -19, "step.wood": -19.5,
    "thud": -17.9, "tick": -22.2, "vent": -12.1, "w.babble": -15.3, "zombie.brute.step": -19, "zombie.claw": -17.2, "zombie.drag": -19,
    "zombie.lurker.step": -30, "zombie.rotter.step": -25, "zombie.runner.step": -23.9, "wallPing": -13, "w.roar": -5.2, "win": -13.8,
}
