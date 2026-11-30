import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Pulls a short excerpt of readable text out of a file so the AI can tell what it's about.
/// Everything runs on-device; nothing leaves the Mac.
enum TextExtractor {
    /// `ocr: false` skips reading text from images and scans (much faster).
    static func excerpt(from url: URL, limit: Int = 2500, ocr: Bool = true) -> String {
        let ext = url.pathExtension.lowercased()
        let type = UTType(filenameExtension: ext)
        var text = ""

        if ext == "pdf" {
            text = pdfText(url, limit: limit)
            if ocr && text.trimmingCharacters(in: .whitespacesAndNewlines).count < 40 {
                text = ocrFirstPDFPage(url) // scanned PDF with no text layer
            }
        } else if let type, type.conforms(to: .image) {
            guard ocr else { return "" }
            text = ocrImage(at: url)
        } else if ["rtf", "rtfd", "doc", "docx", "odt", "html", "htm", "webarchive"].contains(ext) {
            text = (try? NSAttributedString(url: url, options: [:], documentAttributes: nil))?.string ?? ""
        } else if ext == "pptx" {
            text = OfficeXML.slideText(url)
        } else if let type, type.conforms(to: .text) {
            text = plainText(url, limit: limit)
        }

        let collapsed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(collapsed.prefix(limit))
    }

    private static func plainText(_ url: URL, limit: Int) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: limit * 4)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private static func pdfText(_ url: URL, limit: Int) -> String {
        guard let doc = PDFDocument(url: url) else { return "" }
        var text = ""
        for i in 0..<min(doc.pageCount, 4) {
            text += (doc.page(at: i)?.string ?? "") + "\n"
            if text.count >= limit { break }
        }
        return text
    }

    private static func ocrFirstPDFPage(_ url: URL) -> String {
        guard let page = PDFDocument(url: url)?.page(at: 0) else { return "" }
        let image = page.thumbnail(of: CGSize(width: 1600, height: 2000), for: .mediaBox)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        return ocr(cg)
    }

    private static func ocrImage(at url: URL) -> String {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: 2000,
                       kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return "" }
        return ocr(cg)
    }

    /// Reads text in photos and scans (worksheets, whiteboards, notes) with Apple's Vision framework.
    private static func ocr(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: " ")
    }
}

/// Minimal .pptx reader: unzips with the system `unzip` tool into a temp folder
/// and pulls the text runs (<a:t>…</a:t>) out of the first few slides.
enum OfficeXML {
    static func slideText(_ url: URL) -> String {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        // Copy into our own temp folder first: the sandboxed unzip child can always read there.
        let copy = tmp.appendingPathComponent("deck.pptx")
        do {
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: copy)
        } catch { return "" }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        task.arguments = ["-qq", "-o", copy.path, "ppt/slides/slide1.xml", "ppt/slides/slide2.xml",
                          "ppt/slides/slide3.xml", "-d", tmp.path]
        task.standardOutput = nil
        task.standardError = nil
        do { try task.run(); task.waitUntilExit() } catch { return "" }

        var text = ""
        for n in 1...3 {
            let slide = tmp.appendingPathComponent("ppt/slides/slide\(n).xml")
            guard let xml = try? String(contentsOf: slide, encoding: .utf8) else { continue }
            let regex = try? NSRegularExpression(pattern: "<a:t>([^<]*)</a:t>")
            let range = NSRange(xml.startIndex..., in: xml)
            for match in regex?.matches(in: xml, range: range) ?? [] {
                if let r = Range(match.range(at: 1), in: xml) { text += xml[r] + " " }
            }
        }
        return text
    }
}
