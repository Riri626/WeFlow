import AppKit
import os

private let log = Logger(subsystem: "dev.weflow.app", category: "dictation")

/// The hold-to-talk state machine: hotkey → record → transcribe → polish → paste.
///
/// - Hold the hotkey to talk; release to insert.
/// - Double-tap it for hands-free; tap again (or click ■) to finish.
/// - Hold Control as well for Command Mode, which rewrites the selected text or writes new text.
/// - Esc cancels.
@MainActor
final class DictationController {
    enum Phase { case idle, holding, awaitingSecondTap, handsFree, processing }

    private static let holdThreshold: TimeInterval = 0.3
    private static let doubleTapWindow: Duration = .milliseconds(300)
    private static let maxRecording: Duration = .seconds(15 * 60)
    /// Recording starts on key-down so no syllables are lost, but the pill and sound wait this long,
    /// so quick taps and shortcuts that use the hotkey don't flash UI.
    private static let revealDelay: Duration = .milliseconds(180)
    /// Speech recognition that never returns used to leave WeFlow in `.processing` for good, silently ignoring
    /// the hotkey until it was relaunched. If no transcript arrives within this long, give up and go back to idle.
    private static let transcriptLimit: Duration = .seconds(90)

    private(set) var phase: Phase = .idle {
        didSet {
            log.debug("phase \(String(describing: oldValue), privacy: .public) → \(String(describing: self.phase), privacy: .public)")
            onPhaseChange?(phase)
        }
    }
    var onPhaseChange: ((Phase) -> Void)?

    let overlay = OverlayController()
    private let monitor = HotkeyMonitor()
    private let settings = AppSettings.shared
    private let history = HistoryStore.shared

    private var recorder: AudioRecorder?
    private var transcriber: Transcriber?
    private var startTask: Task<Void, Error>?
    private var context: AppContext?
    private var isCommand = false
    private var pressedAt = Date()
    private var startedAt = Date()
    private var session = 0
    private var tapTimer: Task<Void, Never>?
    private var processingTask: Task<Void, Never>?
    /// The transcriber of the job being processed, until its transcript arrives.
    private var pendingTranscriber: Transcriber?
    private var revealed = false
    private var hintsShown = 0

    init() {
        overlay.model.onCancel = { [weak self] in self?.cancel() }
        overlay.model.onFinish = { [weak self] in self?.finish() }
        monitor.onEvent = { [weak self] event in self?.handle(event) }
    }

    var isMonitoring: Bool { monitor.isRunning }

    @discardableResult
    func startMonitoring() -> Bool {
        monitor.hotkey = settings.hotkey
        return monitor.start()
    }

    func hotkeyChanged() {
        monitor.hotkey = settings.hotkey
    }

    var isRecording: Bool { [.holding, .awaitingSecondTap, .handsFree].contains(phase) }

    /// Menu-bar entry point: start hands-free, or finish if already recording.
    func toggleHandsFree() {
        if isRecording { finish() } else if phase == .idle { begin(handsFree: true, command: false) }
    }

    // MARK: - Hotkey handling

    private func handle(_ event: HotkeyMonitor.Event) {
        if case .otherKey = event {} else {
            log.debug("\(String(describing: event), privacy: .public) while \(String(describing: self.phase), privacy: .public)")
        }
        switch (event, phase) {
        case (.hotkeyDown(let flags), .idle):
            pressedAt = Date()
            begin(handsFree: false, command: flags.contains(.maskControl))

        case (.hotkeyUp, .holding):
            if Date().timeIntervalSince(pressedAt) >= Self.holdThreshold {
                finish()
            } else {
                phase = .awaitingSecondTap
                let current = session
                tapTimer = Task { [weak self] in
                    try? await Task.sleep(for: Self.doubleTapWindow)
                    guard let self, !Task.isCancelled, self.session == current, self.phase == .awaitingSecondTap else { return }
                    self.cancel()
                    if self.hintsShown < 3 {
                        self.hintsShown += 1
                        self.overlay.flash("Hold \(self.settings.hotkey.shortLabel) to talk · double-tap for hands-free", seconds: 2)
                    }
                }
            }

        case (.hotkeyDown, .awaitingSecondTap):
            tapTimer?.cancel()
            phase = .handsFree
            reveal()

        case (.hotkeyDown, .handsFree):
            finish()

        case (.modifiersChanged(let flags), .holding), (.modifiersChanged(let flags), .handsFree):
            if flags.contains(.maskControl), !isCommand {
                isCommand = true
                if revealed { overlay.show(.listening(handsFree: phase == .handsFree, command: true)) }
            }

        case (.escape, .holding), (.escape, .awaitingSecondTap), (.escape, .handsFree):
            cancel()

        case (.escape, .processing):
            // Stops a slow AI request or a long "type it out" mid-way, and frees the hotkey straight away
            // even if the work underneath is stuck.
            abandonProcessing()

        case (.otherKey, .holding):
            // The hotkey was being used as a modifier in a shortcut, not for dictation.
            cancel()

        default:
            break
        }
    }

