import AVFoundation

/// One dictation session's speech-to-text. Audio is pushed in as it's captured; `finish` returns the transcript.
protocol Transcriber: AnyObject {
    /// Called from the audio thread. Must be cheap and thread-safe.
    func append(_ buffer: AVAudioPCMBuffer)
    /// Set up the engine. Audio appended before this completes is queued, not lost.
    func start() async throws
    func finish() async throws -> String
    func cancel()
}

enum TranscriberFactory {
    static func make(settings: AppSettings) -> Transcriber {
        switch settings.speechEngine {
        case .apple:
            return AppleSpeechTranscriber(locale: settings.locale, vocabulary: settings.vocabularyTerms)
        case .openAICompatible:
            return WhisperAPITranscriber(
                baseURL: settings.speechAPIBaseURL,
                model: settings.speechAPIModel,
                apiKey: settings.speechAPIKey,
                language: settings.localeIdentifier.isEmpty ? nil : settings.locale.language.languageCode?.identifier,
                prompt: settings.vocabularyTerms.joined(separator: ", ")
            )
        }
    }
}

extension AppSettings {
    /// Dictionary entries as plain spellings (the written side of any "spoken -> written" rule).
    var vocabularyTerms: [String] {
        dictionary.compactMap { entry in
            let written = DictionaryRule(entry)?.written ?? entry
            let trimmed = written.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : trimmed
        }
    }
}
