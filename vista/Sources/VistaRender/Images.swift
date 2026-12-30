import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Turns BGRA frame bytes into images (thumbnails, web preview, render checks).
public enum FrameImage {
    public static func cgImage(_ frame: Frame, scale: Int = 1) -> CGImage? {
        cgImage(bytes: frame.bytes, width: frame.width, height: frame.height, bytesPerRow: frame.bytesPerRow, scale: scale)
    }

    public static func cgImage(bytes: UnsafeRawPointer, width: Int, height: Int, bytesPerRow: Int, scale: Int = 1) -> CGImage? {
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: UnsafeMutableRawPointer(mutating: bytes), width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: bytesPerRow, space: cs, bitmapInfo: info.rawValue),
              let full = ctx.makeImage() else { return nil }
        guard scale > 1 else { return full }
        let w = width / scale, h = height / scale
        guard let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: info.rawValue) else { return full }
        small.interpolationQuality = .medium
        small.draw(full, in: CGRect(x: 0, y: 0, width: w, height: h))
        return small.makeImage()
    }

    public static func encode(_ image: CGImage, type: UTType = .png, quality: Double = 0.8) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Average brightness 0…1 and whether any pixel is non-black, for sanity checks.
    public static func stats(_ frame: Frame) -> (mean: Double, lit: Bool) {
        let p = frame.bytes.assumingMemoryBound(to: UInt8.self)
        var sum = 0, lit = false, n = 0
        var y = 0
        while y < frame.height {
            var x = 0
            while x < frame.width {
                let i = y * frame.bytesPerRow + x * 4
                let v = Int(p[i]) + Int(p[i + 1]) + Int(p[i + 2])
                sum += v; if v > 6 { lit = true }; n += 1
                x += 8
            }
            y += 8
        }
        return (Double(sum) / Double(max(n, 1)) / 765, lit)
    }
}
