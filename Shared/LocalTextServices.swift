import Foundation
import UIKit
import SwiftUI
#if canImport(Translation)
import Translation
#endif

// MARK: - Dictionary suggestions (never performs automatic replacement)

@MainActor
final class NOVADictionaryService {
    private let checker = UITextChecker()
    private var lexiconEntries: [String] = []

    func loadLexicon(from controller: UIInputViewController) {
        controller.requestSupplementaryLexicon { [weak self] lexicon in
            let entries = lexicon.entries.map(\.userInput)
            DispatchQueue.main.async {
                self?.lexiconEntries = entries
            }
        }
    }

    func suggestions(for prefix: String, language: NOVALanguage, maximum: Int = 3) -> [String] {
        let prefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prefix.isEmpty else { return [] }
        let nsText = prefix as NSString
        let range = NSRange(location: 0, length: nsText.length)
        let completions = checker.completions(
            forPartialWordRange: range,
            in: prefix,
            language: language.localeIdentifier
        ) ?? []

        let fromLexicon = lexiconEntries.filter {
            $0.lowercased().hasPrefix(prefix.lowercased()) &&
            $0.caseInsensitiveCompare(prefix) != .orderedSame
        }
        var seen = Set<String>()
        return (completions + fromLexicon)
            .filter { $0.lowercased().hasPrefix(prefix.lowercased()) }
            .filter { seen.insert($0.lowercased()).inserted }
            .prefix(maximum)
            .map { $0 }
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
