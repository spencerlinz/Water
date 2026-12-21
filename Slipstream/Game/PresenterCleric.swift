import Foundation
import simd

extension Mech {
    /// Where each piece of the shield goes out in the bubble, round the dome over `centre`: eight in a low ring and four
    /// higher, turning slowly about it; each piece's front turned outward.
    static func shardOut(_ i: Int, centre: float3, time: Float) -> float4x4 {
        let low = i < 8
        let n = low ? 8 : 4
        let j = low ? i : i - 8
        let spin = time * (low ? 0.22 : -0.3)
        let around = Float(j) / Float(n) * 2 * .pi + spin + (low ? 0 : .pi / 4)
        let rise: Float = low ? 0.32 : 0.92
        let out = float3(cos(around) * cos(rise), sin(rise), sin(around) * cos(rise))
        let at = centre + out * (Mech.bubbleRadius * 0.97)
        return Mech.frame(at: at, back: -out, up: float3(0, 1, 0))
    }
}

extension Presenter {
    /// GABRIEL (`MechCleric.swift`): its parts as posed, its spear in its hand or flying, stuck or coming back with a
    /// trail of light; its shield at its side or raised, or broken into the bubble: its twelve pieces out round a dome
    /// of light over it, a pulse out across the ground each second.
    func addCleric(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size
        let flying = m.spearFlying
        let spearFrame = flying.map { Mech.frame(at: $0.at, back: -$0.tip, up: float3(0, 1, 0)) } ?? p.spear
        // Each piece of the shield: in it, or out round the bubble (its light red to the cleric's enemies, as it goes out).
        let out = m.bubbleOut
        let enemy = (bubbleSide ?? game.player.squad) != m.squad
        func shardFrame(_ i: Int, centre c: float3) -> float4x4 {
            guard out > 0 else { return p.shield }
            let inShield = p.shield * float4x4(translation: c * k)
            return Mech.blend(inShield, Mech.shardOut(i, centre: m.shownPos, time: f.time), out) * float4x4(translation: -c * k)
        }
        if let look = clericLook {
            addPiece(look, m, "pelvis", p.pelvis, put)
            addPiece(look, m, "torso", p.torso, put)
            for i in 0..<2 {
                addPiece(look, m, "thigh", p.thigh[i], side: i, put)
                addPiece(look, m, "shin", p.shin[i], side: i, put)
                addPiece(look, m, "foot", p.foot[i], side: i, put)
            }
            // The upper arms turned about their own length so that each pauldron is on the outside of its shoulder: across
            // as the torso is, carried round with the arm as it swings out from hanging.
            let torsoRight = normalize(p.torso.transformDir(float3(1, 0, 0))), torsoUp = normalize(p.torso.transformDir(float3(0, 1, 0)))
            func outward(_ arm: float4x4) -> float4x4 {
                let y = normalize(arm.transformDir(float3(0, 1, 0)))
                let up = dot(y, torsoUp)
                let w = simd_clamp((up + 0.8) / 0.5, 0, 1)
                let swung = w > 0 ? simd_quatf(from: torsoUp, to: y).act(torsoRight) : torsoRight
                var x = torsoRight + (swung - torsoRight) * w
                x -= y * dot(x, y)
                guard length(x) > 0.05 else { return arm }
                x = normalize(x)
                return float4x4(columns: (float4(x, 0), float4(y, 0), float4(cross(x, y), 0), arm.columns.3))
            }
            addPiece(look, m, "upper_arm_r", outward(p.armR), put)
            addPiece(look, m, "upper_arm_l", outward(p.armL), side: 1, put)
            addPiece(look, m, "forearm_r", p.fore[0], put)
            addGabrielCab(look, m, p, eye: f.eye, put)
            addPiece(look, m, "forearm_l", p.fore[1], side: 1, put)
            addPiece(look, m, "tabard", p.tabard, put)
            addPiece(look, m, "cape", p.cape, put)
            addPiece(look, m, "spear", spearFrame, put)
            for i in 0..<Mech.shards {
                let name = String(format: "shard%02d", i)
                guard let shard = look.parts[name] else { continue }
                let first = f.items.count
                addPiece(look, m, name, shardFrame(i, centre: shard.points["centre"] ?? .zero), put)
                if enemy && out > 0 { for j in first..<f.items.count { f.items[j].redGlow = out } }
            }
            addMarksCleric(f, m, p, look, put: put, right: right, up: up)
        } else {
            // The parts not made yet: blocks the size of them.
            func block(_ frame: float4x4, _ centre: float3, _ size: float3) {
                put(unitCube, frame * float4x4(translation: centre * k) * float4x4(scale: size * k) * float4x4(translation: float3(0, 0, -0.5)))
            }
            block(p.pelvis, float3(0, 0.1, 0.3), float3(1.3, 0.6, 0.6))
            block(p.torso, float3(0, 1.1, 0.4), float3(2.1, 2.0, 0.8))
            block(p.torso, float3(0, 2.4, 0.15), float3(0.6, 0.7, 0.6))
            for i in 0..<2 {
                block(p.thigh[i], float3(0, -0.83, 0.25), float3(0.6, 1.66, 0.5))
                block(p.shin[i], float3(0, -0.86, 0.25), float3(0.5, 1.73, 0.5))
                block(p.foot[i], float3(0, -0.2, -0.3), float3(0.6, 0.3, 1.2))
                block(i == 0 ? p.armR : p.armL, float3(0, -0.6, 0.25), float3(0.5, 1.4, 0.5))
                block(p.fore[i], float3(0, -0.65, 0.2), float3(0.4, 1.3, 0.4))
            }
            block(spearFrame, float3(0, 0, (Mech.spearButt - Mech.spearTip) / 2),
                  float3(0.12, 0.12, Mech.spearTip + Mech.spearButt))
            block(p.tabard, float3(0, -1.2, 0.05), float3(0.9, 2.4, 0.06))
            block(p.cape, float3(0, -2.2, 0.05), float3(2.6, 4.4, 0.06))
            // The shield as twelve blocks, three across and four down.
            let lo = float3(-1.8, -4.4, -0.72), hi = float3(1.8, 1.8, -0.3)
            for i in 0..<Mech.shards {
                let cx = lo.x + (Float(i % 3) + 0.5) * (hi.x - lo.x) / 3
                let cy = hi.y - (Float(i / 3) + 0.5) * (hi.y - lo.y) / 4
                let c = float3(cx, cy, (lo.z + hi.z) / 2)
                block(shardFrame(i, centre: c), c + float3(0, 0, 0.15), float3((hi.x - lo.x) / 3 - 0.05, (hi.y - lo.y) / 4 - 0.05, 0.3))
            }
        }
        // The spear flying, out or back: light along it and a streak behind.
        if let fl = flying, m.spear.phase == .out || m.spear.phase == .back {
            let along = fl.tip
            let lead = m.spear.phase == .out ? fl.at + along * (Mech.spearTip * k) : fl.at - along * (Mech.spearButt * k)
            let travel = m.spear.phase == .out ? along : -along
            let flicker = 0.85 + 0.15 * sin(f.time * 60)
            // Wider and longer with each of its marks; on the tide, the sea's blue.
            let more = Float(Swift.max(m.mark(.cannon), 1) - 1)
            let trail = m.mark(.cannon) == Mech.tideMark ? float4(0.15, 1.7, 3.6, 0) : float4(0.6, 1.4, 4, 0)
            addBeamQuad(f, from: lead - travel * (22 + 7 * more), to: lead, width: 0.35 * (1 + 0.45 * more), color: trail * flicker)
            addBeamQuad(f, from: lead - travel * (9 + 3 * more), to: lead, width: 0.12 * (1 + 0.3 * more), color: float4(3, 5, 9, 0) * flicker)
            let gem = fl.at + along * (Mech.spearGem * k)
            addFlash(to: &f.particles, at: gem, size: 1.6, right: right, up: up, color: float4(1, 2.2, 6, 0) * flicker)
            f.lights.append(DynamicLight(position: gem, radius: 20, color: float3(2, 4.5, 11)))
        } else if let fl = flying {
            // Stuck: its gem glowing where it stands.
            let gem = fl.at + fl.tip * (Mech.spearGem * k)
            addFlash(to: &f.particles, at: gem, size: 0.9, right: right, up: up, color: float4(0.8, 1.8, 5, 0) * (0.8 + 0.2 * sin(f.time * 4)))
            f.lights.append(DynamicLight(position: gem, radius: 9, color: float3(1.5, 3, 8)))
        }
        if out > 0 { addBubble(f, m, out: out, enemy: enemy, right: right, up: up) }
    }

