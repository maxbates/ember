import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts through Carbon, which needs no accessibility permission.
@MainActor
final class HotKeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var installed = false

    static func register(key: Int, _ action: @escaping () -> Void) {
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                let n = id.id
                MainActor.assumeIsolated { HotKeys.actions[n]?() }
                return noErr
            }, 1, &spec, nil, nil)
        }
        let n = UInt32(actions.count + 1)
        actions[n] = action
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey | cmdKey),
                                         EventHotKeyID(signature: 0x454D4252, id: n),
                                         GetApplicationEventTarget(), 0, &ref)
        if status != noErr { NSLog("Ember: shortcut %d unavailable (%d)", key, status) }
    }
}
