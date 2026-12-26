import Foundation

/// Ranks menu bar items against what the user typed.
enum ItemSearch {
    /// Best match first; equal matches keep their order. An empty query keeps everything.
    static func rank<T>(_ query: String, in candidates: [T], names: (T) -> [String]) -> [T] {
        let words = normalize(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return candidates }
        return candidates.enumerated()
            .compactMap { offset, candidate -> (Int, Int, T)? in
                let texts = names(candidate).map(normalize)
                var total = 0
                for word in words {
                    guard let best = texts.compactMap({ score(word, in: $0) }).max() else { return nil }
                    total += best
                }
                return (total, offset, candidate)
            }
            .sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }
            .map(\.2)
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Start of the text, start of a word, anywhere inside, or its letters in order ("dkr" → Docker).
    private static func score(_ word: String, in text: String) -> Int? {
        if text.hasPrefix(word) { return 4 }
        if text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(word) }) { return 3 }
        if text.contains(word) { return 2 }
        guard word.count > 1, text.first == word.first else { return nil }
        var rest = Substring(text)
        for character in word {
            guard let at = rest.firstIndex(of: character) else { return nil }
            rest = rest[rest.index(after: at)...]
        }
        return 1
    }
}
