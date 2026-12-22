import Foundation
import Metal
import ImageIO
import simd

/// The light inside buildings, and what their rooms are finished with, as the shaders read them
/// (Shaders/Gfx/Interiors.msl).
///
/// Each floor of each building is a grid of cells about a metre across. For each, once, when the map is loaded: how much
/// of the light outside comes in to it by the windows and doors of each wall (seen past the dividing wall, through its
/// doorways), how much comes back off the floor and walls round it, and how much its ceiling lamps give it. The shaders
/// multiply those by the sky and the sun of the moment, so one set does for every weather. Floors laid out alike share
/// theirs.
final class InteriorField {
    /// Off to see the city as it was (the tools' before pictures).
    static var off = ProcessInfo.processInfo.environment["SLIPSTREAM_OLD_ROOMS"] != nil

    let interiors: Interiors
    private let squares: MTLBuffer, buildings: MTLBuffer, floors: MTLBuffer, cells: MTLBuffer
    private let colour: MTLTexture, relief: MTLTexture
    private let across: Int
    private let half: Float
    private static let square: Float = 4
    /// Buildings with parts down, as last told to the shaders.
    private var ruined: [Int: Float] = [:]
    private var byCorner: [SIMD2<Int32>: Int] = [:]

    init?(device: MTLDevice, city: CityModel) {
        guard !InteriorField.off, let all = city.interiors, !all.buildings.isEmpty, all.buildings.count < 65_000 else { return nil }
        let t0 = Date()
        interiors = all
        half = city.half
        let list = all.buildings
        // Where each floor's cells go. Floors with the same windows and lamps share them.
        struct Job { var building: Int, floor: Int, first: Int, na: Int, nb: Int, well: Bool }
        var jobs: [Job] = [], gpuFloors: [RoomFloor] = [], gpuBuildings: [RoomBuilding] = []
        var count = 0
        for (k, b) in list.enumerated() {
            let side = Swift.max(1, (b.length * b.depth / 2400).squareRoot())
            let na = Swift.max(1, Int((b.length / side).rounded()))
            var nb = Swift.max(1, Int((b.depth / side).rounded()))
            if b.divider != nil { nb = Swift.max(2, (nb + 1) / 2 * 2) }
            let firstFloor = gpuFloors.count
            var made: [SIMD4<Int32>: Int] = [:]
            for (f, fl) in b.floors.enumerated() {
                let well = f == b.storeys - 1 && b.flights == b.storeys
                let like = SIMD4<Int32>((f == 0 ? 1 : 0) + (well ? 2 : 0) + (f < b.windowFloors ? 4 : 0), Int32(fl.lampsA), Int32(fl.lampsB), 0)
                let at: Int
                if let m = made[like] { at = m } else {
                    at = count
                    made[like] = at
                    jobs.append(Job(building: k, floor: f, first: at, na: na, nb: nb, well: well))
                    count += na * nb
                }
                let on = UInt32((fl.day.0 ? 1 : 0) | (fl.day.1 ? 2 : 0) | (fl.night.0 ? 4 : 0) | (fl.night.1 ? 8 : 0))
                gpuFloors.append(RoomFloor(cells: UInt32(at), grid: UInt32(na) | UInt32(nb) << 16,
                                           lamps: UInt32(fl.lampsA) | UInt32(fl.lampsB) << 8 | on << 16, kind: fl.kind.rawValue))
            }
            let st = b.stairs
            gpuBuildings.append(RoomBuilding(
                inner: float4(b.x0, b.z0, b.x1, b.z1), height: float4(b.base, b.fh, b.base + Float(b.storeys) * b.fh, Float(b.storeys)),
                window: float4(b.style.sp, b.style.ww, b.style.sill, b.style.head),
                divider: b.divider.map { float4($0.b, $0.start, $0.end, 1) } ?? .zero,
                stairs: st.map { float4($0.a0, $0.a1, $0.b0, $0.b1) } ?? float4(1, -1, 1, -1),
                flight: float4(b.flightStart, b.tread, b.rise, b.stairAtB1 ? 1 : 0), doors: b.doors,
                rows: float4(b.style.ww > 0 ? Float(b.rows.x) : -1, b.style.ww > 0 ? Float(b.rows.y) : -1, 0, Float(b.windowFloors)),
                info: SIMD4<UInt32>(UInt32(firstFloor), b.seed, b.alongX ? 1 : 0, UInt32(b.flights))))
            byCorner[SIMD2(Int32((b.x0 * 8).rounded()), Int32((b.z0 * 8).rounded()))] = k
        }
        // Which buildings stand over each square of the map.
        let n = Int((city.half * 2 / InteriorField.square).rounded(.up))
        across = n
        var sq = [RoomSquare](repeating: RoomSquare(a: 0, b: 0, c: 0, d: 0), count: n * n)
        for (k, b) in list.enumerated() {
            func at(_ v: Float) -> Int { Swift.min(Swift.max(Int((v + city.half) / InteriorField.square), 0), n - 1) }
            for z in at(b.z0 - 0.4)...at(b.z1 + 0.4) {
                for x in at(b.x0 - 0.4)...at(b.x1 + 0.4) {
                    let i = z * n + x, id = UInt16(k + 1)
                    if sq[i].a == 0 { sq[i].a = id } else if sq[i].b == 0 { sq[i].b = id } else if sq[i].c == 0 { sq[i].c = id } else if sq[i].d == 0 { sq[i].d = id }
                }
            }
        }
        guard let bs = device.makeBuffer(bytes: sq, length: sq.count * MemoryLayout<RoomSquare>.stride, options: .storageModeShared),
              let bb = device.makeBuffer(bytes: gpuBuildings, length: gpuBuildings.count * MemoryLayout<RoomBuilding>.stride, options: .storageModeShared),
              let bf = device.makeBuffer(bytes: gpuFloors, length: gpuFloors.count * MemoryLayout<RoomFloor>.stride, options: .storageModeShared),
              let bc = device.makeBuffer(length: count * MemoryLayout<RoomCell>.stride, options: .storageModeShared) else { return nil }
        squares = bs
        buildings = bb
        floors = bf
        cells = bc
        let out = bc.contents().bindMemory(to: RoomCell.self, capacity: count)
        let t1 = Date()
        DispatchQueue.concurrentPerform(iterations: (jobs.count + 31) / 32) { part in
            for j in jobs[(part * 32)..<Swift.min(part * 32 + 32, jobs.count)] {
                InteriorField.bake(list[j.building], floor: j.floor, well: j.well, na: j.na, nb: j.nb, into: out + j.first)
            }
        }
        let t2 = Date()
        guard let pics = RoomPictures.load(device: device) else { return nil }
        colour = pics.colour
        relief = pics.relief
        let bytes = [bs, bb, bf, bc].reduce(0) { $0 + $1.length } + colour.allocatedSize + relief.allocatedSize
        print(String(format: "interiors: %d buildings, %d floors, %d cells; laid out %.2fs, light %.2fs, finishes %.2fs, %d MB",
                     list.count, gpuFloors.count, count, t1.timeIntervalSince(t0), t2.timeIntervalSince(t1), Date().timeIntervalSince(t2), bytes >> 20))
    }

