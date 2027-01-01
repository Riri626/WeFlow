import AppKit
import AVFoundation
import SwiftUI

/// Command-line hooks for testing the pipeline without the UI or a microphone.
enum DevTools {
    /// `WeFlow --transcribe file.wav` — run an audio file through the configured speech engine.
    static func transcribe(path: String) -> Never {
        run {
            let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
            let transcriber = TranscriberFactory.make(settings: .shared)
            let start = Date()
            try await transcriber.start()
            while file.framePosition < file.length {
                guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else { break }
                try file.read(into: buffer)
                if buffer.frameLength == 0 { break }
                transcriber.append(buffer)
            }
            let raw = try await transcriber.finish()
            print("raw:   \(raw)")
            print("basic: \(TextRules.basicCleanup(raw))")
            print(String(format: "time:  %.2fs", Date().timeIntervalSince(start)))
        }
    }

    /// `WeFlow --polish "um so like…"` — run text through the configured AI polish.
    static func polish(_ text: String) -> Never {
        run {
            let settings = AppSettings.shared
            if Polisher.client(for: settings) == nil {
                print("(AI polish not configured — showing basic cleanup)")
            }
            let start = Date()
            let result = await Polisher.dictation(text, context: nil, settings: settings)
            print(result.text)
            if let warning = result.warning { print("warning: \(warning)") }
            print(String(format: "time: %.2fs, ai: %@", Date().timeIntervalSince(start), result.usedAI ? "yes" : "no"))
        }
    }

    /// `WeFlow --selftest` — checks the deterministic text rules.
    static func selfTest() -> Never {
        let email = Snippet(trigger: "my email", expansion: "me@example.com")
        let untouchable = "me@example.com WeFlow NASA iPhone https://weflow.app @sam #general don't go 2026 Kubernetes"
        let sentence = "Hello, there!\n\"Wonderful\" work (really) today: thanks again."
        let fixedAfterSpace = typoRuns(sentence, rate: 0, fixedRate: 1).flatMap(\.slips).filter { $0.noticedAfter! > $0.typo.count }
        let cases: [(String, String, String)] = [
            ("fillers", TextRules.basicCleanup("um so I think, uh, we should go"), "So I think we should go"),
            ("new line", TextRules.basicCleanup("Hello new line world"), "Hello\nWorld"),
            ("sentence case", TextRules.basicCleanup("We should. Ah, meet at 3."), "We should. Meet at 3."),
            ("new paragraph", TextRules.basicCleanup("First point. New paragraph. Second point."), "First point.\n\nSecond point."),
            ("rewrite rule", TextRules.applyDictionary("I use we flow daily", entries: ["we flow -> WeFlow"]), "I use WeFlow daily"),
            ("casing", TextRules.applyDictionary("weflow and We Flow", entries: ["WeFlow"]), "WeFlow and WeFlow"),
            ("plain word untouched", TextRules.applyDictionary("I will go", entries: ["Will"]), "I will go"),
            ("snippet inline", TextRules.expandSnippets("Send it to my email, thanks.", snippets: [email]), "Send it to me@example.com, thanks."),
            ("snippet whole", TextRules.expandSnippets("My email.", snippets: [email]), "me@example.com"),
            ("strip quotes", TextRules.sanitizeModelOutput("\"Hello there.\"", source: "hello there"), "Hello there."),
            ("keep quotes", TextRules.sanitizeModelOutput("\"Hi,\" she said.", source: "\"hi,\" she said"), "\"Hi,\" she said."),
            ("strip think", TextRules.sanitizeModelOutput("<think>hmm</think>\nHi.", source: "hi"), "Hi."),
            ("strip tags", TextRules.sanitizeModelOutput("<transcript>\nHi.\n</transcript>", source: "hi"), "Hi."),
            ("trailing space", TextRules.finalize("Hi.", trailingSpace: true), "Hi. "),
            ("no double space", TextRules.finalize("Hi\n", trailingSpace: true), "Hi\n"),
            ("typed keystrokes", typedBack("Hi there.\nCafé — naïve 👋🏽 \"quotes\"", .plainReturn), "Hi there.\nCafé — naïve 👋🏽 \"quotes\""),
            ("slowest speed", "\(TypingSpeedScale.wpm(at: 0))", "30.0"),
            ("fastest speed", "\(TypingSpeedScale.wpm(at: 1))", "3600.0"),
            ("speed round-trip", "\(TypingSpeedScale.wpm(at: TypingSpeedScale.position(forWPM: 1800)))", "1800.0"),
            ("chat line break", typedBack("one\ntwo", .shiftReturn), "one⇧\ntwo"),
            ("typos off", allOK(typoRuns(sentence, rate: 0)) { $0.text == sentence && $0.typed == sentence }, "ok"),
            ("typos skip special words", allOK(typoRuns(untouchable, protected: ["kubernetes"])) { $0.text == untouchable }, "ok"),
            ("typos keep punctuation", allOK(typoRuns(sentence)) { $0.text != sentence && $0.text.filter { !$0.isLetter } == sentence.filter { !$0.isLetter } }, "ok"),
            ("typos look human", allOK(typoRuns("Wonderful")) { $0.text != "Wonderful" && $0.text.first == "W" && abs($0.text.count - 9) <= 1 && $0.text.dropFirst() == $0.text.dropFirst().lowercased() }, "ok"),
            ("typos typed as pasted", allOK(typoRuns(sentence)) { $0.typed == $0.text && $0.backspaces == 0 }, "ok"),
            ("typos fixed with backspace", allOK(typoRuns(sentence, rate: 0, fixedRate: 1)) { $0.text == sentence && $0.typed == sentence && $0.backspaces > 0 }, "ok"),
            ("typos some fixed, some kept", allOK(typoRuns(sentence, rate: 0.5, fixedRate: 0.5)) { $0.typed == $0.text }, "ok"),
            ("typos fixed after the space", "\(!fixedAfterSpace.isEmpty && fixedAfterSpace.allSatisfy { $0.typo.count == $0.word.count })", "true"),
        ]
        var failures = 0
        for (name, got, expected) in cases {
            let ok = got == expected
            if !ok { failures += 1 }
            print("\(ok ? "✓" : "✗") \(name)" + (ok ? "" : "\n    expected: \(expected.debugDescription)\n    got:      \(got.debugDescription)"))
        }
        print(failures == 0 ? "All \(cases.count) passed" : "\(failures) of \(cases.count) failed")
        exit(failures == 0 ? 0 : 1)
    }

