import Carbon.HIToolbox
import SwiftUI

struct Shortcut: Codable, Equatable {
    let code: UInt32
    let flags: UInt32
    let key: String
    var description: String {
        guard flags > 0 else { return "Off" }
        var value = ""
        if flags & UInt32(controlKey) != 0 { value += "⌃" }
        if flags & UInt32(optionKey) != 0 { value += "⌥" }
        if flags & UInt32(shiftKey) != 0 { value += "⇧" }
        if flags & UInt32(cmdKey) != 0 { value += "⌘" }
        return value + key
    }
    static func flags(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var flags = 0
        if f.contains(.command) { flags |= cmdKey }
        if f.contains(.option) { flags |= optionKey }
        if f.contains(.control) { flags |= controlKey }
        if f.contains(.shift) { flags |= shiftKey }
        return UInt32(flags)
    }
    static let off = Shortcut(code: 0, flags: 0, key: "")
    static func lookup(_ action: Action) -> Shortcut {
        if let data = Defaults.prefs.data(forKey: "shortcut.\(action.rawValue)"),
            let saved = try? JSONDecoder().decode(Shortcut.self, from: data)
        {
            return saved
        }
        return standard(action)
    }
    static func standard(_ action: Action) -> Shortcut {
        let keys: [Action: (Int, String)] = [
            .panel: (kVK_ANSI_5, "5"), .area: (kVK_ANSI_4, "4"), .window: (kVK_ANSI_2, "2"),
            .screen: (kVK_ANSI_3, "3"),
            .text: (kVK_ANSI_6, "6"), .record: (kVK_ANSI_7, "7"), .history: (kVK_ANSI_8, "8"),
            .scroll: (kVK_ANSI_9, "9"), .last: (kVK_ANSI_1, "1"),
        ]
        guard let key = keys[action] else { return .off }
        return Shortcut(code: UInt32(key.0), flags: UInt32(cmdKey | shiftKey), key: key.1)
    }
}

@MainActor final class Shortcuts: ObservableObject {
    @Published var failed = Set<Action>()
    @Published var listening: Action?
    var monitor: Any?
    var refs = [EventHotKeyRef]()
    var handler: EventHandlerRef?
    func setup() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                var key = EventHotKeyID()
                guard
                    GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                        MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                    key.signature == 0x5052_534D
                else { return OSStatus(eventNotHandledErr) }
                if key.id == UInt32.max {
                    Task { @MainActor in App.shared.overlays.dismissHovered() }
                    return noErr
                }
                guard Action.allCases.indices.contains(Int(key.id)) else { return OSStatus(eventNotHandledErr) }
                let action = Action.allCases[Int(key.id)]
                Task { @MainActor in App.shared.perform(action) }
                return noErr
            }, 1, &type, nil, &handler)
        reload()
    }
    func reload() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        failed = []
        for (i, action) in Action.allCases.enumerated() {
            let shortcut = Shortcut.lookup(action)
            guard shortcut.flags != 0 else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x5052_534D, id: UInt32(i))
            let status = RegisterEventHotKey(shortcut.code, shortcut.flags, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) } else { failed.insert(action) }
        }
    }
    func assign(_ action: Action, _ value: Shortcut?) {
        let key = "shortcut.\(action.rawValue)"
        if let value {
            Defaults.prefs.set(try? JSONEncoder().encode(value), forKey: key)
        } else {
            Defaults.prefs.removeObject(forKey: key)
        }
        cancel()
        reload()
    }
    func cancel() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        self.monitor = nil
        listening = nil
    }
    func listen(_ action: Action) {
        cancel()
        listening = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 {
                self?.cancel()
                return nil
            }
            if e.keyCode == 51 {
                self?.assign(action, .off)
                return nil
            }
            let f = e.modifierFlags
            guard !f.intersection([.command, .option, .control]).isEmpty,
                let label = e.characters(byApplyingModifiers: [])?.uppercased(), !label.isEmpty
            else {
                NSSound.beep()
                return nil
            }
            self?.assign(
                action,
                Shortcut(code: UInt32(e.keyCode), flags: Shortcut.flags(f), key: e.keyCode == 49 ? "Space" : label))
            return nil
        }
    }
}

// Scope ⌘W to the hovered thumbnail, even while another application is frontmost.
// Carbon consumes only this chord and needs no Accessibility or Input Monitoring access.
@MainActor final class PreviewCloseKey {
    private var ref: EventHotKeyRef?
    var registered: Bool { ref != nil }

    func register() {
        guard ref == nil else { return }
        let id = EventHotKeyID(signature: 0x5052_534D, id: UInt32.max)
        RegisterEventHotKey(UInt32(kVK_ANSI_W), UInt32(cmdKey), id, GetApplicationEventTarget(), 0, &ref)
    }

    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}
