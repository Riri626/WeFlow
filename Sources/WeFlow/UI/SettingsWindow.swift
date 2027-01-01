import AppKit
import SwiftUI

enum SettingsTab: String, Hashable {
    case general, speech, ai, dictionary, snippets, history, permissions
}

@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var tab: SettingsTab = .general
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let navigation = SettingsNavigation()
    private let controller: DictationController

    init(controller: DictationController) {
        self.controller = controller
    }

    func show(_ tab: SettingsTab) {
        navigation.tab = tab
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(controller: controller)
                .environmentObject(navigation)
                .environmentObject(AppSettings.shared)
                .environmentObject(HistoryStore.shared))
            let window = NSWindow(contentViewController: hosting)
            window.title = "WeFlow"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