    // MARK: - Session lifecycle

    private func begin(handsFree: Bool, command: Bool) {
        guard Permissions.microphoneGranted else {
            log.notice("Not recording: microphone access is \(Permissions.microphoneDenied ? "denied" : "not decided yet", privacy: .public)")
            if Permissions.microphoneDenied {
                overlay.flash("Microphone access is off — enable it in WeFlow Settings", isError: true)
            } else {
                Task { _ = await Permissions.requestMicrophone() }
            }
            return
        }

        session += 1
        context = AppContext.capture()
        isCommand = command

        let transcriber = TranscriberFactory.make(settings: settings)
        let recorder = AudioRecorder()
        recorder.onBuffer = { [weak transcriber] buffer in transcriber?.append(buffer) }
        recorder.onLevel = { [weak self] level in self?.overlay.model.push(level: level) }
        do {
            try recorder.start()
        } catch {
            log.error("Couldn't start the microphone: \(error.localizedDescription, privacy: .public)")
            overlay.flash(error.localizedDescription, isError: true)
            return
        }

        self.recorder = recorder
        self.transcriber = transcriber
        startTask = Task { try await transcriber.start() }
        startedAt = Date()
        revealed = false
        phase = handsFree ? .handsFree : .holding

        let current = session
        if handsFree {
            reveal()
        } else {
            Task { [weak self] in
                try? await Task.sleep(for: Self.revealDelay)
                guard let self, self.session == current, self.phase == .holding else { return }
                self.reveal()
            }
        }
        Task { [weak self] in
            try? await Task.sleep(for: Self.maxRecording)
            guard let self, self.session == current, self.isRecording else { return }
            self.finish()
        }
    }

    /// Shows the listening pill. Only hands-free plays a start sound: in hold mode you're already touching the key,
    /// and a sound on every hold would fire on shortcuts like fn+arrow too.
    private func reveal() {
        overlay.show(.listening(handsFree: phase == .handsFree, command: isCommand))
        guard !revealed else { return }
        revealed = true
        if phase == .handsFree { Sounds.play(.start) }
    }

    func finish() {
        guard isRecording, let transcriber else { return }
        tapTimer?.cancel()
        recorder?.stop()
        recorder = nil

        let duration = Date().timeIntervalSince(startedAt)
        let job = Job(transcriber: transcriber, startTask: startTask, context: context, isCommand: isCommand, seconds: duration)
        self.transcriber = nil
        startTask = nil
        phase = .processing
        pendingTranscriber = transcriber
        overlay.show(.working(isCommand ? "Working…" : (settings.polishConfigured ? "Polishing…" : "Transcribing…")))

        let current = session
        processingTask = Task { [weak self] in
            await self?.process(job)
            self?.endProcessing(session: current)
        }
        Task { [weak self] in
            try? await Task.sleep(for: Self.transcriptLimit)
            guard let self, self.session == current, self.phase == .processing,
                  self.pendingTranscriber === transcriber else { return }
            log.error("No transcript after 90 s — resetting to idle")
            self.abandonProcessing()
            Sounds.play(.error)
            self.overlay.flash("Speech recognition got stuck, so WeFlow reset. Please try again.", isError: true, seconds: 4)
        }
    }

