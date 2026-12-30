import CNDI
import Foundation
import VistaCore
import VistaRender

// Renders every preset with Metal and checks the pictures look sane. `swift run VistaRenderCheck out/`
// Also times 1080p frames and checks a crossfade and blackout. Exit code 1 on any failure.
let outDir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "render-out")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
var failures = 0
func fail(_ s: String) { failures += 1; print("FAIL \(s)") }

let renderer: Renderer
do { renderer = try Renderer(width: 1920, height: 1080) } catch {
    print("FAIL \(error.localizedDescription)")
    exit(1)
}
print("Metal device: \(renderer.device.name)")

func plan(_ p: Preset, time: Float = 12, opacity: Float = 1) -> FramePlan {
    FramePlan(layers: [RenderLayer(engine: p.engine, params: p.params, opacity: opacity, time: time, seed: 17)], master: 1, audio: [:])
}

for (i, p) in BuiltInPresets.all.enumerated() {
    guard let f = renderer.renderNow(plan(p)) else { fail("\(p.name): no frame"); continue }
    let st = FrameImage.stats(f)
    if !st.lit { fail("\(p.name) is black") }
    if st.mean > 0.97 { fail("\(p.name) is blown out (\(st.mean))") }
    if let img = FrameImage.cgImage(f, scale: 2), let png = FrameImage.encode(img) {
        try? png.write(to: outDir.appendingPathComponent(String(format: "%02d-%@.png", i + 1, p.id)))
    }
    print("  " + p.name.padding(toLength: 26, withPad: " ", startingAt: 0) + String(format: " mean %.2f", st.mean))
    f.release()
}

// Crossfade and blackout.
let a = BuiltInPresets.named("forest-summer")!, b = BuiltInPresets.named("lake-summer")!
var x = plan(a)
x.layers.append(RenderLayer(engine: b.engine, params: b.params, opacity: 0.5, time: 12, seed: 53))
if let f = renderer.renderNow(x) {
    if !FrameImage.stats(f).lit { fail("crossfade is black") }
    if let img = FrameImage.cgImage(f, scale: 2), let png = FrameImage.encode(img) { try? png.write(to: outDir.appendingPathComponent("crossfade.png")) }
    f.release()
} else { fail("crossfade: no frame") }
var dark = plan(a); dark.master = 0
if let f = renderer.renderNow(dark) {
    if FrameImage.stats(f).lit { fail("blackout isn't black") }
    f.release()
}

// Speed: 1080p frames, two layers (worst case: a crossfade).
let start = Date()
let n = 60
for i in 0..<n {
    var p = plan(a, time: Float(i) / 30)
    p.layers.append(RenderLayer(engine: b.engine, params: b.params, opacity: 0.5, time: Float(i) / 30, seed: 53))
    renderer.renderNow(p)?.release()
}
let ms = Date().timeIntervalSince(start) / Double(n) * 1000
print(String(format: "Crossfade frame at 1080p: %.1f ms on %@ (an M4 is several times faster than CI)", ms, renderer.device.name))

// NDI end to end (CI passes --ndi <libndi.dylib>): send real frames and receive them with a local NDI receiver,
// the same loopback path ProPresenter uses on the iMac.
if let i = CommandLine.arguments.firstIndex(of: "--ndi"), i + 1 < CommandLine.arguments.count {
    let path = CommandLine.arguments[i + 1]
    print("NDI loopback (\(path))")
    var err = [CChar](repeating: 0, count: 512)
    let loaded: Int32 = path.withCString { cp in
        var arr: [UnsafePointer<CChar>?] = [cp]
        return arr.withUnsafeMutableBufferPointer { vista_ndi_load($0.baseAddress!, 1, &err, Int32(err.count)) }
    }
    if loaded != 1 {
        fail("NDI didn't load: \(String(cString: err))")
    } else {
        print("  NDI version: \(String(cString: vista_ndi_version())); frame struct \(vista_ndi_frame_struct_size()) bytes")
        if let sender = vista_ndi_create_sender("Vista Check"), let f = renderer.renderNow(plan(a)) {
            var w: Int32 = 0, h: Int32 = 0, mean: Int32 = 0
            var found = [CChar](repeating: 0, count: 256)
            let r = vista_ndi_loopback_test(sender, "Vista Check", f.bytes.assumingMemoryBound(to: UInt8.self), Int32(f.width), Int32(f.height),
                                            Int32(f.bytesPerRow), 20_000, &w, &h, &mean, &found, Int32(found.count))
            let expected = Int(FrameImage.stats(f).mean * 255)
            print("  result \(r): found “\(String(cString: found))”, received \(w)x\(h), mean \(mean) (sent ≈ \(expected))")
            switch r {
            case 2:
                if w != 1920 || h != 1080 { fail("NDI frame arrived at \(w)x\(h), expected 1920x1080") }
                if abs(Int(mean) - expected) > 25 { fail("NDI picture doesn't match what was sent (mean \(mean) vs \(expected))") }
            case 1: fail("NDI source found but no video arrived")
            case 0: fail("A local NDI receiver couldn't find the Vista source (mDNS on this machine?)")
            default: fail("NDI receiver test error \(r)")
            }
            f.release()
            vista_ndi_destroy_sender(sender)
        } else { fail("Couldn't create an NDI sender") }
    }
}

print(failures == 0 ? "Render checks passed." : "\(failures) render checks FAILED.")
exit(failures == 0 ? 0 : 1)
