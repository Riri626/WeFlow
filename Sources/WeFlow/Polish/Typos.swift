import Foundation

/// Slips the occasional human-looking typo into finished text: two letters swapped ("becuase"), a letter missed
/// ("tomorow") or doubled ("untill"), or the key next door hit instead ("wotk").
///
/// Only ordinary words of four or more Latin letters are touched (lowercase or capitalized, with nothing but
/// quotes, brackets, or punctuation around them), and never their first letter. Acronyms, camelCase names,
/// links, email addresses, @mentions, numbers, contractions, and protected words always come through intact.
enum Typos {
    /// One misspelled word.
    struct Slip {
        /// Where the correctly spelled word sits in the original text.
        var range: Range<String.Index>
        var word: String
        var typo: String
        /// Typing it out only: how many characters go in before the mistake is noticed, backspaced away, and retyped
        /// correctly. Usually a letter or two past the mistake; sometimes the whole typo plus the space after it.
        /// nil leaves the typo in the text.
        var noticedAfter: Int?

        /// The index of the first letter that differs from `word`.
        var firstWrong: Int { zip(typo, word).prefix { $0 == $1 }.count }
    }

    /// The slips for one insertion at the user's chosen frequency, leaving dictionary terms and snippet text alone.
    /// When typing it out, half as many again are made and then fixed with backspace, so the number left in the
    /// text matches the setting either way.
    static func slips(in text: String, settings: AppSettings) -> [Slip] {
        guard settings.makeTypos else { return [] }
        let rate = settings.typoFrequency.rate
        let terms = settings.dictionary.compactMap(DictionaryRule.init).map(\.written) + settings.snippets.map(\.expansion)
        let protected = Set(terms.flatMap { $0.split { !$0.isLetter }.map { $0.lowercased() } })
        var rng = SystemRandomNumberGenerator()
        return slips(in: text, rate: rate, fixedRate: settings.insertionMethod == .type ? rate / 2 : 0,
                     protected: protected, using: &rng)
    }

    /// For each eligible word, `rate` is the chance of a typo that stays and `fixedRate` the chance of one that's
    /// fixed as it's typed. `protected` words are matched case-insensitively.
    static func slips(in text: String, rate: Double, fixedRate: Double = 0, protected: Set<String> = [],
                      using rng: inout some RandomNumberGenerator) -> [Slip] {
        guard rate + fixedRate > 0 else { return [] }
        let protected = Set(protected.map { $0.lowercased() })
        var slips: [Slip] = []
        var previousKept = false
        for match in wordPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range(at: 1), in: text) else { continue }
            let word = String(text[range])
            guard isOrdinary(word), !protected.contains(word.lowercased()) else { continue }
            // Never two left in a row, so the text stays readable even at the highest setting.
            if previousKept {
                previousKept = false
                continue
            }
            let roll = Double.random(in: 0..<1, using: &rng)
            guard roll < rate + fixedRate else { continue }
            let typo = misspell(word, using: &rng)
            guard typo != word else { continue }
            var slip = Slip(range: range, word: word, typo: typo)
            if roll >= rate {
                let afterWord = text[range.upperBound...]
                let punctuation = afterWord.prefix { !$0.isWhitespace }
                // Half the time it's noticed only after the space, but just for typos the same length as the word:
                // if the app autocorrected it when the space went in, the same number of backspaces still lands
                // in the right place.
                if typo.count == word.count, punctuation.count <= 1, punctuation.allSatisfy({ ".,!?;:".contains($0) }),
                   afterWord.dropFirst(punctuation.count).first == " ", Bool.random(using: &rng) {
                    slip.noticedAfter = typo.count + punctuation.count + 1
                } else {
                    // Otherwise on the wrong letter or up to two letters later, before the word ends.
                    let firstWrong = slip.firstWrong
                    slip.noticedAfter = Int.random(in: min(firstWrong + 1, typo.count)...min(firstWrong + 3, typo.count), using: &rng)
                }
            }
            slips.append(slip)
            previousKept = slip.noticedAfter == nil
        }
        return slips
    }

    /// The text as it ends up: typos that stay are in, ones fixed while typing are not.
    static func applying(_ slips: [Slip], to text: String) -> String {
        var result = ""
        var position = text.startIndex
        for slip in slips where slip.noticedAfter == nil {
            result += text[position..<slip.range.lowerBound] + slip.typo
            position = slip.range.upperBound
        }
        return result + text[position...]
    }

    // MARK: - Helpers

    /// A whitespace-delimited token that is a run of 4+ Latin letters, optionally wrapped in quotes, brackets, or punctuation.
    private static let wordPattern = try! NSRegularExpression(pattern: #"(?<!\S)[(\[{"'“‘¿¡]*(\p{Latin}{4,})[.,!?;:…)\]}"'”’]*(?!\S)"#)

    /// All lowercase or capitalized; skips acronyms ("NASA") and names with inner capitals ("WeFlow", "iPhone").
    private static func isOrdinary(_ word: String) -> Bool {
        let rest = word.dropFirst()
        return rest == rest.lowercased()
    }

    private static func misspell(_ word: String, using rng: inout some RandomNumberGenerator) -> String {
        let original = Array(word)
        let n = original.count
        for _ in 0..<5 {
            var letters = original
            switch Double.random(in: 0..<1, using: &rng) {
            case ..<0.35:  // swap two neighboring letters
                let i = Int.random(in: 1...(n - 2), using: &rng)
                letters.swapAt(i, i + 1)
            case ..<0.6:  // miss a letter, preferably one of a double
                let doubles = (1..<(n - 1)).filter { letters[$0] == letters[$0 + 1] }
                letters.remove(at: doubles.randomElement(using: &rng) ?? Int.random(in: 1...(n - 2), using: &rng))
            case ..<0.75:  // double a letter
                let i = Int.random(in: 1...(n - 1), using: &rng)
                letters.insert(letters[i], at: i)
            default:  // hit the key next door
                guard let i = (1..<n).filter({ neighbors[letters[$0]] != nil }).randomElement(using: &rng) else { continue }
                letters[i] = neighbors[letters[i]]!.randomElement(using: &rng)!
            }
            if letters != original { return String(letters) }
        }
        return word
    }

    /// Left and right neighbors on a QWERTY keyboard.
    private static let neighbors: [Character: [Character]] = {
        var map: [Character: [Character]] = [:]
        for row in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map(Array.init) {
            for (i, key) in row.enumerated() {
                map[key] = [i > 0 ? row[i - 1] : nil, i + 1 < row.count ? row[i + 1] : nil].compactMap { $0 }
            }
        }
        return map
    }()
}
