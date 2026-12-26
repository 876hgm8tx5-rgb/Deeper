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

/// The grammar operation is invoked only after the user taps the wand.
/// Russian uses the bundled SAGE encoder/decoder; English uses the bundled
/// Loke ONNX model. Both execute locally inside the keyboard extension.
@MainActor
final class NOVAOfflineProofreader {
    private let checker = UITextChecker()

    func proofread(_ input: String, language: NOVALanguage, thorough: Bool = false) async -> NOVAProofreadingResult {
        let boundedInput = String(input.prefix(3_000))
        do {
            var modelText: String
            if language == .russian {
                modelText = try await NOVASageRussianModel.shared.correct(boundedInput)
                await NOVASageRussianModel.shared.unload()
                modelText = conservativeRussianGuard(original: boundedInput, candidate: modelText)
            } else {
                modelText = try await NOVACompactGECModel.shared.correct(
                    boundedInput,
                    preferredLanguage: language
                )
                await NOVACompactGECModel.shared.unload()
            }

            // The model is the first pass, not the only pass. Apply deterministic,
            // high-confidence grammar rules and Apple's on-device spell checker on every tap.
            var corrected = modelText
            // "Improve" only raises the local correction budget; no network service is used.
            corrected = NOVAOfflineGrammarRules.correct(corrected, language: language)
            corrected = applyLocalSpelling(to: corrected, language: language, thorough: thorough)
            corrected = NOVAOfflineGrammarRules.correct(corrected, language: language)
            return NOVAProofreadingResult(
                original: boundedInput,
                corrected: corrected,
                engineLabel: thorough
                    ? "Текст обработан · SAGE RU / ONNX EN · дополнительная офлайн-проверка"
                    : "Текст обработан · Deeper Offline · SAGE RU / ONNX EN"
            )
        } catch {
            NSLog("Deeper proofreader fallback: %@", error.localizedDescription)
            await NOVACompactGECModel.shared.unload()
            await NOVASageRussianModel.shared.unload()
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

    /// SAGE is trained for Russian dictation. Reject content insertions/deletions and
    /// unrelated word substitutions; allow punctuation, casing, spelling fixes and
    /// close inflection changes only.
    private func conservativeRussianGuard(original: String, candidate: String) -> String {
        let oldWords = Self.words(in: original)
        let newWords = Self.words(in: candidate)
        guard !oldWords.isEmpty, !newWords.isEmpty,
              abs(oldWords.count - newWords.count) <= 2,
              oldWords.count * newWords.count <= 250_000 else {
            return original
        }

        for (oldGroup, newGroup) in Self.replacementGroups(oldWords: oldWords, newWords: newWords) {
            guard !oldGroup.isEmpty, !newGroup.isEmpty else { return original }
            let oldJoined = oldGroup.joined().lowercased()
            let newJoined = newGroup.joined().lowercased()
            if oldJoined == newJoined { continue }

            let distance = Self.editDistance(oldJoined, newJoined)
            let prefix = Self.commonPrefixLength(oldJoined, newJoined)
            let oldIsMisspelled = isMisspelledRussian(oldJoined)
            let newIsMisspelled = isMisspelledRussian(newJoined)

            if oldIsMisspelled && !newIsMisspelled && distance <= 2 {
                continue
            }
            if prefix >= 4 && distance <= 2 {
                continue
            }
            return original
        }

        return Self.preserveOriginalFinalMark(original: original, candidate: candidate)
    }

    private func isMisspelledRussian(_ word: String) -> Bool {
        guard !word.isEmpty else { return false }
        let ns = word as NSString
        let range = NSRange(location: 0, length: ns.length)
        return checker.rangeOfMisspelledWord(
            in: word,
            range: range,
            startingAt: 0,
            wrap: false,
            language: "ru_RU"
        ).location != NSNotFound
    }

    private static func words(in text: String) -> [String] {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: #"[\\p{L}\\p{N}]+"#) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }
    }

    private static func replacementGroups(
        oldWords: [String],
        newWords: [String]
    ) -> [([String], [String])] {
        let rows = oldWords.count + 1
        let columns = newWords.count + 1
        var lcs = Array(repeating: 0, count: rows * columns)

        for i in stride(from: oldWords.count - 1, through: 0, by: -1) {
            for j in stride(from: newWords.count - 1, through: 0, by: -1) {
                let index = i * columns + j
                if oldWords[i].lowercased() == newWords[j].lowercased() {
                    lcs[index] = 1 + lcs[(i + 1) * columns + j + 1]
                } else {
                    lcs[index] = max(lcs[(i + 1) * columns + j], lcs[i * columns + j + 1])
                }
            }
        }

        var groups: [([String], [String])] = []
        var oldBuffer: [String] = []
        var newBuffer: [String] = []
        var i = 0
        var j = 0

        while i < oldWords.count && j < newWords.count {
            if oldWords[i].lowercased() == newWords[j].lowercased() {
                if !oldBuffer.isEmpty || !newBuffer.isEmpty {
                    groups.append((oldBuffer, newBuffer))
                    oldBuffer.removeAll(keepingCapacity: true)
                    newBuffer.removeAll(keepingCapacity: true)
                }
                i += 1
                j += 1
            } else if lcs[(i + 1) * columns + j] >= lcs[i * columns + j + 1] {
                oldBuffer.append(oldWords[i])
                i += 1
            } else {
                newBuffer.append(newWords[j])
                j += 1
            }
        }

        while i < oldWords.count {
            oldBuffer.append(oldWords[i])
            i += 1
        }
        while j < newWords.count {
            newBuffer.append(newWords[j])
            j += 1
        }
        if !oldBuffer.isEmpty || !newBuffer.isEmpty {
            groups.append((oldBuffer, newBuffer))
        }
        return groups
    }

    private static func commonPrefixLength(_ lhs: String, _ rhs: String) -> Int {
        var count = 0
        for (left, right) in zip(lhs, rhs) {
            guard left == right else { break }
            count += 1
        }
        return count
    }

    private static func preserveOriginalFinalMark(original: String, candidate: String) -> String {
        let originalTrimmed = original.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let originalMark = originalTrimmed.last,
              ".!?…".contains(originalMark) else { return candidate }

        let trailing = String(candidate.reversed().prefix { $0.isWhitespace }.reversed())
        let candidateCore = String(candidate.dropLast(trailing.count))
        guard let candidateMark = candidateCore.last,
              ".!?…".contains(candidateMark) else {
            return candidateCore + String(originalMark) + trailing
        }
        guard candidateMark != originalMark else { return candidate }
        return String(candidateCore.dropLast()) + String(originalMark) + trailing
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
