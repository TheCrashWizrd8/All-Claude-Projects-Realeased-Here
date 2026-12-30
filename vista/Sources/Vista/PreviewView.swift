import AppKit
import MetalKit
import SwiftUI
import VistaRender

/// Shows the latest rendered frame. Draws on its own at up to 30 fps; costs one tiny GPU pass.
final class FrameView: MTKView, MTKViewDelegate {
    private let latest: Locked<Frame?>
    private let pipeline: MTLRenderPipelineState
    private let commandQueue: MTLCommandQueue?

    init(renderer: Renderer, latest: Locked<Frame?>) {
        self.latest = latest
        pipeline = renderer.blitPipeline
        commandQueue = renderer.device.makeCommandQueue()
        super.init(frame: .zero, device: renderer.device)
        colorPixelFormat = Renderer.pixelFormat
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        preferredFramesPerSecond = 30
        framebufferOnly = true
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        delegate = self
    }
    required init(coder: NSCoder) { fatalError("not used") }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let rpd = currentRenderPassDescriptor, let drawable = currentDrawable,
              let cb = commandQueue?.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }
        if let tex = latest.get?.texture {
            enc.setRenderPipelineState(pipeline)
            enc.setFragmentTexture(tex, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        enc.endEncoding()
        cb.present(drawable)
        cb.commit()
    }
}

struct PreviewView: NSViewRepresentable {
    @EnvironmentObject var engine: Engine
    func makeNSView(context: Context) -> NSView {
        guard let r = engine.renderer else {
            let t = NSTextField(labelWithString: engine.renderError ?? "No graphics device")
            t.textColor = .systemRed
            return t
        }
        return FrameView(renderer: r, latest: engine.latest)
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// A borderless window that fills one display with the output (a projector, TV or capture card).
@MainActor
final class OutputWindow {
    static let shared = OutputWindow()
    private var window: NSWindow?
    private(set) var screenName: String?

    var isShowing: Bool { window != nil }

    static var screens: [NSScreen] { NSScreen.screens }

    func show(on screen: NSScreen, engine: Engine) {
        hide()
        guard let r = engine.renderer else { return }
        let w = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: screen)
        w.level = .normal
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        w.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
        w.contentView = FrameView(renderer: r, latest: engine.latest)
        w.setFrame(screen.frame, display: true)
        w.orderFrontRegardless()
        window = w
        screenName = screen.localizedName
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
        screenName = nil
    }
}
