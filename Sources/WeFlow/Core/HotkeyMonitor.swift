import CoreGraphics
import Foundation
import os

private let log = Logger(subsystem: "dev.weflow.app", category: "hotkey")

/// Watches the keyboard through a listen-only event tap. It never blocks or alters your typing.
final class HotkeyMonitor {
    enum Event {
        case hotkeyDown(CGEventFlags)
        case hotkeyUp
        case modifiersChanged(CGEventFlags)
        case escape
        case otherKey
    }

    var hotkey: Hotkey = .fn
    var onEvent: ((Event) -> Void)?
    private(set) var isRunning = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var hotkeyDown = false

    /// Returns false until the app has Accessibility / Input Monitoring permission.
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue) | CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: hotkeyTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        isRunning = true
        return true
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            log.notice("Event tap was disabled (type \(type.rawValue)); re-enabling")
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged:
            let flags = event.flags
            let isHotkey = hotkey.keyCodes.contains(event.getIntegerValueField(.keyboardEventKeycode))
            // Press only on the hotkey itself; release on anything that clears its flag, so it can't get stuck.
            let pressed = isHotkey ? hotkey.isPressed(flags) : (hotkeyDown && hotkey.isPressed(flags))
            // Debug level: not stored unless someone is streaming the log. Modifier keys only, never typed text.
            log.debug("flagsChanged hotkey=\(isHotkey) pressed=\(pressed) wasDown=\(self.hotkeyDown)")
            if pressed != hotkeyDown {
                hotkeyDown = pressed
                onEvent?(pressed ? .hotkeyDown(flags) : .hotkeyUp)
            } else {
                onEvent?(.modifiersChanged(flags))
            }
        case .keyDown:
            // Ignore our own synthetic ⌘V / ⌘C.
            guard event.getIntegerValueField(.eventSourceUserData) != TextInserter.syntheticEventTag else { return }
            onEvent?(event.getIntegerValueField(.keyboardEventKeycode) == 53 ? .escape : .otherKey)
        default:
            break
        }
    }
}

private func hotkeyTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if let refcon {
        Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event)
    }
    return Unmanaged.passUnretained(event)
}
