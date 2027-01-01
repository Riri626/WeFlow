import AppKit

// Developer commands (see README → "Testing without the UI"). They exit when done.
let arguments = CommandLine.arguments
if let i = arguments.firstIndex(of: "--transcribe"), i + 1 < arguments.count {
    DevTools.transcribe(path: arguments[i + 1])
} else if let i = arguments.firstIndex(of: "--polish"), i + 1 < arguments.count {
    DevTools.polish(arguments[i + 1])
} else if let i = arguments.firstIndex(of: "--snapshot"), i + 1 < arguments.count {
    DevTools.snapshot(to: arguments[i + 1])
} else if arguments.contains("--selftest") {
    DevTools.selfTest()
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
