import Carbon.HIToolbox
import Foundation

enum SmoothHotkeyID: UInt32 {
    case launcher = 1
    case clipboard = 2
    case quickSettings = 3
    case windowSwitcher = 4
    case homePill = 5
}

/// Global keyboard shortcuts using Carbon `RegisterEventHotKey`:
/// - Option + Space: Launcher / Start & Search
/// - Option + Tab: Live Window Switcher
/// - Option + H: Home Panel
/// - Option + V: Clipboard Stash
/// - Option + A: Quick Settings
final class HotkeyService {
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var handlerRef: EventHandlerRef?
    private let onTrigger: (SmoothHotkeyID) -> Void

    init(onTrigger: @escaping (SmoothHotkeyID) -> Void) {
        self.onTrigger = onTrigger
        installHandler()
        register(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), id: .launcher)
        register(keyCode: UInt32(kVK_Tab), modifiers: UInt32(optionKey), id: .windowSwitcher)
        register(keyCode: UInt32(kVK_ANSI_H), modifiers: UInt32(optionKey), id: .homePill)
        register(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(optionKey), id: .clipboard)
        register(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(optionKey), id: .quickSettings)
    }

    deinit {
        for ref in hotKeyRefs {
            if let ref { UnregisterEventHotKey(ref) }
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    private func installHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                let service = Unmanaged<HotkeyService>.fromOpaque(userData).takeUnretainedValue()
                var hkID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                if status == noErr, let mapped = SmoothHotkeyID(rawValue: hkID.id) {
                    DispatchQueue.main.async {
                        service.onTrigger(mapped)
                    }
                    return noErr
                }
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventType,
            userData,
            &handlerRef
        )
    }

    private func register(keyCode: UInt32, modifiers: UInt32, id: SmoothHotkeyID) {
        var ref: EventHotKeyRef?
        let signature: OSType = 0x534D5448 // 'SMTH'
        let hotKeyID = EventHotKeyID(signature: signature, id: id.rawValue)
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRefs.append(ref)
        }
    }
}
