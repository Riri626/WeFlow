import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = DictationController()
    private var statusBar: StatusBarController?
    private var settingsWindow: SettingsWindowController?
    private var monitorRetry: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        quitOtherInstances()
        installMainMenu()

        let settingsWindow = SettingsWindowController(controller: controller)
        self.settingsWindow = settingsWindow
        let statusBar = StatusBarController(controller: controller) { tab in settingsWindow.show(tab) }
        self.statusBar = statusBar
        controller.onPhaseChange = { phase in statusBar.update(phase) }

        // The event tap can only be created once the user grants permission, so keep trying quietly.
        if !controller.startMonitoring() {
            monitorRetry = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self else { return timer.invalidate() }
                    if self.controller.startMonitoring() { timer.invalidate() }
                }
            }
        }

        if !Permissions.allGranted {
            settingsWindow.show(.permissions)
        }

        // Fetch the on-device speech model in the background so the first dictation is instant.
        if AppSettings.shared.speechEngine == .apple {
            let locale = AppSettings.shared.locale
            Task.detached(priority: .utility) { try? await AppleSpeechTranscriber.prepare(locale: locale) }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow?.show(.general)
        return true
    }

    /// Two copies (say, one in /Applications and a fresh build) would both answer the hotkey and type every
    /// dictation twice, interleaved. The copy just launched wins, so opening a new build replaces the old one.
    private func quitOtherInstances() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) where app.processIdentifier != me {
            app.terminate()
        }
    }

    /// Menu-bar apps still need an Edit menu, or ⌘V/⌘C/⌘A won't work in the Settings text fields.
    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit WeFlow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = window
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }
}
