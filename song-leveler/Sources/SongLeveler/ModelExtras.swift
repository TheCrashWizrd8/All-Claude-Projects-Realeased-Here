import AudioIO
import Foundation

/// Plain-language helpers for the main window.
extension LevelerModel {
    var selectedInput: AudioDeviceInfo? { devices.first { $0.id == inputID } }
    var selectedOutput: AudioDeviceInfo? { devices.first { $0.id == outputID } }
    var isTapInput: Bool { selectedInput?.uid.hasPrefix(AudioDevices.tapUIDPrefix) == true }

    func pairText(_ offset: Int) -> String { "\(offset + 1)–\(offset + 2)" }
    var leveledPairText: String { pairText(outputChannelOffset) }
    /// The other pair of the interface: where ProPresenter's own (unleveled) output should go.
    var backupOffset: Int { outputChannelOffset == 0 ? 2 : 0 }
    var backupPairText: String { pairText(backupOffset) }
    var outputPairCount: Int { max(1, (selectedOutput?.outputChannels ?? 8) / 2) }

    var inputStatus: String {
        guard running else { return "Stopped" }
        if meters.inputPeak > 0.0003 { return "Receiving audio" }
        return isTapInput ? "Connected. Waiting for ProPresenter to play" : "Connected. No sound right now"
    }
    var outputStatus: String {
        guard running else { return "Stopped" }
        let name = selectedOutput?.name ?? "the interface"
        return settings.bypass ? "Passing audio straight through to \(name)" : "Sending leveled audio to \(name)"
    }
}
