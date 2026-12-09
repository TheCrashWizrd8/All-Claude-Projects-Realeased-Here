import Foundation
import IOKit
import IOKit.usb
import IOUSBHost

/// READ-ONLY look at the Focusrite USB interface. Never sends a command, never writes, never takes the interface from macOS's audio driver.
public enum UsbInspector {
    public struct Report {
        public var found = false
        public var summary = ""
        public var lines: [String] = []
    }

    private static func prop(_ e: io_registry_entry_t, _ k: String) -> Any? { IORegistryEntryCreateCFProperty(e, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
    private static func className(_ e: io_registry_entry_t) -> String { var n = [CChar](repeating: 0, count: 128); IOObjectGetClass(e, &n); return String(cString: n) }
    private static func children(_ e: io_registry_entry_t) -> [io_registry_entry_t] {
        var it: io_iterator_t = 0; var out: [io_registry_entry_t] = []
        guard IORegistryEntryGetChildIterator(e, kIOServicePlane, &it) == KERN_SUCCESS else { return [] }
        while case let c = IOIteratorNext(it), c != 0 { out.append(c) }
        IOObjectRelease(it); return out
    }
    private static func hex(_ v: Int?) -> String { v.map { String(format: "0x%04X", $0) } ?? "?" }
    private static func classLabel(_ c: Int) -> String {
        switch c { case 1: return "Audio"; case 3: return "HID"; case 8: return "Mass storage"; case 255: return "Vendor-specific"; default: return "class \(c)" }
    }

    public static func focusrite(tryOpen: Bool) -> Report {
        var r = Report()
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iter) == KERN_SUCCESS else {
            r.summary = "Could not read the USB list."; return r
        }
        while case let dev = IOIteratorNext(iter), dev != 0 {
            defer { IOObjectRelease(dev) }
            guard prop(dev, "idVendor") as? Int == 0x1235 else { continue }
            r.found = true
            let name = prop(dev, "USB Product Name") as? String ?? "Focusrite device"
            r.summary = "\(name), firmware \(hex(prop(dev, "bcdDevice") as? Int))"
            r.lines.append("\(name)")
            r.lines.append("  vendor \(hex(prop(dev, "idVendor") as? Int))  product \(hex(prop(dev, "idProduct") as? Int))  firmware \(hex(prop(dev, "bcdDevice") as? Int))  serial \(prop(dev, "USB Serial Number") as? String ?? "?")")
            for iface in children(dev).flatMap({ [$0] + children($0) }) where className(iface) == "IOUSBHostInterface" {
                let cls = prop(iface, "bInterfaceClass") as? Int ?? -1
                let owners = children(iface).map(className)
                r.lines.append("  interface \(prop(iface, "bInterfaceNumber") as? Int ?? -1): \(classLabel(cls))  driver: \(owners.isEmpty ? "none" : owners.joined(separator: ", "))")
                if tryOpen && cls == 255 {
                    do {
                        let h = try IOUSBHostInterface(__ioService: iface, options: [], queue: nil, interestHandler: nil)   // a normal open: seizes nothing
                        r.lines.append("    can be opened by this app: yes"); h.destroy()
                    } catch { r.lines.append("    can be opened by this app: no (\(error.localizedDescription))") }
                }
            }
        }
        IOObjectRelease(iter)
        if !r.found { r.summary = "No Focusrite interface found on USB. Check the cable and that it is switched on." }
        return r
    }
}

/// "Can the app hear ProPresenter?" – starts the direct capture for a few seconds and reports what arrived.
public enum CaptureTest {
    public struct Result { public let ok: Bool; public let text: String }
    final class Peak { var value: Float = 0 }

    /// Blocking (a few seconds): call it off the main thread.
    public static func run(clockDeviceUID: String, seconds: Double = 4) -> Result {
        guard #available(macOS 14.2, *) else { return Result(ok: false, text: "Direct capture needs macOS 14.2 or later.") }
        let peak = Peak()
        let src = ProcessTapSource(match: "propresenter") { p, n in
            var m: Float = 0
            for i in 0..<(n * 2) { m = max(m, abs(p[i])) }
            peak.value = max(peak.value, m)
        }
        do { try src.start(clockDeviceUID: clockDeviceUID) } catch { return Result(ok: false, text: error.localizedDescription) }
        defer { src.stop() }
        Thread.sleep(forTimeInterval: seconds)
        if src.callbacks == 0 {
            return Result(ok: false, text: "Connected, but no audio arrived. macOS may be waiting for permission: System Settings → Privacy & Security → Screen & System Audio Recording → allow Song Leveler.")
        }
        if peak.value == 0 {
            return Result(ok: false, text: "Connected, but it's silent. Play a song in ProPresenter and test again. (\(src.layoutDescription))")
        }
        let db = 20 * log10(Double(peak.value))
        return Result(ok: true, text: String(format: "Hearing ProPresenter. Loudest peak %.1f dBFS.", db))
    }
}
