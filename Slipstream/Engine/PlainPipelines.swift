import Foundation
import Metal
import ObjectiveC

/// The lit pipelines made a second time for graphics steps 0 to 2, with everything only the top two steps do left out of
/// their shaders: merely being in there costs a shader registers, and those steps time, whether it is ever run or not.
///
/// Made in the background the first time one of those steps is drawn. Until they are ready, and wherever one can't be made,
/// the full pipelines are used, which draw the same picture.
final class PlainPipelines {
    private let device: MTLDevice
    private let source: String
    private let work = DispatchQueue(label: "plain pipelines", qos: .userInitiated)
    private let lock = NSLock()
    private var started = false
    private var waiting: [Twin] = []
    private var library: MTLLibrary?

    /// The renderer's own (the last one made, if there are several: their shaders are the same).
    private(set) static var shared: PlainPipelines?
    /// Whether what is being drawn just now is a scene at one of those steps. (Set and read where frames are encoded.)
    static var on = false

    /// Hangs from the full pipeline, and goes when that does.
    fileprivate final class Twin {
        let descriptor: MTLRenderPipelineDescriptor
        private let lock = NSLock()
        private var made: MTLRenderPipelineState?
        var pipeline: MTLRenderPipelineState? {
            get { lock.lock(); defer { lock.unlock() }; return made }
            set { lock.lock(); made = newValue; lock.unlock() }
        }
        init(_ d: MTLRenderPipelineDescriptor) { descriptor = d }
    }
    fileprivate static var key: UInt8 = 0

    /// `source`: the whole of the shaders, as the full pipelines are compiled from it.
    init(device: MTLDevice, source: String) {
        self.device = device
        self.source = source
        PlainPipelines.shared = self
    }

    /// The shaders as they are for a step below 3.
    static func plain(_ source: String) -> String {
        var s = source
        for f in ["frame.gfx.x", "(frame).gfx.x"] {
            s = s.replacingOccurrences(of: f + " > 2.5", with: "false").replacingOccurrences(of: f + " > 3.5", with: "false")
                .replacingOccurrences(of: f + " < 2.5", with: "true")
        }
        return s
    }

    fileprivate func add(_ twin: Twin) {
        lock.lock()
        waiting.append(twin)
        let go = started
        lock.unlock()
        if go { work.async { self.make() } }
    }

    /// Before a scene is drawn at `step`.
    func begin(step: Int) {
        PlainPipelines.on = step < 3
        guard step < 3 else { return }
        lock.lock()
        let first = !started
        started = true
        lock.unlock()
        if first { work.async { self.make() } }
    }

    /// Makes them now and waits for them (for measuring).
    func finish() {
        begin(step: 0)
        PlainPipelines.on = false
        work.sync {}
    }

    private func make() {
        if library == nil {
            do { library = try device.makeLibrary(source: PlainPipelines.plain(source), options: nil) } catch {
                print("plain shaders failed: \(error)")
                return
            }
        }
        lock.lock()
        let twins = waiting
        waiting = []
        lock.unlock()
        for t in twins {
            guard let name = t.descriptor.fragmentFunction?.name, let f = library?.makeFunction(name: name) else { continue }
            t.descriptor.fragmentFunction = f
            t.pipeline = try? device.makeRenderPipelineState(descriptor: t.descriptor)
        }
    }
}

extension MTLDevice {
    /// A pipeline for something the world's light falls on, which gets a plain twin for the lower steps.
    func makeLitPipeline(_ d: MTLRenderPipelineDescriptor) throws -> MTLRenderPipelineState {
        let p = try makeRenderPipelineState(descriptor: d)
        if d.fragmentFunction != nil, d.colorAttachments[0].pixelFormat == .rgba16Float, let plain = PlainPipelines.shared,
           let copy = d.copy() as? MTLRenderPipelineDescriptor {
            let twin = PlainPipelines.Twin(copy)
            objc_setAssociatedObject(p, &PlainPipelines.key, twin, .OBJC_ASSOCIATION_RETAIN)
            plain.add(twin)
        }
        return p
    }
}

extension MTLRenderCommandEncoder {
    /// `setRenderPipelineState`, or its plain twin's where that will do.
    func setLitPipeline(_ p: MTLRenderPipelineState) {
        guard PlainPipelines.on, let twin = objc_getAssociatedObject(p, &PlainPipelines.key) as? PlainPipelines.Twin, let q = twin.pipeline else {
            setRenderPipelineState(p)
            return
        }
        setRenderPipelineState(q)
    }
}
