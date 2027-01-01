import Foundation

/// A dictionary entry: either a plain spelling ("WeFlow") or a rewrite rule ("we flow -> WeFlow").
struct DictionaryRule {
    var spoken: String?
    var written: String

    init?(_ entry: String) {
        let parts = entry.components(separatedBy: "->").count == 2
            ? entry.components(separatedBy: "->")
            : entry.components(separatedBy: "→")
        if parts.count == 2 {
            let spoken = parts[0].trimmingCharacters(in: .whitespaces)
            let written = parts[1].trimmingCharacters(in: .whitespaces)
            guard !spoken.isEmpty, !written.isEmpty else { return nil }
            self.spoken = spoken
            self.written = written
        } else {
            let written = entry.trimmingCharacters(in: .whitespaces)
            guard !written.isEmpty else { return nil }
            self.written = written
        }
    }
}

/// Deterministic text transforms that run with or without an AI model.
enum TextRules {
    // MARK: - Basic cleanup (used when AI polish is off or fails)

    static func basicCleanup(_ text: String) -> String {
        var t = text
        t = replace(t, #"(?i),?\s*\bnew paragraph\b[,.]?\s*"#, "\n\n")
        t = replace(t, #"(?i),?\s*\bnew line\b[,.]?\s*"#, "\n")
        t = replace(t, #"(?i)(?:,\s*)?\b(?:u+m+|u+h+|uhm+|a+h+|erm+|hmm+|mhm+)\b[,.]?"#, "")
        t = replace(t, #"[ \t]+([,.!?;:])"#, "$1")
        t = replace(t, #"([,;:])(?:\s*[,;:])+"#, "$1")
        t = replace(t, #",\s*([.!?])"#, "$1")
        t = replace(t, #"[ \t]{2,}"#, " ")
        t = replace(t, #"[ \t]*\n[ \t]*"#, "\n")
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        t = replace(t, #"^[,.;:]\s*"#, "")
        return capitalizeLineStarts(t)
    }

    // MARK: - Dictionary and snippets

    static func applyDictionary(_ text: String, entries: [String]) -> String {
        var t = text
        for rule in entries.compactMap(DictionaryRule.init) {
            if let spoken = rule.spoken {
                t = replaceWord(t, spoken, with: rule.written)
            } else if hasDistinctiveCasing(rule.written) {
                // "weflow" / "We Flow" → "WeFlow"; only for terms whose casing can't be a normal word.
                t = replaceWord(t, rule.written, with: rule.written)
            }
        }
        return t
    }

    static func expandSnippets(_ text: String, snippets: [Snippet]) -> String {
        var t = text
        for snippet in snippets {
            let trigger = snippet.trigger.trimmingCharacters(in: .whitespaces)
            guard !trigger.isEmpty, !snippet.expansion.isEmpty else { continue }
            let words = trigger.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
            let core = words.joined(separator: #"[\s,]+"#)
            // The whole dictation was just the trigger (plus whatever punctuation got added): use the expansion as is.
            if t.range(of: #"(?i)^\s*"# + core + #"[.!?]?\s*$"#, options: .regularExpression) != nil {
                t = snippet.expansion
                continue
            }
            t = replace(t, #"(?i)(?<![\w])"# + core + #"(?![\w])"#, NSRegularExpression.escapedTemplate(for: snippet.expansion))
        }
        return t
    }

    // MARK: - Model output

    /// Strips wrappers a model sometimes adds despite instructions: reasoning tags, XML tags, quotes.
    static func sanitizeModelOutput(_ output: String, source: String) -> String {
        var t = replace(output, #"(?s)<think>.*?</think>"#, "")
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        t = replace(t, #"^<(transcript|text|output|result)>\s*([\s\S]*?)\s*</\1>$"#, "$2")
        let quotes: [(Character, Character)] = [("\"", "\""), ("“", "”"), ("'", "'")]
        for (open, close) in quotes where t.count > 1 && t.first == open && t.last == close {
            if source.trimmingCharacters(in: .whitespaces).first != open {
                t = String(t.dropFirst().dropLast())
            }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func finalize(_ text: String, trailingSpace: Bool) -> String {
        guard trailingSpace, let last = text.last, !last.isWhitespace else { return text }
        return text + " "
    }

    // MARK: - Helpers

    static func replace(_ text: String, _ pattern: String, _ template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    private static func replaceWord(_ text: String, _ phrase: String, with replacement: String) -> String {
        // Match the phrase case-insensitively, tolerating "We Flow" / "we-flow" for "WeFlow"-style terms.
        let letters = phrase.split(separator: " ").map { word in
            word.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[\s-]?"#)
        }
        let pattern = #"(?i)(?<![\w])"# + letters.joined(separator: #"\s+"#) + #"(?![\w])"#
        return replace(text, pattern, NSRegularExpression.escapedTemplate(for: replacement))
    }

    private static func hasDistinctiveCasing(_ term: String) -> Bool {
        let rest = term.dropFirst()
        return rest.contains(where: \.isUppercase) || term.contains(where: \.isNumber) || term.first?.isLowercase == true
    }

    /// Capitalizes the first letter of each line and sentence.
    private static func capitalizeLineStarts(_ text: String) -> String {
        var result = ""
        var capitalizeNext = true
        for ch in text {
            if capitalizeNext, ch.isLetter {
                result += ch.uppercased()
                capitalizeNext = false
            } else {
                result.append(ch)
                if ch == "\n" || ".!?".contains(ch) { capitalizeNext = true } else if !ch.isWhitespace { capitalizeNext = false }
            }
        }
        return result
    }
}
