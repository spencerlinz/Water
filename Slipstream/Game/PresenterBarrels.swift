import Foundation
import Metal
import simd

// The barrels as drawn (`Barrels.swift`): each where it is now, slid, turned and tipped, and a dented one as its own
// copy of its model, cut as finely as what bullets meet (`BarrelShape.refine`) and pushed in where it was struck, its
// light bent into the dents.

extension Presenter {
    /// A barrel model cut fine, once each: its corners three to a triangle, the triangles in its parts' order, and
    /// those parts.
    private static var fineBarrels: [String: (verts: [Vertex], indices: MTLBuffer, submeshes: [Submesh])] = [:]

    /// The barrels still standing, where they are now and as dented.
    func addBarrels(_ f: RenderFrame) {
        guard !game.map.barrelItems.isEmpty else { return }
        if game.barrels.isEmpty {
            f.items.append(contentsOf: game.map.barrelItems.values)
            return
        }
        // A city's are all over it: only those near enough to see (from where the camera was last frame).
        let far: Float? = game.map.city != nil ? 220 : nil
        for b in game.barrels where !b.blown {
            if let far, length_squared((b.box.min + b.box.max) * 0.5 - f.eye) > far * far { continue }
            guard var item = game.map.barrelItems[b.prop] else { continue }
            if b.offset != .zero || b.turn != 0 || b.tilt != 0 { item.matrix = game.barrelPlacement(b) }
            if b.dents.isEmpty {
                dentedBarrels[b.prop] = nil
            } else if let model = dentedBarrel(b, base: item.model) {
                item.model = model
            }
            f.items.append(item)
        }
    }

    /// Barrel `b`'s own dented copy of its model, made again whenever it is dented again.
    private func dentedBarrel(_ b: MapBarrel, base: Model) -> Model? {
        if let d = dentedBarrels[b.prop], d.serial == b.dentSerial, d.count == b.dents.count { return d.model }
        guard let fine = fineBarrel(base) else { return nil }
        var verts = fine.verts
        for k in verts.indices {
            let p = float3(verts[k].px, verts[k].py, verts[k].pz)
            let n = float3(verts[k].nx, verts[k].ny, verts[k].nz)
            let q = BarrelShape.dented(p, b.dents)
            let m = BarrelShape.dentedNormal(p, n, b.dents)
            verts[k].px = q.x
            verts[k].py = q.y
            verts[k].pz = q.z
            verts[k].nx = m.x
            verts[k].ny = m.y
            verts[k].nz = m.z
        }
        // A new buffer each time: the last may still be in a frame being drawn.
        guard let vb = renderer.device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<Vertex>.stride, options: .storageModeShared) else { return nil }
        vb.label = base.name + " dented"
        let model = Model(name: base.name + " dented", vertexBuffer: vb, indexBuffer: fine.indices, submeshes: fine.submeshes, bounds: base.bounds)
        dentedBarrels[b.prop] = (model, b.dentSerial, b.dents.count)
        return model
    }

    /// The model cut so no edge is longer than `BarrelShape.meshEdge`, the same cut as what bullets meet.
    private func fineBarrel(_ m: Model) -> (verts: [Vertex], indices: MTLBuffer, submeshes: [Submesh])? {
        if let f = Presenter.fineBarrels[m.name] { return f }
        let count = m.vertexBuffer.length / MemoryLayout<Vertex>.stride
        let source = m.vertexBuffer.contents().bindMemory(to: Vertex.self, capacity: count)
        let indexCount = m.indexBuffer.length / 4
        let index = m.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: indexCount)
        func mid(_ a: Vertex, _ b: Vertex) -> Vertex {
            var n = float3(a.nx + b.nx, a.ny + b.ny, a.nz + b.nz)
            let l = length(n)
            n = l > 1e-6 ? n / l : float3(a.nx, a.ny, a.nz)
            return Vertex(px: (a.px + b.px) * 0.5, py: (a.py + b.py) * 0.5, pz: (a.pz + b.pz) * 0.5, nx: n.x, ny: n.y, nz: n.z,
                          u: (a.u + b.u) * 0.5, v: (a.v + b.v) * 0.5, lr: (a.lr + b.lr) * 0.5, lg: (a.lg + b.lg) * 0.5,
                          lb: (a.lb + b.lb) * 0.5, ao: (a.ao + b.ao) * 0.5)
        }
        var verts: [Vertex] = []
        var subs: [Submesh] = []
        for sub in m.submeshes {
            var tris: [(Vertex, Vertex, Vertex)] = []
            var k = sub.indexStart
            while k + 2 < sub.indexStart + sub.indexCount && k + 2 < indexCount {
                let a = Int(index[k]), b = Int(index[k + 1]), c = Int(index[k + 2])
                if a < count && b < count && c < count { tris.append((source[a], source[b], source[c])) }
                k += 3
            }
            let fine = BarrelShape.refine(tris, position: { float3($0.px, $0.py, $0.pz) }, mid: mid, maxEdge: BarrelShape.meshEdge)
            subs.append(Submesh(indexStart: verts.count, indexCount: fine.count * 3, material: sub.material))
            for t in fine { verts += [t.0, t.1, t.2] }
        }
        guard !verts.isEmpty else { return nil }
        let indices = (0..<UInt32(verts.count)).map { $0 }
        guard let ib = renderer.device.makeBuffer(bytes: indices, length: indices.count * 4, options: .storageModeShared) else { return nil }
        let f = (verts, ib, subs)
        Presenter.fineBarrels[m.name] = f
        return f
    }
}