    /// Puts it where every shader finds it.
    func apply(to u: inout FrameUniforms) {
        u.rooms = float4(Float(across), 1 / InteriorField.square, -half, 0)
        u.roomSquares = squares.gpuAddress
        u.roomBuildings = buildings.gpuAddress
        u.roomFloors = floors.gpuAddress
        u.roomCells = cells.gpuAddress
        u.roomColour = unsafeBitCast(colour.gpuResourceID, to: UInt64.self)
        u.roomRelief = unsafeBitCast(relief.gpuResourceID, to: UInt64.self)
    }

    /// Every encoder given those uniforms needs this too (what they point to has to be there).
    func use(_ enc: MTLRenderCommandEncoder) {
        enc.useResources([squares, buildings, floors, cells, colour, relief], usage: .read, stages: [.vertex, .fragment])
    }

    /// Buildings with parts down let the daylight in: how much of each has gone.
    func sync(fallen: [Int32: CityDamage.FallenBuilding], structure: CityStructure?) {
        guard let s = structure else { return }
        var now: [Int: Float] = [:]
        for (b, f) in fallen where !f.parts.isEmpty {
            let sb = s.buildings[Int(b)]
            let key = SIMD2(Int32(((sb.x0 + CityBuilder.wall) * 8).rounded()), Int32(((sb.z0 + CityBuilder.wall) * 8).rounded()))
            guard let k = byCorner[key] else { continue }
            now[k] = Swift.min(1, 3 * Float(f.parts.count) / Float(Swift.max(sb.parts.count, 1)))
        }
        guard now != ruined else { return }
        let p = buildings.contents().bindMemory(to: RoomBuilding.self, capacity: interiors.buildings.count)
        for k in ruined.keys where now[k] == nil { p[k].rows.z = 0 }
        for (k, v) in now { p[k].rows.z = v }
        ruined = now
    }