    private func endProcessing(session finished: Int) {
        guard session == finished, phase == .processing else { return }
        phase = .idle
    }

    /// Drops the current job and returns to idle at once, whether or not the work underneath ever finishes.
    private func abandonProcessing() {
        processingTask?.cancel()
        processingTask = nil
        pendingTranscriber?.cancel()
        pendingTranscriber = nil
        phase = .idle
        overlay.hide()
    }

    func cancel() {
        tapTimer?.cancel()
        recorder?.stop()
        recorder = nil
        transcriber?.cancel()
        transcriber = nil
        startTask = nil
        if isRecording { phase = .idle }
        overlay.hide()
    }

    // MARK: - Processing

    private struct Job {
        var transcriber: Transcriber
        var startTask: Task<Void, Error>?
        var context: AppContext?
        var isCommand: Bool
        var seconds: Double
    }

    private func process(_ job: Job) async {
        do {
            try await job.startTask?.value
            let raw = try await job.transcriber.finish().trimmingCharacters(in: .whitespacesAndNewlines)
            if pendingTranscriber === job.transcriber { pendingTranscriber = nil }
            // Abandoned (Esc or the stuck-transcript reset) while we waited: say and insert nothing.
            guard !Task.isCancelled else { return }
            guard !raw.isEmpty else {
                // A long recording with no words is worth mentioning; a brief accidental hold isn't.
                if job.seconds > 1.5 { overlay.flash("Didn't catch that", seconds: 1.4) } else { overlay.hide() }
                return
            }
            Sounds.play(.stop)

            if job.isCommand {
                let selection = await TextInserter.selectedText()
                let output = try await Polisher.command(instruction: raw, selection: selection,
                                                        context: job.context, settings: settings)
                guard !Task.isCancelled else { return }
                let outcome = await insert(output, context: job.context)
                record(raw: raw, text: output, job: job)
                report(outcome, warning: nil)
            } else {
                let result = await Polisher.dictation(raw, context: job.context, settings: settings)
                guard !result.text.isEmpty, !Task.isCancelled else {
                    overlay.hide()
                    return
                }
                let outcome = await insert(TextRules.finalize(result.text, trailingSpace: settings.addTrailingSpace), context: job.context)
                record(raw: raw, text: result.text, job: job)
                report(outcome, warning: result.warning)
            }
        } catch {
            guard !Task.isCancelled else { return }
            Sounds.play(.error)
            overlay.flash((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, isError: true, seconds: 3.5)
        }
    }

    private func insert(_ text: String, context: AppContext?) async -> TextInserter.InsertResult {
        if settings.insertionMethod == .type { overlay.show(.working("Typing… esc to stop")) }
        return await TextInserter.insert(text, context: context)
    }

    private func report(_ outcome: TextInserter.InsertResult, warning: String?) {
        switch outcome {
        case .copiedOnly:
            overlay.flash("Copied — allow Accessibility in WeFlow Settings to paste automatically", isError: true, seconds: 4)
        case .stoppedBecauseAppChanged:
            overlay.flash("Stopped typing because you switched apps — the full text is in Recent", isError: true, seconds: 4)
        case .cancelled:
            overlay.hide()
        case .inserted:
            if let warning {
                overlay.flash("Inserted without AI polish: \(warning)", isError: true, seconds: 3.5)
            } else {
                overlay.hide()
            }
        }
    }

    private func record(raw: String, text: String, job: Job) {
        history.add(HistoryEntry(date: Date(), raw: raw, text: text, appName: job.context?.appName ?? "",
                                 isCommand: job.isCommand, seconds: job.seconds))
    }
}

enum Sounds {
    enum Cue { case start, stop, error }

    static func play(_ cue: Cue) {
        guard AppSettings.shared.playSounds else { return }
        let name: String
        switch cue {
        case .start: name = "Tink"
        case .stop: name = "Pop"
        case .error: name = "Basso"
        }
        guard let sound = NSSound(named: name)?.copy() as? NSSound else { return }
        sound.volume = cue == .error ? 0.4 : 0.25
        sound.play()
    }
}
