import AppKit
import Carbon

final class Hotkeys {
    private var handler: EventHandlerRef?
    private var refs: [EventHotKeyRef] = []
    private let action: (UInt32) -> Void
    init(action: @escaping (UInt32) -> Void) { self.action = action }
    func install() -> [String] {
        var failures: [String] = []
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, numericCast(MemoryLayout<EventHotKeyID>.size), nil, &id)
            guard result == noErr, id.signature == 0x5355504B else { return OSStatus(eventNotHandledErr) }
            let object = Unmanaged<Hotkeys>.fromOpaque(userData).takeUnretainedValue()
            let key = id.id
            DispatchQueue.main.async { object.action(key) }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { return ["Не удалось установить обработчик: \(status)"] }
        for (number, code, name) in [(1,kVK_ANSI_S,"⌃⌥S"), (2,kVK_ANSI_D,"⌃⌥D"), (3,kVK_ANSI_P,"⌃⌥P")] {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x5355504B, id: UInt32(number))
            let result = RegisterEventHotKey(UInt32(code), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
            if result == noErr, let ref { refs.append(ref) } else { failures.append("\(name): \(result)") }
        }
        return failures
    }
    deinit { refs.forEach { UnregisterEventHotKey($0) }; if let handler { RemoveEventHandler(handler) } }
}
