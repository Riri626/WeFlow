import AppKit

/// The menu-bar icon and its menu.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let controller: DictationController
    private let openSettings: (SettingsTab) -> Void
    private let settings = AppSettings.shared
    private let history = HistoryStore.shared

    init(controller: DictationController, openSettings: @escaping (SettingsTab) -> Void) {
        self.controller = controller
        self.openSettings = openSettings
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        update(.idle)
    }

    func update(_ phase: DictationController.Phase) {
        let symbol: String
        switch phase {
        case .idle: symbol = "waveform"
        case .holding, .awaitingSecondTap, .handsFree: symbol = "waveform.circle.fill"
        case .processing: symbol = "ellipsis.circle"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "WeFlow")
        image?.isTemplate = true
        item.button?.image = image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if !Permissions.allGranted || !controller.isMonitoring {
            menu.addItem(action("Finish Setup…", symbol: "exclamationmark.triangle") { [weak self] in
                self?.openSettings(.permissions)
            })
        } else {
            let hint = NSMenuItem(title: "Hold \(settings.hotkey.shortLabel) to dictate · double-tap for hands-free", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            menu.addItem(hint)
        }

        menu.addItem(action(controller.isRecording ? "Finish Dictation" : "Start Hands-Free Dictation",
                            symbol: controller.isRecording ? "stop.circle" : "mic") { [weak self] in
            self?.controller.toggleHandsFree()
        })
        menu.addItem(.separator())

        let last = history.entries.first
        let paste = action("Insert Last Dictation", symbol: "doc.on.clipboard") {
            guard let last else { return }
            Task { await TextInserter.insert(last.text, context: AppContext.capture()) }
        }
        paste.isEnabled = last != nil
        menu.addItem(paste)

        let recent = NSMenuItem(title: "Recent", action: nil, keyEquivalent: "")
        recent.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: nil)
        let recentMenu = NSMenu()
        for entry in history.entries.prefix(10) {
            let title = entry.text.replacingOccurrences(of: "\n", with: " ")
            recentMenu.addItem(action(title.count > 60 ? String(title.prefix(60)) + "…" : title) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.text, forType: .string)
            })
        }
        if recentMenu.items.isEmpty {
            let empty = NSMenuItem(title: "Nothing yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            recentMenu.addItem(empty)
        } else {
            recentMenu.addItem(.separator())
            let note = NSMenuItem(title: "Click an item to copy it", action: nil, keyEquivalent: "")
            note.isEnabled = false
            recentMenu.addItem(note)
        }
        recent.submenu = recentMenu
        menu.addItem(recent)
        menu.addItem(.separator())

        let polish = NSMenuItem(title: polishStatus, action: nil, keyEquivalent: "")
        polish.isEnabled = false
        menu.addItem(polish)

        let settingsItem = action("Settings…", symbol: "gearshape") { [weak self] in self?.openSettings(.general) }
        settingsItem.keyEquivalent = ","
        menu.addItem(settingsItem)
        let quit = action("Quit WeFlow") { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private var polishStatus: String {
        guard settings.polishConfigured else {
            return settings.polishProvider == .off ? "AI polish: off" : "AI polish: add an API key in Settings"
        }
        switch settings.polishProvider {
        case .anthropic: return "AI polish: Claude · \(settings.anthropicModel)"
        case .openAICompatible: return "AI polish: \(settings.openAIModel)"
        case .off: return "AI polish: off"
        }
    }

    private func action(_ title: String, symbol: String? = nil, _ handler: @escaping () -> Void) -> NSMenuItem {
        let item = ClosureMenuItem(title: title, handler: handler)
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { handler() }
}
