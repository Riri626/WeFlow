import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Puts text into whatever app has focus, either by pasting it (then restoring your clipboard)
/// or by typing it out one keystroke at a time.
enum TextInserter {
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// How a line break is typed. In chat apps Return sends the message, so Shift-Return is used instead.
    enum NewlineStyle {
        case plainReturn, shiftReturn

        init(context: AppContext?) {
            self = context?.returnSendsMessage == true ? .shiftReturn : .plainReturn
        }
    }

    enum InsertResult {
        case inserted
        /// No Accessibility permission, so the text was only put on the clipboard.
        case copiedOnly
        /// Esc was pressed partway through typing.
        case cancelled
        /// The user switched apps partway through typing.
        case stoppedBecauseAppChanged
    }

    @MainActor
    @discardableResult
    static func insert(_ text: String, context: AppContext?) async -> InsertResult {
        guard !text.isEmpty else { return .inserted }
        let settings = AppSettings.shared
        // Typos go in here so every insertion gets them, while History keeps the correct spelling.
        let slips = Typos.slips(in: text, settings: settings)
        guard AXIsProcessTrusted() else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(Typos.applying(slips, to: text), forType: .string)
            return .copiedOnly
        }
        await waitForModifierRelease()

        switch settings.insertionMethod {
        case .paste:
            await paste(Typos.applying(slips, to: text))
            return .inserted
        case .type:
            let strokes = keystrokes(for: text, slips: slips, newlineStyle: NewlineStyle(context: context))
            return await type(strokes, charactersPerSecond: settings.typingSpeed)
        }
    }

    // MARK: - Typing

    struct Keystroke: Equatable {
        var keyCode: CGKeyCode
        var flags: CGEventFlags
        /// The character to deliver; nil for a plain key press such as Return.
        var text: String?
        /// Pause first, as if just noticing a typo.
        var hesitate = false

        static func backspace(hesitate: Bool) -> Keystroke {
            Keystroke(keyCode: CGKeyCode(kVK_Delete), flags: [], text: nil, hesitate: hesitate)
        }
    }

    /// One keystroke per character; line breaks become Return (or Shift-Return).
    static func keystrokes(for text: String, newlineStyle: NewlineStyle) -> [Keystroke] {
        text.map { character in
            if character == "\n" || character == "\r\n" || character == "\r" {
                return Keystroke(keyCode: CGKeyCode(kVK_Return), flags: newlineStyle == .shiftReturn ? .maskShift : [], text: nil)
            }
            return Keystroke(keyCode: 0, flags: [], text: String(character))
        }
    }

    /// Types `text` with `slips` in it. A slip that gets fixed is typed wrong for a letter or so (sometimes up to the
    /// space after it), then after a pause it's backspaced to the first wrong letter and the rest is typed correctly.
    static func keystrokes(for text: String, slips: [Typos.Slip], newlineStyle: NewlineStyle) -> [Keystroke] {
        var strokes: [Keystroke] = []
        var position = text.startIndex
        for slip in slips {
            strokes += keystrokes(for: String(text[position..<slip.range.lowerBound]), newlineStyle: newlineStyle)
            if let typed = slip.noticedAfter {
                let firstWrong = slip.firstWrong
                let typedBeforeNoticing = (slip.typo + text[slip.range.upperBound...]).prefix(typed)
                strokes += keystrokes(for: String(typedBeforeNoticing), newlineStyle: newlineStyle)
                strokes += (0..<max(0, typed - firstWrong)).map { Keystroke.backspace(hesitate: $0 == 0) }
                strokes += keystrokes(for: String(slip.word.dropFirst(firstWrong)), newlineStyle: newlineStyle)
            } else {
                strokes += keystrokes(for: slip.typo, newlineStyle: newlineStyle)
            }
            position = slip.range.upperBound
        }
        return strokes + keystrokes(for: String(text[position...]), newlineStyle: newlineStyle)
    }

    /// The key-down and key-up events for a keystroke, tagged so WeFlow's own hotkey monitor ignores them.
    static func events(for stroke: Keystroke, source: CGEventSource?) -> [CGEvent] {
        [true, false].compactMap { isDown in
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: stroke.keyCode, keyDown: isDown) else { return nil }
            event.flags = stroke.flags
            if let text = stroke.text {
                var units = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
            }
            event.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            return event
        }
    }

    /// Cancelling the calling task (Esc during typing) stops mid-way.
    @MainActor
    private static func type(_ strokes: [Keystroke], charactersPerSecond: Double) async -> InsertResult {
        let source = CGEventSource(stateID: .combinedSessionState)
        let gap = Duration.seconds(1 / max(0.5, charactersPerSecond))
        let target = NSWorkspace.shared.frontmostApplication?.processIdentifier
        for stroke in strokes {
            if stroke.hesitate { try? await Task.sleep(for: .milliseconds(Int.random(in: 250...600))) }
            if Task.isCancelled { return .cancelled }
            // Keystrokes go to whichever app is in front, so stop rather than type into a different one.
            if NSWorkspace.shared.frontmostApplication?.processIdentifier != target { return .stoppedBecauseAppChanged }
            for event in events(for: stroke, source: source) { event.post(tap: .cghidEventTap) }
            // Apps like Google Docs need a moment after a line break or backspace before the next character.
            try? await Task.sleep(for: stroke.text == nil ? max(gap, .milliseconds(20)) : gap)
        }
        return .inserted
    }

    // MARK: - Pasting

    @MainActor
    private static func paste(_ text: String) async {
        let pasteboard = NSPasteboard.general
        let saved = snapshot(pasteboard)

        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString("", forType: transientType)  // tells clipboard managers to skip this
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        let ourChange = pasteboard.changeCount

        postKey(kVK_ANSI_V, flags: .maskCommand)

        // Give the target app time to read the clipboard before restoring it.
        try? await Task.sleep(for: .milliseconds(450))
        if pasteboard.changeCount == ourChange {
            restore(saved, to: pasteboard)
        }
    }

    /// The current selection in the focused app: Accessibility first, then a ⌘C round-trip.
    @MainActor
    static func selectedText() async -> String? {
        if let text = accessibilitySelection(), !text.isEmpty { return text }

        await waitForModifierRelease()
        let pasteboard = NSPasteboard.general
        let saved = snapshot(pasteboard)
        let before = pasteboard.changeCount
        postKey(kVK_ANSI_C, flags: .maskCommand)

        var copied: String?
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(25))
            if pasteboard.changeCount != before {
                copied = pasteboard.string(forType: .string)
                break
            }
        }
        if pasteboard.changeCount != before { restore(saved, to: pasteboard) }
        return copied
    }

    // MARK: - Helpers

    private static func accessibilitySelection() -> String? {
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused else { return nil }
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXSelectedTextAttribute as CFString, &selected) == .success
        else { return nil }
        return selected as? String
    }

    /// Marks keystrokes WeFlow synthesizes, so its own hotkey monitor can ignore them.
    static let syntheticEventTag: Int64 = 0x5746_4C57  // "WFLW"

    private static func postKey(_ key: Int, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: isDown) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            event.post(tap: .cghidEventTap)
        }
    }

    /// Wait (briefly) until the user lets go of modifiers, so ⌘V isn't seen as ⌘⌥V and friends.
    private static func waitForModifierRelease() async {
        let modifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift, .maskSecondaryFn]
        for _ in 0..<60 {
            if CGEventSource.flagsState(.combinedSessionState).intersection(modifiers).isEmpty { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func snapshot(_ pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private static func restore(_ items: [NSPasteboardItem], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }
}
