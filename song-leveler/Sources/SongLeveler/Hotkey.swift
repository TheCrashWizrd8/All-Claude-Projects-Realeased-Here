import Carbon.HIToolbox
import Foundation

/// Global hotkey (default Control-Option-Command-B) so the operator can bypass from any app.
final class GlobalHotkey {
    private var ref: EventHotKeyRef?
    private static var handler: (() -> Void)?

    func register(keyCode: UInt32 = UInt32(kVK_ANSI_B), modifiers: UInt32 = UInt32(controlKey | optionKey | cmdKey), action: @escaping () -> Void) {
        GlobalHotkey.handler = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in GlobalHotkey.handler?(); return noErr }, 1, &spec, nil, nil)
        RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: OSType(0x534C5645), id: 1), GetApplicationEventTarget(), 0, &ref)
    }
}
