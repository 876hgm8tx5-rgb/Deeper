import Foundation
import UIKit
import SwiftUI
#if canImport(Translation)
import Translation
#endif

// MARK: - Offline RU/EN dictionary and local personalization

/// Combines Apple's on-device spell lexicon, bundled word-frequency lists,
/// and words/bigrams learned locally as the user types. No text is uploaded.
@MainActor
final class NOVADictionaryService {
    private let checker = UITextChecker()
    private let defaults = UserDefaults(suiteName: NOVAClipboardStore.appGroup) ?? .standard

    private var lexiconEntries: [String] = []
    private var predictionWords: [NOVALanguage: [String]] = [:]
    private var oneLetterIndex: [NOVALanguage: [String: [String]]] = [:]
    private var twoLetterIndex: [NOVALanguage: [String: [String]]] = [:]
    private var learnedFrequency: [String: [String: Int]] = [:]
    private var learnedBigrams: [String: [String: [String: Int]]] = [:]
    private var didLoadWordlists = false

    private let learnedFrequencyKey = "deeper.dictionary.learned-frequency.v1"
    private let learnedBigramsKey = "deeper.dictionary.learned-bigrams.v1"
    private let maximumLearnedWords = 8_000
    private let maximumLearnedContexts = 2_500
    private let maximumWordsPerContext = 24

    init() {
        learnedFrequency = defaults.dictionary(forKey: learnedFrequencyKey) as? [String: [String: Int]] ?? [:]
        learnedBigrams = defaults.dictionary(forKey: learnedBigramsKey) as? [String: [String: [String: Int]]] ?? [:]
    }

    func loadLexicon(from controller: UIInputViewController, onLoaded: (@MainActor () -> Void)? = nil) {
        loadBundledWordlistsIfNeeded()
        controller.requestSupplementaryLexicon { [weak self] lexicon in
            DispatchQueue.main.async {
                guard let self else { return }
                self.lexiconEntries = lexicon.entries.map(\.userInput)
                onLoaded?()
            }
        }
    }

    func suggestions(for prefix: String, language: NOVALanguage, after previousWord: String? = nil, maximum: Int = 3) -> [String] {
        let normalizedPrefix = normalize(prefix)
        guard !normalizedPrefix.isEmpty else {
            return predictions(language: language, after: previousWord, maximum: maximum)
        }

        var scores: [String: Int] = [:]
        var originalSpellings: [String: String] = [:]

        func add(_ candidate: String, score: Int) {
            let word = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { return }
            let key = normalize(word)
            guard key.hasPrefix(normalizedPrefix), key != normalizedPrefix else { return }
            if score > (scores[key] ?? Int.min) {
                scores[key] = score
                originalSpellings[key] = word
            }
        }

        let learned = learnedFrequency[language.rawValue] ?? [:]
        let learnedMatches = learned
            .filter { $0.key.hasPrefix(normalizedPrefix) }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
        for (rank, item) in learnedMatches.prefix(32).enumerated() {
            add(item.key, score: 1_300 + min(item.value, 500) * 2 - rank)
        }

        let nsText = prefix as NSString
        let range = NSRange(location: 0, length: nsText.length)
        let systemCompletions = checker.completions(
            forPartialWordRange: range,
            in: prefix,
            language: language.localeIdentifier
        ) ?? []
        for (rank, word) in systemCompletions.prefix(24).enumerated() {
            add(word, score: 1_100 - rank * 3)
        }

        for (rank, word) in lexiconEntries
            .filter({ normalize($0).hasPrefix(normalizedPrefix) })
            .prefix(32).enumerated() {
            add(word, score: 1_000 - rank * 2)
        }

        for (rank, word) in bundledCompletions(for: normalizedPrefix, language: language, maximum: 32).enumerated() {
            add(word, score: 900 - rank)
        }

        return scores.keys
            .sorted {
                let left = scores[$0] ?? 0
                let right = scores[$1] ?? 0
                return left == right ? $0 < $1 : left > right
            }
            .prefix(maximum)
            .compactMap { originalSpellings[$0] }
            .map { applyTypedCase(to: $0, prefix: prefix) }
    }

    func recordTrailingWord(in text: String, language: NOVALanguage) {
        guard let lastScalar = text.unicodeScalars.last,
              CharacterSet.letters.union(.nonBaseCharacters).contains(lastScalar) else { return }
        let words = tokenize(text)
        guard let word = words.last else { return }
        let previous = words.count > 1 ? words[words.count - 2] : nil
        recordCommittedWord(word, after: previous, language: language)
    }

    func recordAcceptedSuggestion(_ word: String, in context: String, replacingCurrentPrefix: Bool, language: NOVALanguage) {
        let words = tokenize(context)
        let previous: String?
        if replacingCurrentPrefix {
            previous = words.count > 1 ? words[words.count - 2] : nil
        } else {
            previous = words.last
        }
        recordCommittedWord(word, after: previous, language: language)
    }

    func previousWord(in text: String) -> String? {
        tokenize(text).last
    }

