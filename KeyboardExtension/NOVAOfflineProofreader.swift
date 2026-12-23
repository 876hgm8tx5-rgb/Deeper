import UIKit

struct NOVAProofreadingResult {
    let original: String
    let corrected: String
    let engineLabel: String

    var hasChanges: Bool {
        original != corrected
    }

    /// Word- and punctuation-level diff. Unlike a single common-prefix/common-
    /// suffix range, this highlights separate edits independently.
    var highlightedText: NSAttributedString {
        let base = NSMutableAttributedString(string: corrected, attributes: [
            .font: UIFont.systemFont(ofSize: 20),
            .foregroundColor: UIColor.white
        ])
        guard hasChanges else { return base }

        let oldTokens = Self.diffTokens(original)
        let newTokens = Self.diffTokens(corrected)
        guard oldTokens.count * newTokens.count <= 600_000 else {
            Self.highlightSingleChangedRegion(original: original, corrected: corrected, in: base)
            return base
        }

        let rows = oldTokens.count + 1
        let columns = newTokens.count + 1
        var lcs = Array(repeating: 0, count: rows * columns)
        if !oldTokens.isEmpty, !newTokens.isEmpty {
            for i in stride(from: oldTokens.count - 1, through: 0, by: -1) {
                for j in stride(from: newTokens.count - 1, through: 0, by: -1) {
                    let index = i * columns + j
                    if oldTokens[i].text == newTokens[j].text {
                        lcs[index] = 1 + lcs[(i + 1) * columns + j + 1]
                    } else {
                        lcs[index] = max(lcs[(i + 1) * columns + j], lcs[i * columns + j + 1])
                    }
                }
            }
        }

        var unchangedNewIndexes = Set<Int>()
        var i = 0
        var j = 0
        while i < oldTokens.count && j < newTokens.count {
            if oldTokens[i].text == newTokens[j].text {
                unchangedNewIndexes.insert(j)
                i += 1
                j += 1
            } else if lcs[(i + 1) * columns + j] >= lcs[i * columns + j + 1] {
                i += 1
            } else {
                j += 1
            }
        }

        let highlightColor = UIColor(red: 0.18, green: 0.43, blue: 0.34, alpha: 0.96)
        for (index, token) in newTokens.enumerated() where !unchangedNewIndexes.contains(index) {
            guard !token.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  token.range.location != NSNotFound,
                  NSMaxRange(token.range) <= base.length else { continue }
            base.addAttributes([
                .backgroundColor: highlightColor,
                .foregroundColor: UIColor.white
            ], range: token.range)
        }
        return base
    }

    private static func diffTokens(_ text: String) -> [(text: String, range: NSRange)] {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: #"[\p{L}\p{N}]+|[^\s\p{L}\p{N}]+|\s+"#) else {
            return [(text, NSRange(location: 0, length: ns.length))]
        }
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            (ns.substring(with: $0.range), $0.range)
        }
    }

    private static func highlightSingleChangedRegion(original: String, corrected: String, in base: NSMutableAttributedString) {
        let old = Array(original)
        let new = Array(corrected)
        var prefix = 0
        while prefix < min(old.count, new.count), old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        let start = String(new.prefix(prefix)).utf16.count
        let changedCount = new.count - prefix - suffix
        let length = String(new[prefix..<(prefix + changedCount)]).utf16.count
        if length > 0, start + length <= base.length {
            base.addAttribute(.backgroundColor, value: UIColor(red: 0.18, green: 0.43, blue: 0.34, alpha: 0.96), range: NSRange(location: start, length: length))
        }
    }
}

/// The grammar operation is invoked only after the user taps the wand. The
/// bilingual ONNX model is bundled in the keyboard extension and runs locally.
/// No request is sent to the containing app or to a network service.
@MainActor
final class NOVAOfflineProofreader {
    private let checker = UITextChecker()