    // MARK: the light

    private static func bake(_ b: InteriorBuilding, floor f: Int, well: Bool, na: Int, nb: Int, into out: UnsafeMutablePointer<RoomCell>) {
        let n = na * nb
        let L = b.length, D = b.depth
        let da = L / Float(na), db = D / Float(nb)
        let H = b.fh - 0.3
        // Openings, by wall: how far along it in the local frame, and their size. The walls: b0, b1, a0, a1.
        var opens: [[(at: Float, area: Float)]] = [[], [], [], []]
        let st = b.style
        for side in 0..<4 {   // north, south, west, east
            let xWall = side < 2
            let mid = xWall ? (b.x0 + b.x1) * 0.5 : (b.z0 + b.z1) * 0.5
            let origin = xWall ? b.x0 : b.z0
            let door = f == 0 && b.doors[side] > -1e5 ? b.doors[side] : nil
            // Which local wall it is.
            let local = b.alongX ? side : (side + 2) % 4
            let k = Int(xWall ? b.rows.x : b.rows.y)
            if st.ww > 0, f < b.windowFloors, k >= 0 {
                for i in -k...k {
                    let x = mid + Float(i) * st.sp
                    if let d = door, abs(x - d) < st.sp * 0.5 { continue }
                    opens[local].append((x - origin, st.ww * (st.head - st.sill)))
                }
            }
            if let d = door { opens[local].append((d - origin, 1.6 * Swift.min(2.5, b.fh - 0.4))) }
        }
        let div = b.divider
        let bm = (div?.b ?? 0) - b.b0, ds = (div?.start ?? 0) - b.a0, de = (div?.end ?? 0) - b.a0
        let ways: (Float, Float) = div.map { ($0.doorways[0] - b.a0, $0.doorways[1] - b.a0) } ?? (0, 0)
        let wayShare = 2.2 / H
        /// How much gets from (a0, b0) to (a1, b1) past the dividing wall.
        @inline(__always) func seen(_ a0: Float, _ b0: Float, _ a1: Float, _ b1: Float) -> Float {
            if div == nil || (b0 < bm) == (b1 < bm) { return 1 }
            let a = a0 + (a1 - a0) * (bm - b0) / (b1 - b0)
            if a < ds || a > de { return 1 }
            return abs(a - ways.0) < 0.75 || abs(a - ways.1) < 0.75 ? wayShare : 0
        }
        var walls = [Float](repeating: 0, count: n * 4)
        var bounce = [Float](repeating: 0, count: n), source = [Float](repeating: 0, count: n)
        for j in 0..<nb {
            let pb = (Float(j) + 0.5) * db
            for i in 0..<na {
                let pa = (Float(i) + 0.5) * da
                let c = j * na + i
                var sum: Float = 0
                for w in 0..<4 {
                    var e: Float = 0
                    let onB = w < 2
                    let d = w == 0 ? pb : (w == 1 ? D - pb : (w == 2 ? pa : L - pa))
                    let along = onB ? pa : pb
                    for o in opens[w] {
                        let x = o.at - along
                        let r2 = d * d + x * x
                        if r2 > 1600 { continue }
                        var v = o.area * d / r2.squareRoot() / (.pi * r2 + o.area)
                        if div != nil { v *= onB ? seen(o.at, w == 0 ? 0 : D, pa, pb) : seen(w == 2 ? 0 : L, o.at, pa, pb) }
                        e += v
                    }
                    walls[c * 4 + w] = e
                    sum += e
                }
                source[c] = 0.75 * Swift.min(sum, 1)
            }
        }
        // What comes back off the floor, the ceiling and the walls: spread over a few metres, and by the doorways only
        // from one side of the dividing wall to the other.
        bounce = source
        let lose = da * db / (3.6 * 3.6)
        let mj = nb / 2
        let blocked: [Bool] = (0..<na).map { i in
            guard div != nil else { return false }
            let a = (Float(i) + 0.5) * da
            return a > ds && a < de && abs(a - ways.0) > 0.75 && abs(a - ways.1) > 0.75
        }
        let wa = db / da, wb = da / db
        for sweep in 0..<14 {
            let up = sweep % 2 == 0
            for jj in 0..<nb {
                let j = up ? jj : nb - 1 - jj
                for ii in 0..<na {
                    let i = up ? ii : na - 1 - ii
                    let c = j * na + i
                    var s = source[c] * lose, k = lose
                    if i > 0 { s += bounce[c - 1] * wa; k += wa }
                    if i < na - 1 { s += bounce[c + 1] * wa; k += wa }
                    if j > 0, !(j == mj && blocked[i]) { s += bounce[c - na] * wb; k += wb }
                    if j < nb - 1, !(j == mj - 1 && blocked[i]) { s += bounce[c + na] * wb; k += wb }
                    bounce[c] = s / k
                }
            }
        }
        // The lamps, a metre off the floor: 1 under an endless ceiling of them.
        let fl = b.floors[f]
        let pa = L / Float(fl.lampsA), pb = D / Float(fl.lampsB)
        let h = Swift.max(H - 1, 1.2), h2 = h * h
        var lamps = [Float](repeating: 0, count: n * 2)
        let reach = 4 * h
        for lj in 0..<fl.lampsB {
            let y = (Float(lj) + 0.5) * pb
            let halfOf = div != nil && y > bm ? 1 : 0
            for li in 0..<fl.lampsA where !b.lampDead(li, lj) {
                let x = (Float(li) + 0.5) * pa
                // (Not over the stairwell.)
                if let s = b.stairs, x > s.a0 - b.a0, x < s.a1 - b.a0, y > s.b0 - b.b0, y < s.b1 - b.b0 { continue }
                let i0 = Swift.max(0, Int((x - reach) / da)), i1 = Swift.min(na - 1, Int((x + reach) / da))
                let j0 = Swift.max(0, Int((y - reach) / db)), j1 = Swift.min(nb - 1, Int((y + reach) / db))
                if i0 > i1 || j0 > j1 { continue }
                for j in j0...j1 {
                    let cb = (Float(j) + 0.5) * db
                    for i in i0...i1 {
                        let ca = (Float(i) + 0.5) * da
                        let r2 = h2 + (ca - x) * (ca - x) + (cb - y) * (cb - y)
                        lamps[(j * na + i) * 2 + halfOf] += h2 / (r2 * r2) * pa * pb / .pi * seen(x, y, ca, cb)
                    }
                }
            }
        }
        // The sky down the hole the stairs come out on the roof by.
        var sky = [Float](repeating: 0, count: n)
        if well, let s = b.stairs {
            let laneB = (b.flights - 1) % 2 == 0 ? (b.stairAtB1 ? s.b1 - 0.6 : s.b0 + 0.6) : (b.stairAtB1 ? s.b1 - 1.8 : s.b0 + 1.8)
            let run = Float(b.steps) * b.tread, area = run * 1.2 / 3
            for c in 0..<n {
                let ca = (Float(c % na) + 0.5) * da, cb = (Float(c / na) + 0.5) * db
                for k in 0..<3 {
                    let x = b.flightStart - b.a0 + run * (Float(k) + 0.5) / 3 - ca, y = laneB - b.b0 - cb
                    let r2 = x * x + y * y + 2.2
                    sky[c] += area * 2.2 / r2 / (.pi * r2 + area)
                }
            }
        }
        @inline(__always) func pack(_ v: Float) -> UInt8 { UInt8(Swift.min(Swift.max(v, 0), 1).squareRoot() * 255 + 0.5) }
        for c in 0..<n {
            let w = (walls[c * 4], walls[c * 4 + 1], walls[c * 4 + 2], walls[c * 4 + 3])
            // Back to north, south, west, east.
            let q = b.alongX ? w : (w.2, w.3, w.0, w.1)
            out[c] = RoomCell(north: pack(q.0), south: pack(q.1), west: pack(q.2), east: pack(q.3), bounce: pack(bounce[c]),
                              lampsA: pack(lamps[c * 2] * 0.5), lampsB: pack(lamps[c * 2 + 1] * 0.5), well: pack(sky[c]))
        }
    }
}

