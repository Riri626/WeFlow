import AVFoundation

enum WhisperAPIError: LocalizedError {
    case badURL
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "Speech API URL is invalid"
        case .http(let code, let body): return "Speech API error \(code): \(body.prefix(160))"
        }
    }
}

/// Records 16 kHz mono audio, then posts it to any OpenAI-compatible `/audio/transcriptions` endpoint
/// (OpenAI, Groq, or a local server such as speaches / whisper.cpp).
final class WhisperAPITranscriber: Transcriber {
    private static let sampleRate = 16_000

    private let baseURL: String
    private let model: String
    private let apiKey: String
    private let language: String?
    private let prompt: String

    private let lock = NSLock()
    private var samples: [Float] = []
    private let converter = StreamingConverter(
        outputFormat: AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate), channels: 1, interleaved: false)!
    )
    private var cancelled = false

    init(baseURL: String, model: String, apiKey: String, language: String?, prompt: String) {
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
        self.language = language
        self.prompt = prompt
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let converted = converter.convert(buffer), let channel = converted.floatChannelData?[0] else { return }
        samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(converted.frameLength)))
    }

    func start() async throws {}

    func finish() async throws -> String {
        let audio = lock.withLock { samples }
        guard !cancelled, audio.count > Self.sampleRate / 4 else { return "" }

        let trimmedBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: trimmedBase + "/audio/transcriptions") else { throw WhisperAPIError.badURL }

        let boundary = "WeFlow-\(UUID().uuidString)"
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }

        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
        }
        field("model", model)
        field("response_format", "json")
        field("temperature", "0")
        if let language { field("language", language) }
        if !prompt.isEmpty { field("prompt", prompt) }
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"dictation.wav\"\r\nContent-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(WAV.encode(samples: audio, sampleRate: Self.sampleRate))
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw WhisperAPIError.http(status, String(decoding: data, as: UTF8.self))
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (json?["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func cancel() {
        cancelled = true
    }
}
