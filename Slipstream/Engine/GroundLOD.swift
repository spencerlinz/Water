import Foundation
import Metal
import simd

/// The ground as it is drawn, not only as it is.
///
/// The ground is a quadtree of patches (`WorldStream.selectNodes`): 2 m squares close by, 4 m from about 150 m, 8 m from
/// about 300 m, 16 m from about 600 m, each patch reading the height map at its own spacing and cutting each square
/// corner to corner. Anything standing on the ground (trees and their impostors, shrubs, rocks, props) is placed on the
/// exact ground, so far off it would float over the coarser ground drawn there, or sink into it. Each frame the size of
/// patch drawn over every 64 m square goes into a small texture; the instance shaders read it and move each thing by
/// the difference between the ground drawn under its foot and the exact ground there (`groundShift` in Shaders.msl).
/// The shadow passes use the same patches, so shadows move with it.
struct GroundLODGPU {
    var origin: SIMD2<Float>   // world x, z of height texel (0, 0) and of the patches' lattice
    var heightCell: Float      // metres between height texels: the finest squares
    var finest: Float          // size of the finest patch (64 m)
    var count: Float           // finest patches per side (the texture's size)
    var enabled: Float
    var pad0: Float = 0
    var pad1: Float = 0
}

extension CityModel {
    /// The ground's height drawn with squares `cell` metres across (a multiple of the height map's spacing), cut corner
    /// to corner as the terrain's patches cut them. With `cell == heightCell` it is the exact ground, as the collision
    /// has it.
    func drawnHeight(_ x: Float, _ z: Float, cell: Float) -> Float {
        let step = Swift.max(1, Int((cell / heightCell).rounded()))
        let tx = (x - heightOrigin.x) / cell, tz = (z - heightOrigin.y) / cell
        let fx = tx.rounded(.down), fz = tz.rounded(.down)
        let f = float2(tx - fx, tz - fz)
        let i = Int(fx) * step, j = Int(fz) * step
        func h(_ a: Int, _ b: Int) -> Float {
            let ia = Swift.min(Swift.max(a, 0), heightSize - 1), ib = Swift.min(Swift.max(b, 0), heightSize - 1)
            return heights[ib * heightSize + ia]
        }
        let a = h(i, j), b = h(i + step, j), c = h(i, j + step), d = h(i + step, j + step)
        return f.x > f.y ? a + (b - a) * f.x + (d - b) * f.y : a + (c - a) * f.y + (d - c) * f.x
    }

    /// The exact ground (the finest squares).
    @inline(__always) func groundAt(_ x: Float, _ z: Float) -> Float { drawnHeight(x, z, cell: heightCell) }

    /// The lowest ground within `radius` of a point (the point and a ring of eight round it).
    func lowestGround(_ x: Float, _ z: Float, radius: Float) -> Float {
        var lo = groundAt(x, z)
        guard radius > 0 else { return lo }
        for k in 0..<8 {
            let a = Float(k) * .pi / 4
            lo = Swift.min(lo, groundAt(x + cos(a) * radius, z + sin(a) * radius))
        }
        return lo
    }
}

/// The patch sizes drawn this frame, by 64 m square, for the shaders (three textures, one per frame in flight).
final class GroundLODMap {
    let count: Int
    let origin: float2
    let finest: Float
    let heightCell: Float
    private var textures: [MTLTexture] = []
    private var sizes: [Float]
    private var frame = 0
    private(set) var current: MTLTexture?

    init?(device: MTLDevice, count: Int, origin: float2, finest: Float, heightCell: Float) {
        self.count = count
        self.origin = origin
        self.finest = finest
        self.heightCell = heightCell
        sizes = [Float](repeating: 0, count: count * count)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: count, height: count, mipmapped: false)
        d.usage = .shaderRead
        d.storageMode = .shared
        for _ in 0..<3 {
            guard let t = device.makeTexture(descriptor: d) else { return nil }
            textures.append(t)
        }
    }

    var uniforms: GroundLODGPU {
        GroundLODGPU(origin: origin, heightCell: heightCell, finest: finest, count: Float(count), enabled: GroundLODMap.enabled ? 1 : 0)
    }

    /// For comparing with how it was: SLIPSTREAM_GROUND_LOD=0 leaves everything on the exact ground.
    static let enabled = ProcessInfo.processInfo.environment["SLIPSTREAM_GROUND_LOD"] != "0"

    /// Records the patches drawn this frame.
    func update(_ nodes: [TerrainNode]) {
        for i in sizes.indices { sizes[i] = 0 }
        for n in nodes {
            let i0 = Int(((n.ox - origin.x) / finest).rounded()), j0 = Int(((n.oz - origin.y) / finest).rounded())
            let span = Swift.max(1, Int((n.size / finest).rounded()))
            for j in Swift.max(0, j0)..<Swift.min(count, j0 + span) {
                for i in Swift.max(0, i0)..<Swift.min(count, i0 + span) { sizes[j * count + i] = n.size }
            }
        }
        frame += 1
        let t = textures[frame % textures.count]
        sizes.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, count, count), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: count * 4) }
        current = t
    }

    /// The size of patch drawn over a point this frame (the finest where none is).
    func patchSize(_ x: Float, _ z: Float) -> Float {
        let i = Int(((x - origin.x) / finest).rounded(.down)), j = Int(((z - origin.y) / finest).rounded(.down))
        guard i >= 0, j >= 0, i < count, j < count else { return finest }
        let s = sizes[j * count + i]
        return s > finest ? s : finest
    }

    /// How far the ground drawn under a point is above the exact ground there (as the shaders work it out).
    func shift(_ city: CityModel, _ x: Float, _ z: Float) -> Float {
        let cell = patchSize(x, z) / 32
        guard cell > heightCell + 1e-3 else { return 0 }
        return city.drawnHeight(x, z, cell: cell) - city.groundAt(x, z)
    }
}
