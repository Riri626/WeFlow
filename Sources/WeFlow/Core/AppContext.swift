import AppKit
import ApplicationServices

/// Where the text is going. Captured when you start talking, used to pick the right tone.
struct AppContext {
    enum Category: String {
        case email, workChat, personalChat, code, aiChat, document, other
    }

    var appName: String
    var bundleID: String
    var windowTitle: String?
    var category: Category

    static func capture() -> AppContext {
        let app = NSWorkspace.shared.frontmostApplication
        let name = app?.localizedName ?? "Unknown app"
        let bundleID = app?.bundleIdentifier ?? ""
        let title = app.flatMap { focusedWindowTitle(pid: $0.processIdentifier) }
        return AppContext(appName: name, bundleID: bundleID, windowTitle: title,
                          category: categorize(bundleID: bundleID, title: title))
    }

    /// Chat apps where pressing Return sends the message.
    var returnSendsMessage: Bool {
        [.workChat, .personalChat, .aiChat].contains(category)
    }

    var styleGuidance: String {
        switch category {
        case .email:
            return "This is an email. Use complete sentences and paragraph breaks where natural. Don't invent a greeting or sign-off that wasn't spoken."
        case .workChat:
            return "This is a work chat message. Keep it conversational and concise, with no letter-style structure."
        case .personalChat:
            return "This is a personal text message. Keep it casual and short. A single short sentence doesn't need a final period."
        case .code:
            return "This is a code editor or terminal. Preserve technical terms, file names, commands, flags, and identifiers exactly (camelCase, snake_case, file.ext, --flags). Don't add markdown unless it was dictated."
        case .aiChat:
            return "This is a prompt for an AI assistant. Keep it clear and well structured, preserve technical terms, and use a list when the speaker enumerates steps or requirements."
        case .document:
            return "This is a document. Use well-formed sentences and paragraphs. Use lists or headings only when the speaker clearly dictates structure."
        case .other:
            return "Use clean, natural punctuation."
        }
    }

    // MARK: - Detection

    private static let byBundle: [String: Category] = [
        "com.apple.mail": .email, "com.microsoft.Outlook": .email, "com.readdle.smartemail-Mac": .email,
        "com.superhuman.electron": .email, "com.mimestream.Mimestream": .email, "it.bloop.airmail2": .email,
        "com.tinyspeck.slackmacgap": .workChat, "com.microsoft.teams2": .workChat, "com.microsoft.teams": .workChat,
        "com.apple.MobileSMS": .personalChat, "net.whatsapp.WhatsApp": .personalChat, "ru.keepcoder.Telegram": .personalChat,
        "com.hnc.Discord": .personalChat, "org.whispersystems.signal-desktop": .personalChat, "com.facebook.archon": .personalChat,
        "com.apple.dt.Xcode": .code, "com.microsoft.VSCode": .code, "com.todesktop.230313mzl4w4u92": .code,
        "dev.zed.Zed": .code, "com.exafunction.windsurf": .code, "com.apple.Terminal": .code,
        "com.googlecode.iterm2": .code, "dev.warp.Warp-Stable": .code, "com.mitchellh.ghostty": .code,
        "com.sublimetext.4": .code, "com.panic.Nova": .code,
        "com.anthropic.claudefordesktop": .aiChat, "com.openai.chat": .aiChat,
        "com.apple.Notes": .document, "com.apple.iWork.Pages": .document, "com.microsoft.Word": .document,
        "notion.id": .document, "md.obsidian": .document, "com.apple.TextEdit": .document,
        "net.shinyfrog.bear": .document, "com.ulyssesapp.mac": .document, "com.craft.craft": .document,
    ]

    /// Browser tabs are categorized by their window title.
    private static let byTitle: [(String, Category)] = [
        ("gmail", .email), ("outlook", .email), ("inbox", .email), ("superhuman", .email),
        ("slack", .workChat), ("teams", .workChat), ("linear", .workChat),
        ("whatsapp", .personalChat), ("messenger", .personalChat), ("discord", .personalChat),
        ("claude", .aiChat), ("chatgpt", .aiChat), ("gemini", .aiChat), ("perplexity", .aiChat),
        ("github", .code), ("gitlab", .code), ("stack overflow", .code),
        ("google docs", .document), ("notion", .document), ("confluence", .document),
    ]

    private static func categorize(bundleID: String, title: String?) -> Category {
        if let match = byBundle[bundleID] { return match }
        if bundleID.hasPrefix("com.jetbrains.") { return .code }
        if let title = title?.lowercased() {
            for (needle, category) in byTitle where title.contains(needle) { return category }
        }
        return .other
    }

    private static func focusedWindowTitle(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window else { return nil }
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title) == .success,
              let string = title as? String, !string.isEmpty else { return nil }
        return String(string.prefix(120))
    }
}
