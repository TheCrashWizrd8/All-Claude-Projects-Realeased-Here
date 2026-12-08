import AVFoundation
import Foundation
import LevelerCore

public struct FileMeasurement {
    public var lufs: Double
    public var peakDB: Double
    public var duration: Double
}

public enum FileLoudnessError: Error, CustomStringConvertible {
    case noAudio, unreadable(String), tooQuiet
    public var description: String {
        switch self { case .noAudio: return "no audio track"; case .unreadable(let s): return "unreadable: \(s)"; case .tooQuiet: return "silent or too short to measure" }
    }
}

public enum FileLoudness {
    public static let extensions: Set<String> = ["wav", "aif", "aiff", "mp3", "m4a", "aac", "flac", "caf", "mp4", "mov", "m4v"]

    /// Decodes any file macOS can read (audio, or the audio track of a video) to 48 kHz stereo float and measures it.
    public static func measure(url: URL) throws -> FileMeasurement {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first else { throw FileLoudnessError.noAudio }
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw FileLoudnessError.unreadable(error.localizedDescription) }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2]
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        reader.add(out)
        guard reader.startReading() else { throw FileLoudnessError.unreadable(reader.error?.localizedDescription ?? "cannot start") }

        var meter = IntegratedLoudnessMeter(sampleRate: 48_000)
        var frames = 0
        while let sb = out.copyNextSampleBuffer() {
            guard let bb = CMSampleBufferGetDataBuffer(sb) else { continue }
            let length = CMBlockBufferGetDataLength(bb)
            var data = [Float](repeating: 0, count: length / 4)
            data.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: length, destination: $0.baseAddress!) }
            var i = 0
            while i + 1 < data.count { meter.process(left: data[i], right: data[i + 1]); i += 2; frames += 1 }
        }
        if reader.status == .failed { throw FileLoudnessError.unreadable(reader.error?.localizedDescription ?? "decode failed") }
        guard let lufs = meter.integratedLUFS() else { throw FileLoudnessError.tooQuiet }
        return FileMeasurement(lufs: lufs, peakDB: meter.peak > 0 ? 20 * log10(Double(meter.peak)) : -120, duration: Double(frames) / 48_000)
    }
}
