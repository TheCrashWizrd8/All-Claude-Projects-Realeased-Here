import Foundation
import IOKit
import IOKit.usb
import IOUSBHost

// UsbProbe: READ-ONLY look at a USB audio interface (Test 2 of the Focusrite spike).
//   UsbProbe                      lists Focusrite devices (vendor 0x1235) and who owns each interface
//   UsbProbe --all                lists every USB device
//   UsbProbe --open               also tries to OPEN the vendor-specific interface, WITHOUT seizing it, then closes it
// It never sends a vendor command, never writes, and never seizes an interface from macOS's audio driver.

setvbuf(stdout, nil, _IOLBF, 0)
let args = Array(CommandLine.arguments.dropFirst())
let showAll = args.contains("--all"), tryOpen = args.contains("--open")
let focusriteVendor = 0x1235

func prop(_ e: io_registry_entry_t, _ k: String) -> Any? { IORegistryEntryCreateCFProperty(e, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
func className(_ e: io_registry_entry_t) -> String { var n = [CChar](repeating: 0, count: 128); IOObjectGetClass(e, &n); return String(cString: n) }
func children(_ e: io_registry_entry_t) -> [io_registry_entry_t] {
    var it: io_iterator_t = 0; var out: [io_registry_entry_t] = []
    guard IORegistryEntryGetChildIterator(e, kIOServicePlane, &it) == KERN_SUCCESS else { return [] }
    while case let c = IOIteratorNext(it), c != 0 { out.append(c) }
    IOObjectRelease(it); return out
}
func hex(_ v: Int?) -> String { v.map { String(format: "0x%04X", $0) } ?? "?" }
func classLabel(_ c: Int) -> String {
    switch c { case 1: return "Audio"; case 3: return "HID"; case 8: return "Mass storage"; case 255: return "Vendor-specific"; default: return "class \(c)" }
}

var found = 0
var iter: io_iterator_t = 0
guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iter) == KERN_SUCCESS else { print("Could not read the USB registry."); exit(1) }
while case let dev = IOIteratorNext(iter), dev != 0 {
    let vid = prop(dev, "idVendor") as? Int
    guard showAll || vid == focusriteVendor else { IOObjectRelease(dev); continue }
    found += 1
    let name = prop(dev, "USB Product Name") as? String ?? "?"
    print("""

    \(name)
      vendor \(hex(vid))  product \(hex(prop(dev, "idProduct") as? Int))  firmware/bcdDevice \(hex(prop(dev, "bcdDevice") as? Int))  serial \(prop(dev, "USB Serial Number") as? String ?? "?")
      speed \(prop(dev, "Device Speed") as? Int ?? -1)   configurations \(prop(dev, "bNumConfigurations") as? Int ?? -1)
    """)
    for iface in children(dev).flatMap({ [$0] + children($0) }) where className(iface) == "IOUSBHostInterface" {
        let cls = prop(iface, "bInterfaceClass") as? Int ?? -1
        let n = prop(iface, "bInterfaceNumber") as? Int ?? -1
        let sub = prop(iface, "bInterfaceSubClass") as? Int ?? -1
        let owners = children(iface).map(className)
        print("      interface \(n): \(classLabel(cls)) (class \(cls), subclass \(sub))  driver: \(owners.isEmpty ? "NONE attached" : owners.joined(separator: ", "))")
        if tryOpen && cls == 255 && vid == focusriteVendor {
            do {
                // options [] = a normal open: does not seize the interface from any driver that has it
                let h = try IOUSBHostInterface(__ioService: iface, options: [], queue: nil, interestHandler: nil)
                print("        OPEN: succeeded. The app can claim this vendor-specific interface (\(h.configurationDescriptor.pointee.bNumInterfaces) interfaces in the configuration).")
                h.destroy()
            } catch {
                print("        OPEN: FAILED: \(error.localizedDescription)")
            }
        }
    }
    IOObjectRelease(dev)
}
IOObjectRelease(iter)

if found == 0 {
    print(showAll ? "No USB devices found." : "No Focusrite device (vendor 0x1235) found. Plug it in, or run with --all to see everything.")
} else if !tryOpen {
    print("\nRun again with --open to test whether the vendor-specific (class 255) interface can be opened.")
}
print("""

How to read this (Test 2):
  - A vendor-specific (class 255) interface exists, and has NO driver attached -> an app can open it.
  - OPEN succeeded from a signed build of the app (not just from Terminal) -> pass.
  - Audio interfaces show a driver (AppleUSBAudio...): that is macOS's audio driver. It stays untouched.
  - Reading the routing table itself needs the Focusrite control protocol, which this probe deliberately does not speak.
""")
