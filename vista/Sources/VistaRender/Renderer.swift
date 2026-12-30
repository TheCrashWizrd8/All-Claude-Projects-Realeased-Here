import Foundation
import Metal
import VistaCore

/// One finished frame: the picture on the GPU (for previews) and the same pixels in memory (for NDI).
/// Pixels are BGRA, 8 bits each, top row first, `bytesPerRow` apart. Call `release()` when done with the bytes.
public final class Frame: @unchecked Sendable {
    public let texture: MTLTexture
    public let buffer: MTLBuffer
    public let width: Int, height: Int, bytesPerRow: Int
    public let number: Int
    private let onRelease: () -> Void
    private var released = false
    private let lock = NSLock()

    init(texture: MTLTexture, buffer: MTLBuffer, width: Int, height: Int, number: Int, onRelease: @escaping () -> Void) {
        self.texture = texture; self.buffer = buffer; self.width = width; self.height = height
        self.bytesPerRow = width * 4; self.number = number; self.onRelease = onRelease
    }
    public var bytes: UnsafeRawPointer { UnsafeRawPointer(buffer.contents()) }
    /// Frees the slot for a later frame. Safe to call more than once.
    public func release() {
        lock.lock(); defer { lock.unlock() }
        if !released { released = true; onRelease() }
    }
}

public struct RendererError: LocalizedError {
    public let message: String
    public init(_ m: String) { message = m }
    public var errorDescription: String? { message }
}

/// Draws FramePlans with Metal at a fixed size.
public final class Renderer: @unchecked Sendable {
    public let device: MTLDevice
    public let width: Int, height: Int
    public static let pixelFormat = MTLPixelFormat.bgra8Unorm
    public static let slots = 3

    private let queue: MTLCommandQueue
    private let scenePipeline: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    public let blitPipeline: MTLRenderPipelineState
    private var layerTextures: [MTLTexture] = []
    private var outputs: [MTLTexture] = []
    private var readbacks: [MTLBuffer] = []
    private var slot = 0
    private var frameNumber = 0
    private let free = DispatchSemaphore(value: Renderer.slots)

    public init(width: Int = 1920, height: Int = 1080, device: MTLDevice? = nil) throws {
        guard let dev = device ?? MTLCreateSystemDefaultDevice() else { throw RendererError("This Mac has no Metal graphics device.") }
        guard let q = dev.makeCommandQueue() else { throw RendererError("Could not create a Metal command queue.") }
        self.device = dev; self.queue = q; self.width = width; self.height = height

        let library: MTLLibrary
        do { library = try dev.makeLibrary(source: ShaderSource.metal, options: nil) }
        catch { throw RendererError("The scene shaders didn't compile: \(error.localizedDescription)") }
        func pipeline(_ fragment: String) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "vista_vertex")
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.colorAttachments[0].pixelFormat = Renderer.pixelFormat
            return try dev.makeRenderPipelineState(descriptor: d)
        }
        scenePipeline = try pipeline("vista_scene")
        compositePipeline = try pipeline("vista_composite")
        blitPipeline = try pipeline("vista_blit")

        func texture() throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.pixelFormat, width: width, height: height, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            guard let t = dev.makeTexture(descriptor: d) else { throw RendererError("Out of graphics memory.") }
            return t
        }
        layerTextures = [try texture(), try texture()]
        for _ in 0..<Renderer.slots {
            outputs.append(try texture())
            guard let b = dev.makeBuffer(length: width * height * 4, options: .storageModeShared) else { throw RendererError("Out of memory.") }
            readbacks.append(b)
        }
    }

    /// Uniforms in the order the shader's `Uniforms` struct expects.
    static func uniforms(_ l: RenderLayer, width: Int, height: Int, master: Float) -> [Float] {
        var u = l.params.values
        if u.count < ShaderSource.paramCount { u += [Float](repeating: 0, count: ShaderSource.paramCount - u.count) }
        u = Array(u.prefix(ShaderSource.paramCount))
        u += [l.time, l.seed, Float(width) / Float(height), Float(l.engine.rawValue), l.opacity, master, Float(width), Float(height)]
        return u
    }

    /// Renders a frame. `done` runs on a Metal thread once the pixels are ready; the frame's slot stays reserved until
    /// `release()`. If every slot is still busy (a slow NDI receiver), this frame is dropped and `done` gets nil.
    public func render(_ plan: FramePlan, done: @escaping (Frame?) -> Void) {
        guard free.wait(timeout: .now()) == .success else { done(nil); return }
        let s = slot; slot = (slot + 1) % Renderer.slots
        frameNumber += 1
        let number = frameNumber
        guard let cb = queue.makeCommandBuffer() else { free.signal(); done(nil); return }

        let layers = plan.layers.isEmpty ? [] : Array(plan.layers.prefix(2))
        for (i, l) in layers.enumerated() {
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = layerTextures[i]
            rp.colorAttachments[0].loadAction = .dontCare
            rp.colorAttachments[0].storeAction = .store
            guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { continue }
            enc.setRenderPipelineState(scenePipeline)
            var u = Self.uniforms(l, width: width, height: height, master: plan.master)
            enc.setFragmentBytes(&u, length: u.count * MemoryLayout<Float>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = outputs[s]
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        rp.colorAttachments[0].storeAction = .store
        if !layers.isEmpty, let enc = cb.makeRenderCommandEncoder(descriptor: rp) {
            enc.setRenderPipelineState(compositePipeline)
            enc.setFragmentTexture(layerTextures[0], index: 0)
            enc.setFragmentTexture(layerTextures[layers.count > 1 ? 1 : 0], index: 1)
            var mix = SIMD4<Float>(layers.count > 1 ? layers[1].opacity : 0, plan.master, 0, 0)
            enc.setFragmentBytes(&mix, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        } else if let enc = cb.makeRenderCommandEncoder(descriptor: rp) {
            enc.endEncoding()                                // nothing to draw: black
        }

        if let blit = cb.makeBlitCommandEncoder() {
            blit.copy(from: outputs[s], sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                      sourceSize: MTLSize(width: width, height: height, depth: 1),
                      to: readbacks[s], destinationOffset: 0, destinationBytesPerRow: width * 4, destinationBytesPerImage: width * height * 4)
            blit.endEncoding()
        }
        let frame = Frame(texture: outputs[s], buffer: readbacks[s], width: width, height: height, number: number) { [free] in free.signal() }
        cb.addCompletedHandler { cb in
            if cb.status == .error { frame.release(); done(nil) } else { done(frame) }
        }
        cb.commit()
    }

    /// Renders and waits. For checks and thumbnails.
    public func renderNow(_ plan: FramePlan) -> Frame? {
        let sem = DispatchSemaphore(value: 0)
        var out: Frame?
        render(plan) { f in out = f; sem.signal() }
        sem.wait()
        return out
    }
}
