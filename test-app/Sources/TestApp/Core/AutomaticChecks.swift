import AVFoundation
import CoreData
import CoreImage.CIFilterBuiltins
import CryptoKit
import Foundation
import Metal
import NaturalLanguage
import Security
import SQLite3
import TestAppShared
import UIKit
import Vision

/// Checks that need no help from a person. Each returns a short note, or throws.
enum AutomaticChecks {
    static func files() async throws -> String {
        let url = URL.documentsDirectory.appending(path: "check-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: url) }
        let text = "Saved at \(Date.now)"
        try Data(text.utf8).write(to: url, options: .atomic)
        try require(try String(contentsOf: url, encoding: .utf8) == text, "The file came back different.")
        return "Saved, read and deleted a file"
    }

    static func sqlite() async throws -> String {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        try require(sqlite3_open(":memory:", &db) == SQLITE_OK, "Couldn't open a database.")
        let setup = "CREATE TABLE t(n INTEGER); WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x<1000) INSERT INTO t SELECT x FROM c;"
        try require(sqlite3_exec(db, setup, nil, nil, nil) == SQLITE_OK, "Couldn't add rows.")
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        sqlite3_prepare_v2(db, "SELECT SUM(n) FROM t", -1, &statement, nil)
        try require(sqlite3_step(statement) == SQLITE_ROW && sqlite3_column_int(statement, 0) == 500_500, "The total was wrong.")
        return "Added up 1,000 rows"
    }

    static func coreData() async throws -> String {
        let name = NSAttributeDescription()
        name.name = "name"
        name.attributeType = .stringAttributeType
        let entity = NSEntityDescription()
        entity.name = "Item"
        entity.properties = [name]
        let model = NSManagedObjectModel()
        model.entities = [entity]
        let container = NSPersistentContainer(name: "Check", managedObjectModel: model)
        let store = NSPersistentStoreDescription()
        store.type = NSInMemoryStoreType
        container.persistentStoreDescriptions = [store]
        var loadError: Error?
        container.loadPersistentStores { loadError = $1 }
        if let loadError { throw loadError }
        let context = container.newBackgroundContext()
        return try await context.perform {
            for index in 1...20 {
                NSEntityDescription.insertNewObject(forEntityName: "Item", into: context)
                    .setValue("Item \(index)", forKey: "name")
            }
            try context.save()
            let count = try context.count(for: NSFetchRequest<NSManagedObject>(entityName: "Item"))
            try require(count == 20, "Expected 20 items, found \(count).")
            return "Stored and found 20 items"
        }
    }

    static func keychain() async throws -> String {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: "test-check",
        ]
        defer { SecItemDelete(base as CFDictionary) }
        SecItemDelete(base as CFDictionary)
        let secret = Data(UUID().uuidString.utf8)
        let added = SecItemAdd(base.merging([kSecValueData as String: secret]) { $1 } as CFDictionary, nil)
        try require(added == errSecSuccess, "Couldn't save (error \(added)).")
        var item: CFTypeRef?
        let read = SecItemCopyMatching(base.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &item)
        try require(read == errSecSuccess && item as? Data == secret, "Couldn't read it back (error \(read)).")
        return "Saved, read and deleted a secret"
    }

    static func encryption() async throws -> String {
        let message = Data("Hello from Test App".utf8)
        let key = SymmetricKey(size: .bits256)
        let sealed = try AES.GCM.seal(message, using: key)
        try require(try AES.GCM.open(sealed, using: key) == message, "The message came back different.")
        guard SecureEnclave.isAvailable else { return "Encryption works, no Secure Enclave" }
        let enclaveKey = try SecureEnclave.P256.Signing.PrivateKey()
        let signature = try enclaveKey.signature(for: message)
        try require(enclaveKey.publicKey.isValidSignature(signature, for: message), "The signature was wrong.")
        return "Encryption and Secure Enclave signing work"
    }

    static func internet() async throws -> String {
        var request = URLRequest(url: URL(string: "https://www.apple.com/library/test/success.html")!)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let start = ContinuousClock.now
        let (data, response) = try await URLSession.shared.data(for: request)
        try require((response as? HTTPURLResponse)?.statusCode == 200, "The website didn't answer properly.")
        try require(String(decoding: data, as: UTF8.self).contains("Success"), "Got an unexpected page. Is Wi-Fi asking you to sign in?")
        let time = (ContinuousClock.now - start) / .milliseconds(1)
        return "Loaded a page in \(Int(time)) ms"
    }