    func proofread(_ input: String, language: NOVALanguage, thorough: Bool = false) async -> NOVAProofreadingResult {
        let boundedInput = String(input.prefix(3_000))
        do {
            var corrected = try await NOVACompactGECModel.shared.correct(
                boundedInput,
                preferredLanguage: language
            )
            // Do not keep both ONNX sessions resident while the user reviews the
            // result. The next explicit tap reloads them; this lowers the steady-
            // state footprint of the memory-limited keyboard extension.
            await NOVACompactGECModel.shared.unload()

            // The neural model is the first pass, not the only pass. Apply deterministic,
            // high-confidence grammar rules and Apple's on-device spell checker on every tap.
            // "Improve" only raises the local correction budget; no network service is used.
            corrected = NOVAOfflineGrammarRules.correct(corrected, language: language)
            corrected = applyLocalSpelling(to: corrected, language: language, thorough: thorough)
            corrected = NOVAOfflineGrammarRules.correct(corrected, language: language)
            return NOVAProofreadingResult(
                original: boundedInput,
                corrected: corrected,
                engineLabel: thorough
                    ? "Текст обработан · локальная модель + дополнительная офлайн-проверка"
                    : "Текст обработан · Deeper Offline · без интернета"
            )
        } catch {
            NSLog("Deeper proofreader fallback: %@", error.localizedDescription)
            await NOVACompactGECModel.shared.unload()
            var fallback = NOVAOfflineGrammarRules.correct(boundedInput, language: language)
            fallback = applyLocalSpelling(to: fallback, language: language, thorough: thorough)
            fallback = NOVAOfflineGrammarRules.correct(fallback, language: language)
            return NOVAProofreadingResult(
                original: boundedInput,
                corrected: fallback,
                engineLabel: "Резервная офлайн-проверка · без интернета"
            )
        }
    }

    private func applyLocalSpelling(to input: String, language: NOVALanguage, thorough: Bool) -> String {
        let mutable = NSMutableString(string: input)
        var cursor = 0
        var replacements = 0
        let maxReplacements = thorough ? 24 : 12
        while cursor < mutable.length && replacements < maxReplacements {
            let current = mutable as String
            let range = NSRange(location: cursor, length: mutable.length - cursor)
            let misspelled = checker.rangeOfMisspelledWord(
                in: current,
                range: range,
                startingAt: cursor,
                wrap: false,
                language: language.localeIdentifier
            )
            guard misspelled.location != NSNotFound, misspelled.length > 0 else { break }
            let word = mutable.substring(with: misspelled)
            let protected = word.rangeOfCharacter(from: .decimalDigits) != nil
                || word.contains("-") || word.contains("_") || word.contains("/")
                || word.contains("@") || word.contains(".")
            let allCaps = word.count > 1 && word == word.uppercased()
            let guesses = checker.guesses(forWordRange: misspelled, in: current, language: language.localeIdentifier) ?? []
            if !protected, !allCaps, let candidate = guesses.first,
               candidate.caseInsensitiveCompare(word) != .orderedSame,
               Self.editDistance(word.lowercased(), candidate.lowercased()) <= (thorough ? 2 : 1) {
                let replacement = Self.matchCase(candidate, source: word)
                mutable.replaceCharacters(in: misspelled, with: replacement)
                replacements += 1
                cursor = misspelled.location + (replacement as NSString).length
            } else {
                cursor = NSMaxRange(misspelled)
            }
        }
        return mutable as String
    }

    private static func matchCase(_ candidate: String, source: String) -> String {
        if source == source.uppercased() { return candidate.uppercased() }
        if source.first?.isUppercase == true { return candidate.prefix(1).uppercased() + candidate.dropFirst() }
        return candidate
    }

    private static func editDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs), b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [Int](repeating: 0, count: b.count + 1)
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(current[j - 1] + 1, previous[j] + 1, previous[j - 1] + cost)
            }
            previous = current
        }
        return previous[b.count]
    }
}