    private func predictions(language: NOVALanguage, after previousWord: String?, maximum: Int) -> [String] {
        let languageKey = language.rawValue
        if let previous = previousWord.map(normalize), !previous.isEmpty,
           let next = learnedBigrams[languageKey]?[previous], !next.isEmpty {
            let values = next.sorted {
                $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
            }.prefix(maximum).map(\.key)
            if !values.isEmpty { return values }
        }

        let learned = learnedFrequency[languageKey] ?? [:]
        let learnedTop = learned.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.prefix(maximum).map(\.key)
        if learnedTop.count == maximum { return learnedTop }

        let common = predictionWords[language] ?? []
        let merged = learnedTop + common.filter { !learnedTop.contains($0) }
        return Array(merged.prefix(maximum))
    }

    private func recordCommittedWord(_ rawWord: String, after rawPrevious: String?, language: NOVALanguage) {
        let word = normalize(rawWord)
        guard !word.isEmpty, word.count <= 36 else { return }
        let languageKey = language.rawValue

        var words = learnedFrequency[languageKey] ?? [:]
        words[word, default: 0] += 1
        if words.count > maximumLearnedWords {
            let retained = words.sorted {
                $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
            }.prefix(maximumLearnedWords - 1_000)
            words = Dictionary(retained.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        learnedFrequency[languageKey] = words
        defaults.set(learnedFrequency, forKey: learnedFrequencyKey)

        guard let rawPrevious else { return }
        let previous = normalize(rawPrevious)
        guard !previous.isEmpty, previous != word else { return }

        var contexts = learnedBigrams[languageKey] ?? [:]
        var next = contexts[previous] ?? [:]
        next[word, default: 0] += 1
        if next.count > maximumWordsPerContext {
            let retained = next.sorted {
                $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
            }.prefix(maximumWordsPerContext)
            next = Dictionary(retained.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        contexts[previous] = next

        if contexts.count > maximumLearnedContexts {
            let retained = contexts.sorted {
                $0.value.values.reduce(0, +) > $1.value.values.reduce(0, +)
            }.prefix(maximumLearnedContexts)
            contexts = Dictionary(retained.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        learnedBigrams[languageKey] = contexts
        defaults.set(learnedBigrams, forKey: learnedBigramsKey)
    }

    private func loadBundledWordlistsIfNeeded() {
        guard !didLoadWordlists else { return }
        didLoadWordlists = true

        for language in NOVALanguage.allCases {
            let resourceName = language == .russian ? "ru_frequency" : "en_frequency"
            guard let url = Bundle.main.url(forResource: resourceName, withExtension: "txt"),
                  let contents = try? String(contentsOf: url, encoding: .utf8) else {
                predictionWords[language] = []
                continue
            }
            let words = contents.split(whereSeparator: \.isNewline).map(String.init)
            predictionWords[language] = Array(words.prefix(3))

            var firstIndex: [String: [String]] = [:]
            var secondIndex: [String: [String]] = [:]
            for word in words {
                let characters = Array(word)
                guard let first = characters.first else { continue }
                let firstKey = String(first)
                if firstIndex[firstKey, default: []].count < 64 {
                    firstIndex[firstKey, default: []].append(word)
                }
                if characters.count >= 2 {
                    let secondKey = String(characters.prefix(2))
                    secondIndex[secondKey, default: []].append(word)
                }
            }
            oneLetterIndex[language] = firstIndex
            twoLetterIndex[language] = secondIndex
        }
    }

    private func bundledCompletions(for prefix: String, language: NOVALanguage, maximum: Int) -> [String] {
        let candidates = prefix.count == 1
            ? (oneLetterIndex[language]?[prefix] ?? [])
            : (twoLetterIndex[language]?[String(prefix.prefix(2))] ?? [])
        return candidates.filter { $0.hasPrefix(prefix) }.prefix(maximum).map { $0 }
    }

    private func tokenize(_ text: String) -> [String] {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        return Self.wordRegex.matches(in: text, range: range)
            .map { normalize(ns.substring(with: $0.range)) }
            .filter { !$0.isEmpty }
    }

    private func normalize(_ word: String) -> String {
        word.precomposedStringWithCanonicalMapping.lowercased()
    }

    private func applyTypedCase(to word: String, prefix: String) -> String {
        guard let first = prefix.first, first.isUppercase else { return word }
        if prefix == prefix.uppercased() { return word.uppercased() }
        return word.prefix(1).uppercased() + word.dropFirst()
    }

    private static let wordRegex = try! NSRegularExpression(
        pattern: "[\\p{L}][\\p{L}\\p{M}'’\\-]*",
        options: []
    )
}

#if canImport(Translation)
/// Invisible SwiftUI host used only to obtain TranslationSession through the
/// supported translationTask lifecycle. It keeps the translator in the extension.
@available(iOS 18.0, *)
@MainActor
struct NOVATranslationTaskHost: View {
    let text: String
    let onComplete: @MainActor (String?, String?) -> Void

    @State private var configuration: TranslationSession.Configuration
    @State private var didStart = false

    init(
        text: String,
        sourceIdentifier: String,
        targetIdentifier: String,
        onComplete: @escaping @MainActor (String?, String?) -> Void
    ) {
        self.text = text
        self.onComplete = onComplete
        _configuration = State(initialValue: TranslationSession.Configuration(
            source: Locale.Language(identifier: sourceIdentifier),
            target: Locale.Language(identifier: targetIdentifier)
        ))
    }

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .accessibilityHidden(true)
            .translationTask(configuration) { session in
                guard !didStart else { return }
                didStart = true
                do {
                    let response = try await session.translate(text)
                    onComplete(response.targetText, nil)
                } catch {
                    onComplete(nil, error.localizedDescription)
                }
            }
    }
}
#endif