    static func textInImages() async throws -> String {
        let size = CGSize(width: 600, height: 200)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            NSString("HELLO 2468").draw(at: CGPoint(x: 40, y: 60), withAttributes: [
                .font: UIFont.boldSystemFont(ofSize: 72), .foregroundColor: UIColor.black,
            ])
        }
        guard let picture = image.cgImage else { throw TestFailure("Couldn't draw the picture.") }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        try VNImageRequestHandler(cgImage: picture).perform([request])
        let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
        try require(text.contains("2468"), "Read \"\(text)\" instead of HELLO 2468.")
        return "Read \"\(text)\" from a picture"
    }

    static func language() async throws -> String {
        let samples: [(String, NLLanguage)] = [
            ("Where is the nearest train station?", .english),
            ("¿Dónde está la estación de tren más cercana?", .spanish),
            ("Wo ist der nächste Bahnhof, bitte?", .german),
        ]
        for (text, language) in samples {
            try require(NLLanguageRecognizer.dominantLanguage(for: text) == language, "Got the language wrong for: \(text)")
        }
        return "Recognised English, Spanish and German"
    }

    static func gpu() async throws -> String {
        guard let device = MTLCreateSystemDefaultDevice() else { throw TestFailure("No graphics chip found.") }
        let source = "#include <metal_stdlib>\nusing namespace metal; kernel void twice(device float *v [[buffer(0)]], uint i [[thread_position_in_grid]]) { v[i] *= 2; }"
        let library = try await device.makeLibrary(source: source, options: nil)
        guard let function = library.makeFunction(name: "twice"),
              let queue = device.makeCommandQueue(),
              let buffer = device.makeBuffer(bytes: (0..<4096).map(Float.init), length: 4096 * 4),
              let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeComputeCommandEncoder()
        else { throw TestFailure("Couldn't set up the graphics chip.") }
        let pipeline = try await device.makeComputePipelineState(function: function)
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(buffer, offset: 0, index: 0)
        encoder.dispatchThreads(
            MTLSize(width: 4096, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1)
        )
        encoder.endEncoding()
        await withCheckedContinuation { continuation in
            commands.addCompletedHandler { _ in continuation.resume() }
            commands.commit()
        }
        let last = buffer.contents().load(fromByteOffset: 4095 * 4, as: Float.self)
        try require(last == 8190, "The graphics chip gave the wrong answer.")
        return "\(device.name) did 4,096 sums"
    }

    static func qrCode() async throws -> String {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data("test-app-qr".utf8)
        guard let code = filter.outputImage?.transformed(by: .init(scaleX: 10, y: 10)) else {
            throw TestFailure("Couldn't make a QR code.")
        }
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil)
        let padded = code.composited(over: CIImage(color: .white).cropped(to: code.extent.insetBy(dx: -60, dy: -60)))
        let found = detector?.features(in: padded).compactMap { ($0 as? CIQRCodeFeature)?.messageString } ?? []
        try require(found == ["test-app-qr"], "Couldn't read the QR code back.")
        return "Made a QR code and read it back"
    }

    static func sharedData() async throws -> String {
        guard let folder = SharedStore.folder else {
            throw TestFailure("The shared folder is missing, so the app wasn't signed with the app group.")
        }
        let url = folder.appending(path: "check.txt")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("shared".utf8).write(to: url)
        try require(try Data(contentsOf: url) == Data("shared".utf8), "The shared file came back different.")
        return "The shared folder works"
    }

    @MainActor
    static func device() async throws -> String {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        try require(device.batteryLevel >= 0, "Couldn't read the battery level.")
        let heat = switch ProcessInfo.processInfo.thermalState {
        case .nominal: "cool"
        case .fair: "warm"
        case .serious: "hot"
        case .critical: "very hot"
        @unknown default: "unknown heat"
        }
        let space = try URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? 0
        return "Battery \(Int(device.batteryLevel * 100))%, \(heat), \(space.formatted(.byteCount(style: .file))) free"
    }

    static func video() async throws -> String {
        guard let url = Bundle.main.url(forResource: "TestVideo", withExtension: "mp4") else {
            throw TestFailure("The test video isn't in the app.")
        }
        let asset = AVURLAsset(url: url)
        let (playable, duration) = try await asset.load(.isPlayable, .duration)
        try require(playable, "iOS can't play the test video.")
        let generator = AVAssetImageGenerator(asset: asset)
        _ = try await generator.image(at: CMTime(seconds: 6, preferredTimescale: 600))
        return "Read a frame from a \(Int(duration.seconds.rounded()))-second video"
    }
}