    /// `WeFlow --snapshot <dir>` — renders the Settings tabs and overlay states to PNGs (for docs and UI checks).
    static func snapshot(to directory: String) -> Never {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            let dir = URL(fileURLWithPath: directory)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let controller = DictationController()

            let tabs: [SettingsTab] = [.general, .speech, .ai, .dictionary, .snippets, .history, .permissions]
            for tab in tabs {
                let navigation = SettingsNavigation()
                navigation.tab = tab
                let view = SettingsView(controller: controller)
                    .environmentObject(navigation)
                    .environmentObject(AppSettings.shared)
                    .environmentObject(HistoryStore.shared)
                render(view, size: NSSize(width: 680, height: 560), to: dir.appendingPathComponent("settings-\(tab.rawValue).png"))
            }

            let phases: [(String, OverlayModel.Phase)] = [
                ("listening", .listening(handsFree: false, command: false)),
                ("handsfree", .listening(handsFree: true, command: false)),
                ("command", .listening(handsFree: false, command: true)),
                ("working", .working("Polishing…")),
                ("message", .message("Pasted without AI polish: AI took too long", isError: true)),
            ]
            for (name, phase) in phases {
                let model = OverlayModel()
                for i in 0..<20 { model.push(level: Float(abs(sin(Double(i) * 0.9))) * 0.9) }
                model.phase = phase
                let view = OverlayView(model: model).background(Color(white: 0.55))
                render(view, size: NSSize(width: 440, height: 64), to: dir.appendingPathComponent("overlay-\(name).png"))
            }
            print("Wrote snapshots to \(dir.path)")
        }
        exit(0)
    }

    @MainActor
    private static func render<V: View>(_ view: V, size: NSSize, to url: URL) {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))  // let .task and layout settle
        hosting.layoutSubtreeIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }

    private static func typedBack(_ text: String, _ style: TextInserter.NewlineStyle) -> String {
        typedBack(TextInserter.keystrokes(for: text, newlineStyle: style))
    }

    /// Decodes the events WeFlow would post back into text (⇧ marks a Shift-Return; ⌫ a backspace with nothing to delete).
    private static func typedBack(_ strokes: [TextInserter.Keystroke]) -> String {
        let source = CGEventSource(stateID: .privateState)
        var result = ""
        for stroke in strokes {
            for event in TextInserter.events(for: stroke, source: source) where event.type == .keyDown {
                guard event.getIntegerValueField(.eventSourceUserData) == TextInserter.syntheticEventTag else { return "untagged event" }
                switch event.getIntegerValueField(.keyboardEventKeycode) {
                case 36:
                    result += event.flags.contains(.maskShift) ? "⇧\n" : "\n"
                case 51:
                    if result.isEmpty { result += "⌫" } else { result.removeLast() }
                default:
                    result += NSEvent(cgEvent: event)?.characters ?? "?"
                }
            }
        }
        return result
    }

    private struct TypoRun {
        var seed: UInt64
        var slips: [Typos.Slip]
        /// The text with typos applied, as pasting would insert it.
        var text: String
        /// What typing it out leaves behind.
        var typed: String
        var backspaces: Int
    }

    /// Runs `text` through `Typos` with 200 fixed seeds.
    private static func typoRuns(_ text: String, rate: Double = 1, fixedRate: Double = 0, protected: Set<String> = []) -> [TypoRun] {
        (0..<200 as Range<UInt64>).map { seed in
            var rng = SeededGenerator(state: seed)
            let slips = Typos.slips(in: text, rate: rate, fixedRate: fixedRate, protected: protected, using: &rng)
            let strokes = TextInserter.keystrokes(for: text, slips: slips, newlineStyle: .plainReturn)
            return TypoRun(seed: seed, slips: slips, text: Typos.applying(slips, to: text), typed: typedBack(strokes),
                           backspaces: strokes.filter { $0.keyCode == 51 }.count)
        }
    }

    /// "ok" if `check` holds for every run, else the first failure.
    private static func allOK(_ runs: [TypoRun], _ check: (TypoRun) -> Bool) -> String {
        guard let bad = runs.first(where: { !check($0) }) else { return "ok" }
        return "seed \(bad.seed): \(bad.text.debugDescription) typed \(bad.typed.debugDescription)"
    }

    /// SplitMix64, so the typo tests are repeatable.
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static func run(_ body: @escaping () async throws -> Void) -> Never {
        Task {
            do {
                try await body()
                exit(0)
            } catch {
                print("error: \((error as? LocalizedError)?.errorDescription ?? "\(error)")")
                exit(1)
            }
        }
        dispatchMain()
    }
}
