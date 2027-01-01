import Foundation

struct HistoryEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var date: Date
    var raw: String
    var text: String
    var appName: String
    var isCommand: Bool
    var seconds: Double

    var wordCount: Int { text.split(whereSeparator: \.isWhitespace).count }
}

/// Recent dictations, kept on disk so nothing you said is ever lost to a failed paste.
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()
    private static let limit = 500

    @Published private(set) var entries: [HistoryEntry] = []

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WeFlow", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            entries = saved
        }
    }

    var totalWords: Int { entries.reduce(0) { $0 + $1.wordCount } }

    /// Minutes saved versus typing at 45 wpm, given the time actually spent speaking.
    var minutesSaved: Double {
        let typingMinutes = Double(totalWords) / 45
        let speakingMinutes = entries.reduce(0) { $0 + $1.seconds } / 60
        return max(0, typingMinutes - speakingMinutes)
    }

    func add(_ entry: HistoryEntry) {
        guard AppSettings.shared.keepHistory else { return }
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        persist()
    }

    func delete(_ entry: HistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        persist()
    }

    func clear() {
        entries.removeAll()
        persist()
    }

    private func persist() {
        let snapshot = entries
        let url = fileURL
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
