import CoreGraphics
import Foundation

/// The key you hold to dictate. Detected from modifier flags, so left/right variants are distinguished.
enum Hotkey: String, CaseIterable, Identifiable {
    case fn, rightOption, rightCommand

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fn: return "fn / 🌐 Globe"
        case .rightOption: return "Right Option ⌥"
        case .rightCommand: return "Right Command ⌘"
        }
    }

    var shortLabel: String {
        switch self {
        case .fn: return "fn"
        case .rightOption: return "right ⌥"
        case .rightCommand: return "right ⌘"
        }
    }

    /// Virtual key codes that report this key (the Globe key reports 179 on some keyboards).
    var keyCodes: Set<Int64> {
        switch self {
        case .fn: return [63, 179]
        case .rightOption: return [61]
        case .rightCommand: return [54]
        }
    }

    func isPressed(_ flags: CGEventFlags) -> Bool {
        switch self {
        case .fn: return flags.contains(.maskSecondaryFn)
        case .rightOption: return flags.rawValue & 0x40 != 0   // NX_DEVICERALTKEYMASK
        case .rightCommand: return flags.rawValue & 0x10 != 0  // NX_DEVICERCMDKEYMASK
        }
    }
}

enum SpeechEngine: String, CaseIterable, Identifiable {
    case apple, openAICompatible
    var id: String { rawValue }
    var label: String {
        switch self {
        case .apple: return "Apple on-device (private, free)"
        case .openAICompatible: return "Whisper API (OpenAI-compatible)"
        }
    }
}

enum PolishProvider: String, CaseIterable, Identifiable {
    case off, anthropic, openAICompatible
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return "Off — basic cleanup only"
        case .anthropic: return "Claude (Anthropic API)"
        case .openAICompatible: return "OpenAI-compatible (Ollama, LM Studio, OpenAI, Groq…)"
        }
    }
}

enum Tone: String, CaseIterable, Identifiable {
    case auto, casual, formal
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Match the app"
        case .casual: return "Always casual"
        case .formal: return "Always polished"
        }
    }
}

enum InsertionMethod: String, CaseIterable, Identifiable {
    case paste, type
    var id: String { rawValue }
    var label: String {
        switch self {
        case .paste: return "Pasting (instant)"
        case .type: return "Typing it out"
        }
    }
}

/// How often WeFlow slips a deliberate typo into the text it inserts, when that's on (see `Typos`).
enum TypoFrequency: String, CaseIterable, Identifiable {
    case rarely, sometimes, often
    var id: String { rawValue }
    var label: String {
        switch self {
        case .rarely: return "Rarely"
        case .sometimes: return "Now and then"
        case .often: return "Often"
        }
    }

    /// The chance that any one eligible word is misspelled. On typical dictations these work out to roughly
    /// 1 in 100, 1 in 35, and 1 in 7 words.
    var rate: Double {
        switch self {
        case .rarely: return 0.015
        case .sometimes: return 0.04
        case .often: return 0.25
        }
    }
}

/// Maps the typing-speed slider (0…1) to words per minute on a log scale, so slow speeds get as much
/// of the track as fast ones. A "word" is the standard 5 characters, so wpm = characters per second × 12.
enum TypingSpeedScale {
    static let minWPM = 30.0
    static let maxWPM = 3600.0

    static func wpm(at position: Double) -> Double {
        let raw = minWPM * pow(maxWPM / minWPM, min(1, max(0, position)))
        let step: Double = raw < 100 ? 5 : raw < 1000 ? 25 : 100
        return min(maxWPM, max(minWPM, (raw / step).rounded() * step))
    }

    static func position(forWPM wpm: Double) -> Double {
        min(1, max(0, log(wpm / minWPM) / log(maxWPM / minWPM)))
    }
}

struct Snippet: Codable, Identifiable, Hashable {
    var id = UUID()
    var trigger: String
    var expansion: String
}

