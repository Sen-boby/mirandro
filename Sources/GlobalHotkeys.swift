import AppKit
import Carbon
import SwiftUI

enum HotkeyAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case screenshot
    case record
    case mirror

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .screenshot: return "Phone screenshot"
        case .record: return "Record / stop"
        case .mirror: return "Start / stop mirror"
        }
    }

    var defaultsKey: String { "hotkey.\(rawValue)" }

    var defaultCombo: HotkeyCombo {
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        switch self {
        case .screenshot:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_S), carbonModifiers: modifiers)
        case .record:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_R), carbonModifiers: modifiers)
        case .mirror:
            return HotkeyCombo(keyCode: UInt32(kVK_ANSI_M), carbonModifiers: modifiers)
        }
    }
}

struct HotkeyCombo: Codable, Hashable, Sendable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    var hasModifier: Bool {
        carbonModifiers & UInt32(controlKey | optionKey | cmdKey | shiftKey) != 0
    }

    var displayString: String {
        var result = ""
        if carbonModifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + (Self.keyNames[keyCode] ?? "Key \(keyCode)")
    }

    static func capture(from event: NSEvent) -> HotkeyCombo {
        var modifiers: UInt32 = 0
        if event.modifierFlags.contains(.control) { modifiers |= UInt32(controlKey) }
        if event.modifierFlags.contains(.option) { modifiers |= UInt32(optionKey) }
        if event.modifierFlags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if event.modifierFlags.contains(.command) { modifiers |= UInt32(cmdKey) }
        return HotkeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: modifiers)
    }

    private static let keyNames: [UInt32: String] = [
        UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
        UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
        UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
        UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
        UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
        UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
        UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
        UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
        UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
        UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
        UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
        UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
        UInt32(kVK_ANSI_9): "9",
        UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3",
        UInt32(kVK_F4): "F4", UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6",
        UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8", UInt32(kVK_F9): "F9",
        UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
        UInt32(kVK_F13): "F13", UInt32(kVK_F14): "F14", UInt32(kVK_F15): "F15",
        UInt32(kVK_F16): "F16", UInt32(kVK_F17): "F17", UInt32(kVK_F18): "F18",
        UInt32(kVK_F19): "F19", UInt32(kVK_F20): "F20",
        UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩",
        UInt32(kVK_Tab): "⇥", UInt32(kVK_Delete): "⌫",
        UInt32(kVK_ForwardDelete): "⌦", UInt32(kVK_Home): "↖",
        UInt32(kVK_End): "↘", UInt32(kVK_PageUp): "⇞",
        UInt32(kVK_PageDown): "⇟", UInt32(kVK_LeftArrow): "←",
        UInt32(kVK_RightArrow): "→", UInt32(kVK_DownArrow): "↓",
        UInt32(kVK_UpArrow): "↑"
    ]
}

/// Carbon hotkeys are application-wide and do not require Accessibility access.
/// The manager is retained by MirandroStore, not by a window, so closing the
/// main window never unregisters the shortcuts.
@MainActor
final class CarbonHotkeyManager {
    private var eventHandler: EventHandlerRef?
    private var registrations: [HotkeyAction: EventHotKeyRef] = [:]
    private var callbackBridge: HotkeyCallbackBridge?
    private let actionHandler: (HotkeyAction) -> Void

    init(actionHandler: @escaping (HotkeyAction) -> Void) {
        self.actionHandler = actionHandler
        installEventHandler()
    }

    isolated deinit {
        for reference in registrations.values {
            UnregisterEventHotKey(reference)
        }
        if let eventHandler {
            RemoveEventHandler(eventHandler)
        }
    }

    func update(combos: [HotkeyAction: HotkeyCombo]) -> [HotkeyAction: String] {
        for reference in registrations.values {
            UnregisterEventHotKey(reference)
        }
        registrations.removeAll()

        var errors: [HotkeyAction: String] = [:]
        for action in HotkeyAction.allCases {
            guard let combo = combos[action], combo.hasModifier else { continue }
            let identifier = EventHotKeyID(
                signature: Self.signature,
                id: UInt32(action.index + 1)
            )
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(
                combo.keyCode,
                combo.carbonModifiers,
                identifier,
                GetApplicationEventTarget(),
                0,
                &reference
            )
            if status == noErr, let reference {
                registrations[action] = reference
            } else if status == eventHotKeyExistsErr {
                errors[action] = "Shortcut is in use by another app. Choose a different combination."
            } else {
                errors[action] = "Failed to register shortcut (code \(status))."
            }
        }
        return errors
    }

    fileprivate func handleHotkey(id: UInt32) {
        guard let action = HotkeyAction.allCases.first(where: { $0.index + 1 == Int(id) }),
              registrations[action] != nil else { return }
        actionHandler(action)
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let bridge = HotkeyCallbackBridge(manager: self)
        callbackBridge = bridge
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            mirandroCarbonHotkeyHandler,
            1,
            &eventType,
            Unmanaged.passUnretained(bridge).toOpaque(),
            &eventHandler
        )
        if status != noErr {
            eventHandler = nil
        }
    }

    private static let signature = OSType(0x4D524E44) // MRND
}

private extension HotkeyAction {
    var index: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

/// Sendable box used only to cross Carbon's C callback onto the main actor.
private final class HotkeyCallbackBridge: @unchecked Sendable {
    weak var manager: CarbonHotkeyManager?
    init(manager: CarbonHotkeyManager) { self.manager = manager }
}

private func mirandroCarbonHotkeyHandler(
    _: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var identifier = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &identifier
    )
    guard status == noErr else { return status }

    let bridge = Unmanaged<HotkeyCallbackBridge>
        .fromOpaque(userData)
        .takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            bridge.manager?.handleHotkey(id: identifier.id)
        }
    }
    return noErr
}

/// A local monitor is active only after the user clicks a recorder. It consumes
/// keys while recording, supports Escape to cancel, and never persists a combo
/// unless at least one Command/Option/Control/Shift modifier is present.
struct HotkeyRecorderButton: View {
    let action: HotkeyAction
    let combo: HotkeyCombo
    @Binding var recordingAction: HotkeyAction?
    @Binding var validationMessage: String?
    @EnvironmentObject private var store: MirandroStore
    @State private var monitor: Any?

    private var isRecording: Bool { recordingAction == action }

    var body: some View {
        Button(isRecording ? "Press shortcut…" : combo.displayString) {
            validationMessage = nil
            recordingAction = action
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(AppFont.mono(size: 10.5))
        .frame(minWidth: 112)
        .accessibilityLabel("Change shortcut for \(action.displayName)")
        .onChange(of: recordingAction) { _, newValue in
            if newValue == action {
                startRecording()
            } else {
                stopRecording()
            }
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        stopRecording()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            guard event.type == .keyDown else { return nil }
            if event.keyCode == UInt16(kVK_Escape) {
                Task { @MainActor in
                    validationMessage = nil
                    recordingAction = nil
                }
                return nil
            }

            let captured = HotkeyCombo.capture(from: event)
            Task { @MainActor in
                guard captured.hasModifier else {
                    validationMessage = "Use at least one modifier key: ⌃, ⌥, ⇧, or ⌘."
                    return
                }
                store.setHotkey(captured, for: action)
                validationMessage = nil
                recordingAction = nil
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}
