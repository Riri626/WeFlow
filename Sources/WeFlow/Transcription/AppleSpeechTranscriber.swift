import AVFoundation
import Speech

enum AppleSpeechError: LocalizedError {
    case unsupportedLocale(String)
    case noAudioFormat

    var errorDescription: String? {
        switch self {
        case .unsupportedLocale(let id): return "On-device speech doesn't support \(id) yet"
        case .noAudioFormat: return "Couldn't configure on-device speech"
        }
    }
}

/// Streams audio into Apple's on-device SpeechAnalyzer while you talk, so the transcript is ready on release.
final class AppleSpeechTranscriber: Transcriber {
    private let requestedLocale: Locale
    private let vocabulary: [String]

    private let raw = AsyncStream<AVAudioPCMBuffer>.makeStream()
    private var analyzer: SpeechAnalyzer?
    private var feedTask: Task<Void, Never>?
    private var resultsTask: Task<String, Error>?
    private var isCancelled = false

    init(locale: Locale, vocabulary: [String]) {
        self.requestedLocale = locale
        self.vocabulary = vocabulary
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        if let copy = buffer.deepCopy() { raw.continuation.yield(copy) }
    }

    func start() async throws {
        let locale = try await Self.resolve(requestedLocale)
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        try await Self.installAssets(for: transcriber)

        let analyzer = SpeechAnalyzer(
            modules: [transcriber],
            options: .init(priority: .userInitiated, modelRetention: .lingering)
        )
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw AppleSpeechError.noAudioFormat
        }
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary
            try? await analyzer.setContext(context)
        }

        resultsTask = Task {
            var segments: [String] = []
            for try await result in transcriber.results where result.isFinal {
                segments.append(String(result.text.characters))
            }
            return Self.join(segments)
        }

        let (input, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: input)
        self.analyzer = analyzer
        if isCancelled {
            await analyzer.cancelAndFinishNow()
            return
        }

        let rawStream = raw.stream
        feedTask = Task.detached(priority: .userInitiated) {
            let converter = StreamingConverter(outputFormat: format)
            for await buffer in rawStream {
                if let converted = converter.convert(buffer) {
                    inputContinuation.yield(AnalyzerInput(buffer: converted))
                }
            }
            inputContinuation.finish()
        }
    }

    func finish() async throws -> String {
        raw.continuation.finish()
        await feedTask?.value
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        return try await resultsTask?.value ?? ""
    }

    func cancel() {
        isCancelled = true
        raw.continuation.finish()
        feedTask?.cancel()
        resultsTask?.cancel()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
    }

    // MARK: - Model management

    private static func resolve(_ locale: Locale) async throws -> Locale {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw AppleSpeechError.unsupportedLocale(locale.identifier)
        }
        return supported
    }

    private static func installAssets(for transcriber: SpeechTranscriber) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
    }

    /// Downloads the speech model ahead of time so the first dictation isn't slow.
    static func prepare(locale: Locale) async throws {
        let resolved = try await resolve(locale)
        try await installAssets(for: SpeechTranscriber(locale: resolved, preset: .transcription))
    }

    static func supportedLocales() async -> [Locale] {
        await SpeechTranscriber.supportedLocales
    }

    static func isInstalled(_ locale: Locale) async -> Bool {
        guard let resolved = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return false }
        let installed = await SpeechTranscriber.installedLocales
        return installed.contains { $0.identifier(.bcp47) == resolved.identifier(.bcp47) }
    }

    private static func join(_ segments: [String]) -> String {
        segments
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