/// The finishes of rooms (Assets/textures/rooms, drawn by Tools/gfx/interior_textures.py): sixteen, in the order of the
/// `ROOM_` layers of Interiors.msl, colour in one array and slope and roughness in another. Packed four to one (BC7) as
/// they are loaded.
enum RoomPictures {
    static let names = ["00_oakfloor", "01_planks", "02_carpet", "03_ceiling", "04_paint", "05_terrazzo", "06_stone", "07_vinyl",
                        "08_tile", "09_veneer", "10_wallpaper", "11_block", "12_deck", "13_rug", "14_slab", "15_bead"]
    static let size = 1024

    static func load(device: MTLDevice) -> (colour: MTLTexture, relief: MTLTexture)? {
        let dir = AssetPath.root.appendingPathComponent("textures/rooms")
        func array(_ f: MTLPixelFormat) -> MTLTexture? {
            let d = MTLTextureDescriptor()
            d.textureType = .type2DArray
            d.pixelFormat = f
            d.width = size
            d.height = size
            d.arrayLength = names.count
            d.mipmapLevelCount = 9   // down to 4 x 4, one block
            d.usage = .shaderRead
            d.storageMode = .shared
            return device.makeTexture(descriptor: d)
        }
        guard let colour = array(.bc7_rgbaUnorm_srgb), let relief = array(.bc7_rgbaUnorm) else { return nil }
        DispatchQueue.concurrentPerform(iterations: names.count * 2) { k in
            let isColour = k % 2 == 0
            let url = dir.appendingPathComponent(names[k / 2] + (isColour ? "_diff.jpg" : "_nor.jpg"))
            guard var px = pixels(url) else {
                print("room finish missing: \(url.lastPathComponent)")
                return
            }
            var w = size
            for level in 0..<9 {
                let blocks = pack(px, w)
                blocks.withUnsafeBytes {
                    (isColour ? colour : relief).replace(region: MTLRegionMake2D(0, 0, w, w), mipmapLevel: level, slice: k / 2,
                                                         withBytes: $0.baseAddress!, bytesPerRow: w / 4 * 16, bytesPerImage: 0)
                }
                if w > 4 { px = halved(px, w, squared: isColour) }
                w /= 2
            }
        }
        return (colour, relief)
    }

