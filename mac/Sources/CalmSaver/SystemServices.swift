import AppKit
import CalmCore
import Carbon.HIToolbox
import ColorSync
import CoreGraphics
import ServiceManagement

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

enum Displays {
    /// Mirrored displays count once, because macOS shows them as one screen.
    static func current() -> [Display] {
        NSScreen.screens.enumerated().map { index, screen in
            let id = screen.displayID
            let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
            let key = uuid.map { CFUUIDCreateString(nil, $0) as String } ?? "display-\(id)"
            return Display(id: id, key: key, index: index + 1, name: screen.localizedName,
                           isPrimary: id == CGMainDisplayID(), frame: CGDisplayBounds(id),
                           refreshHz: screen.maximumFramesPerSecond)
        }
    }

    static func screen(for display: Display) -> NSScreen? {
        NSScreen.screens.first { $0.displayID == display.id }
    }
}

/// Pointer position and input times. These calls need no permission and never see what is typed.
final class InputWatcher {
    private static let events: [CGEventType] = [
        .keyDown, .flagsChanged, .scrollWheel, .leftMouseDown, .rightMouseDown, .otherMouseDown,
    ]
    private var lastInput = 0.0
    private(set) var count = 0

    var cursor: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    /// Returns true when a key, button or scroll event happened since the last call.
    func poll() -> Bool {
        let seconds = Self.events.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
        let time = ProcessInfo.processInfo.systemUptime - seconds
        guard time > lastInput + 0.05 else { return false }
        lastInput = time
        count += 1
        return true
    }
}

/// Control+Option+Shift+S, through the one system API that needs no permission.
final class Hotkey {
    static let label = "Control+Option+Shift+S"
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    var isRegistered: Bool { reference != nil }

    init(action: @escaping () -> Void) {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            Unmanaged<Hotkey>.fromOpaque(context!).takeUnretainedValue().action()
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func setEnabled(_ enabled: Bool) {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        guard enabled else { return }
        let id = EventHotKeyID(signature: 0x434C_4D53, id: 1) // "CLMS"
        RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(controlKey | optionKey | shiftKey), id,
                            GetApplicationEventTarget(), 0, &reference)
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("CalmSaver could not change the login item: %@", error.localizedDescription)
        }
    }
}
