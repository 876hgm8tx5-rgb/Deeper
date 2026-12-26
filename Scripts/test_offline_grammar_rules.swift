import Foundation

// Minimal language enum for compiling the production, Foundation-only rules file
// independently of UIKit and the keyboard extension.
enum NOVALanguage {
    case russian
    case english
}

struct RuleCase {
    let name: String
    let input: String
    let expected: String
    let language: NOVALanguage
}

@main
struct OfflineGrammarRuleTests {
    static func main() {
        let cases = [
            RuleCase(
                name: "Russian spelling and subordinate-clause comma",
                input: "я незнаю как правелно написать это предложение",
                expected: "Я не знаю, как правильно написать это предложение",
                language: .russian
            ),
            RuleCase(
                name: "Russian greeting punctuation",
                input: "привет как дела",
                expected: "Привет, как дела",
                language: .russian
            ),
            RuleCase(
                name: "Russian fused spelling",
                input: "вообщем я не знаю",
                expected: "В общем я не знаю",
                language: .russian
            ),
            RuleCase(
                name: "English first-person agreement",
                input: "i is happy",
                expected: "I am happy",
                language: .english
            ),
            RuleCase(
                name: "English third-person agreement and article",
                input: "he go to a university",
                expected: "He goes to a university",
                language: .english
            ),
            RuleCase(
                name: "English plural agreement",
                input: "they is ready",
                expected: "They are ready",
                language: .english
            ),
            RuleCase(
                name: "English punctuation spacing",
                input: "hello,world",
                expected: "Hello, world",
                language: .english
            )
        ]

        var failures = 0
        for test in cases {
            let actual = NOVAOfflineGrammarRules.correct(test.input, language: test.language)
            if actual == test.expected {
                print("PASS: \(test.name)")
            } else {
                failures += 1
                fputs("FAIL: \(test.name)\n  expected: \(test.expected)\n  actual:   \(actual)\n", stderr)
            }
        }

        guard failures == 0 else {
            fatalError("\(failures) offline grammar rule test(s) failed.")
        }
        print("All \(cases.count) deterministic offline grammar tests passed.")
    }
}
