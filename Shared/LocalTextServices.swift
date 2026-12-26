import Foundation
import UIKit
import SwiftUI
#if canImport(Translation)
import Translation
#endif

// MARK: - Offline RU/EN dictionary suggestions (never performs automatic replacement)

@MainActor
final class NOVADictionaryService {
    private let checker = UITextChecker()
    private var lexiconEntries: [String] = []
    private var prefixIndexes: [NOVALanguage: [String: [String]]] = [:]
    private var attemptedIndexLoads = Set<NOVALanguage>()
    private var learnedWords: [NOVALanguage: [String: Int]] = [:]
    private let learnedWordsKey = "deeper.keyboard.learned.words.v1"
    private let defaults = UserDefaults(suiteName: NOVAClipboardStore.appGroup) ?? .standard

    func loadLexicon(from controller: UIInputViewController) {
        controller.requestSupplementaryLexicon { [weak self] lexicon in
            let entries = lexicon.entries.map(\\.userInput)
            DispatchQueue.main.async {
                self?.lexiconEntries = entries
            }
        }
    }

    /// The bundled frequency index is loaded on first use, one language at a time.
    /// No network request or automatic replacement is performed.
    func suggestions(for prefix: String, language: NOVALanguage, maximum: Int = 3) -> [String] {
        let normalizedPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedPrefix.isEmpty else { return topSuggestions(for: language, maximum: maximum) }

        loadPrefixIndexIfNeeded(for: language)
        let learned = learnedWordsForLanguage(language)
            .filter { $0.key.hasPrefix(normalizedPrefix) }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map(\\.key)

        let frequencyCandidates: [String]
        if normalizedPrefix.count >= 2 {
            let key = String(normalizedPrefix.prefix(2))
            frequencyCandidates = (prefixIndexes[language]?[key] ?? [])
                .filter { $0.hasPrefix(normalizedPrefix) }
        } else {
            frequencyCandidates = []
        }

        let nsText = normalizedPrefix as NSString
        let range = NSRange(location: 0, length: nsText.length)
        let completions = checker.completions(
            forPartialWordRange: range,
            in: normalizedPrefix,
            language: language.localeIdentifier
        ) ?? []

        let fromLexicon = lexiconEntries.filter {
            $0.lowercased().hasPrefix(normalizedPrefix) &&
            $0.caseInsensitiveCompare(normalizedPrefix) != .orderedSame
        }

        var seen = Set<String>()
        return (learned + frequencyCandidates + completions + fromLexicon)
            .filter { $0.lowercased().hasPrefix(normalizedPrefix) }
            .filter { $0.caseInsensitiveCompare(normalizedPrefix) != .orderedSame }
            .filter { seen.insert($0.lowercased()).inserted }
            .prefix(maximum)
            .map { $0 }
    }

    /// Uses the top-frequency entries shipped in the same offline index.
    func topSuggestions(for language: NOVALanguage, maximum: Int = 3) -> [String] {
        loadPrefixIndexIfNeeded(for: language)
        return Array((prefixIndexes[language]?["_top"] ?? []).prefix(maximum))
    }

    /// Learns only words the user explicitly accepts or commits with a separator.
    /// Counts remain in the keyboard's App Group and never leave the device.
    func learn(_ word: String, language: NOVALanguage) {
        let normalized = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalized.count >= 2,
              normalized.rangeOfCharacter(from: CharacterSet.letters.inverted) == nil else { return }

        var words = learnedWordsForLanguage(language)
        words[normalized, default: 0] += 1
        learnedWords[language] = words

        var stored = defaults.dictionary(forKey: learnedWordsKey) as? [String: [String: Int]] ?? [:]
        stored[language.rawValue] = words
        defaults.set(stored, forKey: learnedWordsKey)
    }

    private func learnedWordsForLanguage(_ language: NOVALanguage) -> [String: Int] {
        if let cached = learnedWords[language] { return cached }
        let stored = defaults.dictionary(forKey: learnedWordsKey) as? [String: [String: Int]] ?? [:]
        let words = stored[language.rawValue] ?? [:]
        learnedWords[language] = words
        return words
    }

    private func loadPrefixIndexIfNeeded(for language: NOVALanguage) {
        guard !attemptedIndexLoads.contains(language) else { return }
        attemptedIndexLoads.insert(language)

        let code = language == .russian ? "ru" : "en"
        let resource = "\\(code)_prefix_index"
        let url = Bundle.main.url(forResource: resource, withExtension: "json", subdirectory: "Dictionary")
            ?? Bundle.main.url(forResource: resource, withExtension: "json")
        guard let url,
              let data = try? Data(contentsOf: url),
              let index = try? JSONDecoder().decode([String: [String]].self, from: data) else {
            NSLog("Deeper: offline \\(code) suggestion index is missing or invalid.")
            return
        }
        prefixIndexes[language] = index
    }
}

#if canImport(Translation)
/// Invisible SwiftUI host used only to obtain TranslationSession through the
/// supported `.translationTask` lifecycle. This keeps the translator inside
/// the keyboard extension and avoids constructing TranslationSession directly.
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