    private static func pixels(_ url: URL) -> [UInt8]? {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), let im = CGImageSourceCreateImageAtIndex(s, 0, nil),
              let space = im.colorSpace else { return nil }
        var px = [UInt8](repeating: 255, count: size * size * 4)
        let ok = px.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: space,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.draw(im, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        return ok ? px : nil
    }

    /// Half the size: colours averaged as light (near enough), slopes as they are.
    private static func halved(_ px: [UInt8], _ w: Int, squared: Bool) -> [UInt8] {
        let h = w / 2
        var out = [UInt8](repeating: 255, count: h * h * 4)
        px.withUnsafeBufferPointer { p in
            out.withUnsafeMutableBufferPointer { o in
                for y in 0..<h {
                    for x in 0..<h {
                        let i = (y * 2 * w + x * 2) * 4
                        for c in 0..<3 {
                            let a = Float(p[i + c]), b = Float(p[i + 4 + c]), d = Float(p[i + w * 4 + c]), e = Float(p[i + w * 4 + 4 + c])
                            let v = squared ? ((a * a + b * b + d * d + e * e) * 0.25).squareRoot() : (a + b + d + e) * 0.25
                            o[(y * h + x) * 4 + c] = UInt8(v + 0.5)
                        }
                    }
                }
            }
        }
        return out
    }