/// All user preferences. Secrets live in the Keychain; everything else in UserDefaults.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults = UserDefaults.standard

    @Published var hotkey: Hotkey { didSet { defaults.set(hotkey.rawValue, forKey: "hotkey") } }
    @Published var localeIdentifier: String { didSet { defaults.set(localeIdentifier, forKey: "localeIdentifier") } }
    @Published var tone: Tone { didSet { defaults.set(tone.rawValue, forKey: "tone") } }
    @Published var insertionMethod: InsertionMethod { didSet { defaults.set(insertionMethod.rawValue, forKey: "insertionMethod") } }
    /// Characters per second for "Typing it out".
    @Published var typingSpeed: Double { didSet { defaults.set(typingSpeed, forKey: "typingSpeed") } }
    @Published var makeTypos: Bool { didSet { defaults.set(makeTypos, forKey: "makeTypos") } }
    @Published var typoFrequency: TypoFrequency { didSet { defaults.set(typoFrequency.rawValue, forKey: "typoFrequency") } }
    @Published var addTrailingSpace: Bool { didSet { defaults.set(addTrailingSpace, forKey: "addTrailingSpace") } }
    @Published var playSounds: Bool { didSet { defaults.set(playSounds, forKey: "playSounds") } }
    @Published var keepHistory: Bool { didSet { defaults.set(keepHistory, forKey: "keepHistory") } }
    @Published var shareAppContext: Bool { didSet { defaults.set(shareAppContext, forKey: "shareAppContext") } }

    @Published var speechEngine: SpeechEngine { didSet { defaults.set(speechEngine.rawValue, forKey: "speechEngine") } }
    @Published var speechAPIBaseURL: String { didSet { defaults.set(speechAPIBaseURL, forKey: "speechAPIBaseURL") } }
    @Published var speechAPIModel: String { didSet { defaults.set(speechAPIModel, forKey: "speechAPIModel") } }
    @Published var speechAPIKey: String { didSet { Keychain.set("speechAPI", speechAPIKey) } }

    @Published var polishProvider: PolishProvider { didSet { defaults.set(polishProvider.rawValue, forKey: "polishProvider") } }
    @Published var anthropicModel: String { didSet { defaults.set(anthropicModel, forKey: "anthropicModel") } }
    @Published var anthropicKey: String { didSet { Keychain.set("anthropic", anthropicKey) } }
    @Published var openAIBaseURL: String { didSet { defaults.set(openAIBaseURL, forKey: "openAIBaseURL") } }
    @Published var openAIModel: String { didSet { defaults.set(openAIModel, forKey: "openAIModel") } }
    @Published var openAIKey: String { didSet { Keychain.set("openAIPolish", openAIKey) } }

    @Published var dictionary: [String] { didSet { save(dictionary, "dictionary") } }
    @Published var snippets: [Snippet] { didSet { save(snippets, "snippets") } }

    private init() {
        let d = UserDefaults.standard
        hotkey = Hotkey(rawValue: d.string(forKey: "hotkey") ?? "") ?? .fn
        localeIdentifier = d.string(forKey: "localeIdentifier") ?? ""
        tone = Tone(rawValue: d.string(forKey: "tone") ?? "") ?? .auto
        insertionMethod = InsertionMethod(rawValue: d.string(forKey: "insertionMethod") ?? "") ?? .paste
        typingSpeed = d.object(forKey: "typingSpeed") as? Double ?? 150
        // Before the on/off switch, "never" was a frequency; any other saved frequency means it was on.
        let savedTypoFrequency = TypoFrequency(rawValue: d.string(forKey: "typoFrequency") ?? "")
        makeTypos = d.object(forKey: "makeTypos") as? Bool ?? (savedTypoFrequency != nil)
        typoFrequency = savedTypoFrequency ?? .sometimes
        addTrailingSpace = d.object(forKey: "addTrailingSpace") as? Bool ?? true
        playSounds = d.object(forKey: "playSounds") as? Bool ?? true
        keepHistory = d.object(forKey: "keepHistory") as? Bool ?? true
        shareAppContext = d.object(forKey: "shareAppContext") as? Bool ?? true

        speechEngine = SpeechEngine(rawValue: d.string(forKey: "speechEngine") ?? "") ?? .apple
        speechAPIBaseURL = d.string(forKey: "speechAPIBaseURL") ?? "https://api.groq.com/openai/v1"
        speechAPIModel = d.string(forKey: "speechAPIModel") ?? "whisper-large-v3-turbo"
        speechAPIKey = Keychain.get("speechAPI")

        polishProvider = PolishProvider(rawValue: d.string(forKey: "polishProvider") ?? "") ?? .anthropic
        anthropicModel = d.string(forKey: "anthropicModel") ?? "claude-opus-5-5"
        anthropicKey = Keychain.get("anthropic")
        openAIBaseURL = d.string(forKey: "openAIBaseURL") ?? "http://localhost:11434/v1"
        openAIModel = d.string(forKey: "openAIModel") ?? "llama3.2"
        openAIKey = Keychain.get("openAIPolish")

        dictionary = Self.load([String].self, "dictionary") ?? ["WeFlow"]
        snippets = Self.load([Snippet].self, "snippets") ?? []
    }

    /// The locale to transcribe in; empty identifier means "follow the system".
    var locale: Locale {
        localeIdentifier.isEmpty ? Locale.current : Locale(identifier: localeIdentifier)
    }

    /// True when an AI provider is selected and has what it needs to run.
    var polishConfigured: Bool {
        switch polishProvider {
        case .off: return false
        case .anthropic: return !anthropicKey.isEmpty
        case .openAICompatible: return !openAIBaseURL.isEmpty && !openAIModel.isEmpty
        }
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