    /// The bubble: a dome of faint light over the cleric (blue to its squad, red to its enemies), lines of it running
    /// round and up between its pieces, motes on it, and a ring of light going out across the ground with each second's
    /// pulse, and a glow up over each of the squad it heals as the ring reaches them (the cleric itself first). The more
    /// it has taken of what's fired into it, the fainter it is; near breaking, it flickers.
    private func addBubble(_ f: RenderFrame, _ m: Mech, out: Float, enemy: Bool, right: float3, up: float3) {
        // Its blue, or that turned red.
        func hue(_ c: float3) -> float3 { enemy ? float3(c.z, c.y * 0.3, c.x * 0.6) : c }
        func hue(_ c: float4) -> float4 { float4(hue(float3(c.x, c.y, c.z)), c.w) }
        let c = m.shownPos
        let R = Mech.bubbleRadius * (0.35 + 0.65 * out)
        let hp = m.bubbleT > 0 ? saturate(m.bubbleHP / m.bubbleHold) : 1
        let worn = (0.45 + 0.55 * hp) * (hp < 0.25 ? 0.55 + 0.45 * abs(sin(f.time * 23)) : 1)
        let fade = out * (m.bubbleT > 0 ? Swift.min(1, m.bubbleT / 0.6) : 0.6) * worn
        let shimmer = 0.85 + 0.15 * sin(f.time * 3)
        let mark = m.mark(.bubble)
        // Brighter with each of its marks; on the tide, the sea's blue.
        let base = mark == Mech.tideMark ? float4(0.1, 0.85, 1.7, 0) : float4(0.25, 0.65, 1.6, 0) * (1 + 0.2 * Float(Swift.max(mark, 1) - 1))
        let line = hue(base) * fade * shimmer
        func at(_ around: Float, _ rise: Float) -> float3 { c + float3(cos(around) * cos(rise), sin(rise), sin(around) * cos(rise)) * R }
        let spin = f.time * 0.22
        // Rings round it, low to high.
        for rise: Float in [0.02, 0.32, 0.62, 0.92, 1.22] {
            let n = 32
            for j in 0..<n {
                let a0 = Float(j) / Float(n) * 2 * .pi + spin, a1 = Float(j + 1) / Float(n) * 2 * .pi + spin
                addBeamQuad(f, from: at(a0, rise), to: at(a1, rise), width: rise < 0.1 ? 0.22 : 0.1, color: rise < 0.1 ? line * 2 : line)
            }
        }
        // Up over it, from each low piece to the top.
        for j in 0..<8 {
            let a = Float(j) / 8 * 2 * .pi + spin
            var prev = at(a, 0)
            for s in 1...8 {
                let q = at(a, Float(s) / 8 * (.pi / 2 - 0.01))
                addBeamQuad(f, from: prev, to: q, width: 0.1, color: line)
                prev = q
            }
        }
        addBubbleMarks(f, mark: mark, centre: c, radius: R, line: line)
        // Motes drifting over its face.
        for j in 0..<40 {
            let h = Float(j) * 12.9898
            let a = (h.truncatingRemainder(dividingBy: 6.283)) + f.time * (0.05 + 0.02 * Float(j % 5))
            let r = 0.1 + (h * 0.37).truncatingRemainder(dividingBy: 1.35)
            let tw = 0.5 + 0.5 * sin(f.time * (1.5 + Float(j % 7) * 0.4) + h)
            addFlash(to: &f.particles, at: at(a, r), size: 0.35, right: right, up: up, color: hue(float4(0.6, 1.4, 3.5, 0)) * fade * tw)
        }
        // Where something has struck it, as a hex wall struck (`addHexWalls`): a ring of light spreading over it from the
        // spot, its honeycomb lit round there for a moment, and a flash.
        for ping in m.bubblePings {
            let age = game.time - ping.born
            guard age >= 0, age < Mech.bubblePingTime else { continue }
            let n = ping.dir
            let t1 = normalize(cross(abs(n.y) < 0.95 ? float3(0, 1, 0) : float3(1, 0, 0), n)), t2 = cross(n, t1)
            /// So many metres over it from the spot, round at `a`; a little proud of it.
            func on(_ a: Float, _ reach: Float) -> float3 {
                let th = reach / R
                return c + (n * cos(th) + (t1 * cos(a) + t2 * sin(a)) * sin(th)) * (R + 0.05)
            }
            let left = 1 - age / Mech.bubblePingTime
            let k = left * left
            let ring = hue(float3(0.55, 1.5, 3)) * k
            let radius = 0.6 + age * Mech.bubblePingSpeed
            let inner = Swift.max(0, radius - 0.8)
            let sides = 40
            for j in 0..<sides {
                let a0 = Float(j) / Float(sides) * 2 * .pi, a1 = Float(j + 1) / Float(sides) * 2 * .pi
                func pv(_ q: float3, _ b: Float) -> ParticleVertex {
                    ParticleVertex(px: q.x, py: q.y, pz: q.z, u: 0.5, v: 0.5, mode: 3, r: ring.x * b, g: ring.y * b, b: ring.z * b, a: 0)
                }
                let v0 = pv(on(a0, inner), 0.25), v1 = pv(on(a0, radius), 1), v2 = pv(on(a1, radius), 1), v3 = pv(on(a1, inner), 0.25)
                f.particles.append(contentsOf: [v0, v1, v2, v0, v2, v3])
            }
            // The honeycomb, laid on in metres from the spot, out to the ring and fading toward it.
            let comb = hue(float3(0.3, 0.9, 1.9)) * (left * k)
            let reach = Swift.min(radius, 8.5)
            let sectors = 20, bands = 4
            func cv(_ j: Int, _ b: Int) -> ParticleVertex {
                let a = Float(j) / Float(sectors) * 2 * .pi, s = reach * Float(b) / Float(bands)
                let q = on(a, s), lit = 1 - Float(b) / Float(bands)
                return ParticleVertex(px: q.x, py: q.y, pz: q.z, u: s * cos(a), v: s * sin(a), mode: 4, r: comb.x * lit, g: comb.y * lit, b: comb.z * lit, a: 0)
            }
            for j in 0..<sectors {
                for b in 0..<bands {
                    let v0 = cv(j, b), v1 = cv(j, b + 1), v2 = cv(j + 1, b + 1), v3 = cv(j + 1, b)
                    f.particles.append(contentsOf: [v0, v1, v2, v0, v2, v3])
                }
            }
            if age < 0.15 {
                addFlash(to: &f.particles, at: c + n * (R + 0.1), size: 2.2, right: right, up: up, color: hue(float4(1.2, 2.8, 6, 0)) * (1 - age / 0.15))
                f.lights.append(DynamicLight(position: c + n * (R + 0.6), radius: 12, color: hue(float3(0.9, 2.4, 5))))
            }
        }
        // Each second's pulse: a ring of light out over the ground from its feet to the edge.
        if m.bubbleT > 0 {
            let t = 1 - (m.bubbleT - m.bubbleT.rounded(.down))
            let pr = Mech.bubbleRadius * saturate(t * 1.4)
            let n = 40
            for j in 0..<n {
                let a0 = Float(j) / Float(n) * 2 * .pi, a1 = Float(j + 1) / Float(n) * 2 * .pi
                let p0 = c + float3(cos(a0) * pr, 0.4, sin(a0) * pr), p1 = c + float3(cos(a1) * pr, 0.4, sin(a1) * pr)
                addBeamQuad(f, from: p0, to: p1, width: 0.3, color: hue(float4(0.5, 1.3, 3.2, 0)) * (1 - saturate(t * 1.4)) * fade)
            }
            // The heal, as the ring reaches each of the squad in it: a ring of light round them rising from their feet to
            // over their head, and a light on them (not a glow in them: their own body would hide it).
            func healGlow(feet q: float3, radius r: Float, height h: Float) {
                // From when the ring reaches them, up at once and fading over half a second.
                let dq = q - c
                let since = t - length(float2(dq.x, dq.z)) / (Mech.bubbleRadius * 1.4)
                let k = saturate(since / 0.04) * (1 - saturate(since / 0.5)) * out
                guard k > 0.01 else { return }
                let lift = saturate(since / 0.45)
                let y = h * (0.05 + 1.05 * lift * (2 - lift))
                let col = hue(float4(1.1, 2.4, 4.5, 0)) * k
                let n = 24
                for j in 0..<n {
                    let a0 = Float(j) / Float(n) * 2 * .pi, a1 = Float(j + 1) / Float(n) * 2 * .pi
                    addBeamQuad(f, from: q + float3(cos(a0) * r, y, sin(a0) * r), to: q + float3(cos(a1) * r, y, sin(a1) * r),
                                width: Swift.max(0.08, r * 0.09), color: col)
                    addBeamQuad(f, from: q + float3(cos(a0) * r, y * 0.6, sin(a0) * r), to: q + float3(cos(a1) * r, y * 0.6, sin(a1) * r),
                                width: Swift.max(0.05, r * 0.05), color: col * 0.5)
                }
                addFlash(to: &f.particles, at: q + float3(0, y + r * 0.3, 0), size: r * 0.6, right: right, up: up, color: col)
                f.lights.append(DynamicLight(position: q + float3(0, h * 0.5, 0), radius: Swift.max(4, h * 1.5), color: hue(float3(1.2, 2.6, 5)) * k))
            }
            for o in game.mechs where o.squad == m.squad && o.landed && !o.wrecked && o.health > 0
                && length(o.shownPos - c) < Mech.bubbleRadius {
                healGlow(feet: o.shownPos, radius: o.spec.radius * 1.6, height: o.spec.height)
            }
            for v in game.soldiers where v.alive && v.squad == m.squad && v.mechID == nil && !v.kit.aboard && !v.kit.downed
                && length(v.chest - c) < Mech.bubbleRadius {
                healGlow(feet: v.pos, radius: 0.65, height: v.height)
            }
        }
        f.lights.append(DynamicLight(position: c + float3(0, R * 0.5, 0), radius: R * 1.6, color: hue(float3(0.8, 1.8, 4.5)) * fade))
    }
}