    /// BC7, all in its mode 6: a line through each 4 x 4 block's colours and sixteen steps along it.
    private static func pack(_ px: [UInt8], _ w: Int) -> [UInt64] {
        let n = w / 4
        var out = [UInt64](repeating: 0, count: n * n * 2)
        px.withUnsafeBufferPointer { p in
            out.withUnsafeMutableBufferPointer { o in
                withUnsafeTemporaryAllocation(of: SIMD3<Float>.self, capacity: 16) { c in
                    for by in 0..<n {
                        for bx in 0..<n {
                            var mean = SIMD3<Float>.zero
                            for k in 0..<16 {
                                let i = ((by * 4 + k / 4) * w + bx * 4 + k % 4) * 4
                                c[k] = SIMD3(Float(p[i]), Float(p[i + 1]), Float(p[i + 2]))
                                mean += c[k]
                            }
                            mean /= 16
                            var xx: Float = 0, xy: Float = 0, xz: Float = 0, yy: Float = 0, yz: Float = 0, zz: Float = 0
                            for k in 0..<16 {
                                let d = c[k] - mean
                                xx += d.x * d.x; xy += d.x * d.y; xz += d.x * d.z; yy += d.y * d.y; yz += d.y * d.z; zz += d.z * d.z
                            }
                            var axis = SIMD3<Float>(1, 1.02, 0.98)
                            if xx > yy, xx > zz { axis = SIMD3(xx, xy, xz) } else if yy > zz { axis = SIMD3(xy, yy, yz) } else if zz > 0 { axis = SIMD3(xz, yz, zz) }
                            for _ in 0..<4 {
                                axis = SIMD3(xx * axis.x + xy * axis.y + xz * axis.z, xy * axis.x + yy * axis.y + yz * axis.z,
                                             xz * axis.x + yz * axis.y + zz * axis.z)
                                let m = Swift.max(abs(axis.x), abs(axis.y), abs(axis.z))
                                if m < 1e-6 { axis = SIMD3(1, 1, 1); break }
                                axis /= m
                            }
                            axis /= simd_length(axis)
                            var lo: Float = 0, hi: Float = 0
                            for k in 0..<16 {
                                let t = simd_dot(c[k] - mean, axis)
                                lo = Swift.min(lo, t)
                                hi = Swift.max(hi, t)
                            }
                            func quant(_ v: SIMD3<Float>) -> (SIMD3<Int32>, Int32) {
                                var best = (SIMD3<Int32>.zero, Int32(0)), err = Float.greatestFiniteMagnitude
                                for bit in 0..<2 {
                                    let q = simd_clamp(((v - Float(bit)) * 0.5).rounded(.toNearestOrAwayFromZero), SIMD3(repeating: 0), SIMD3(repeating: 127))
                                    let e = simd_length_squared(q * 2 + Float(bit) - v)
                                    if e < err { err = e; best = (SIMD3<Int32>(q), Int32(bit)) }
                                }
                                return best
                            }
                            var (e0, p0) = quant(mean + axis * lo), (e1, p1) = quant(mean + axis * hi)
                            let f0 = SIMD3<Float>(e0) * 2 + Float(p0), f1 = SIMD3<Float>(e1) * 2 + Float(p1)
                            let d = f1 - f0, dd = Swift.max(simd_length_squared(d), 1e-6)
                            var idx: UInt64 = 0
                            for k in 0..<16 {
                                let t = Swift.min(Swift.max(simd_dot(c[k] - f0, d) / dd, 0), 1)
                                idx |= UInt64(t * 15 + 0.5) << UInt64(k * 4)
                            }
                            if idx & 8 != 0 {
                                idx = ~idx
                                swap(&e0, &e1)
                                swap(&p0, &p1)
                            }
                            var a: UInt64 = 1 << 6
                            a |= UInt64(e0.x) << 7 | UInt64(e1.x) << 14 | UInt64(e0.y) << 21 | UInt64(e1.y) << 28
                            a |= UInt64(e0.z) << 35 | UInt64(e1.z) << 42 | UInt64(127) << 49 | UInt64(127) << 56
                            a |= UInt64(p0) << 63
                            // The second half: the other end's last bit, then the steps, the first one's top bit left out.
                            let steps = (idx & 7) | (idx >> 4) << 3
                            o[(by * n + bx) * 2] = a
                            o[(by * n + bx) * 2 + 1] = UInt64(p1) | steps << 1
                        }
                    }
                }
            }
        }
        return out
    }
}
