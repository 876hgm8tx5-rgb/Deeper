import Foundation

/// Lightweight, deterministic grammar and punctuation corrections that run in-process.
/// No network requests, downloaded model, or external runtime are used.
enum NOVAOfflineGrammarRules {
    static func correct(_ input: String, language: NOVALanguage) -> String {
        var text = input
        guard !text.isEmpty else { return text }

        text = replace(#"[\t ]+([,.;:!?])"#, in: text, with: "$1")
        text = replace(#"([,;!?])(?=[\p{L}\d])"#, in: text, with: "$1 ")
        text = replace(#"([.!?])([\p{Lu}])"#, in: text, with: "$1 $2")
        text = replace(#"[\t ]{2,}"#, in: text, with: " ")
        text = replace(#"([,;:!?])\1+"#, in: text, with: "$1")
        text = replace(#"(?iu)(?<![\p{L}])([\p{L}]{2,})\s+\1(?![\p{L}])"#, in: text, with: "$1")

        switch language {
        case .russian:
            text = correctRussian(text)
        case .english:
            text = correctEnglish(text)
        }

        text = capitalizeSentenceStarts(text)
        return text
    }

    private static func correctRussian(_ input: String) -> String {
        var text = input

        // High-confidence whole-word fixes for common Russian misspellings that
        // small neural models sometimes leave unchanged.
        let spellingRules: [(String, String)] = [
            (#"(?iu)(?<![\p{L}])незнаю(?![\p{L}])"#, "не знаю"),
            (#"(?iu)(?<![\p{L}])незнаешь(?![\p{L}])"#, "не знаешь"),
            (#"(?iu)(?<![\p{L}])незнает(?![\p{L}])"#, "не знает"),
            (#"(?iu)(?<![\p{L}])правелно(?![\p{L}])"#, "правильно"),
            (#"(?iu)(?<![\p{L}])извените(?![\p{L}])"#, "извините"),
            (#"(?iu)(?<![\p{L}])извеняюсь(?![\p{L}])"#, "извиняюсь"),
            (#"(?iu)(?<![\p{L}])пожалуста(?![\p{L}])"#, "пожалуйста"),
            (#"(?iu)(?<![\p{L}])севодня(?![\p{L}])"#, "сегодня"),
            (#"(?iu)(?<![\p{L}])зделать(?![\p{L}])"#, "сделать"),
            (#"(?iu)(?<![\p{L}])вообщем(?![\p{L}])"#, "в общем")
        ]
        for (pattern, replacement) in spellingRules {
            text = replace(pattern, in: text, with: replacement)
        }

        let phraseRules: [(String, String)] = [
            (#"(?iu)(?<![\p{L}])что\s+то(?![\p{L}])"#, "что-то"),
            (#"(?iu)(?<![\p{L}])кто\s+то(?![\p{L}])"#, "кто-то"),
            (#"(?iu)(?<![\p{L}])где\s+то(?![\p{L}])"#, "где-то"),
            (#"(?iu)(?<![\p{L}])куда\s+то(?![\p{L}])"#, "куда-то"),
            (#"(?iu)(?<![\p{L}])когда\s+нибудь(?![\p{L}])"#, "когда-нибудь"),
            (#"(?iu)(?<![\p{L}])кто\s+нибудь(?![\p{L}])"#, "кто-нибудь"),
            (#"(?iu)(?<![\p{L}])что\s+нибудь(?![\p{L}])"#, "что-нибудь"),
            (#"(?iu)(?<![\p{L}])из\s+за(?![\p{L}])"#, "из-за"),
            (#"(?iu)(?<![\p{L}])из\s+под(?![\p{L}])"#, "из-под"),
            (#"(?iu)(?<![\p{L}])по\s+прежнему(?![\p{L}])"#, "по-прежнему"),
            (#"(?iu)(?<![\p{L}])на\s+протяжение(?![\p{L}])"#, "на протяжении"),
            (#"(?iu)(?<![\p{L}])в\s+продолжении\s+(?=разговора|встречи|беседы)"#, "в продолжение ")
        ]
        for (pattern, replacement) in phraseRules {
            text = replace(pattern, in: text, with: replacement)
        }

        // Fixed -тся/-ться pairs where the preceding dative pronoun makes the form clear.
        text = replace(#"(?iu)(\bмне|\bтебе|\bему|\bей|\bнам|\bвам|\bим)\s+нравиться\b"#, in: text, with: "$1 нравится")
        text = replace(#"(?iu)(\bмне|\bтебе|\bему|\bей|\bнам|\bвам|\bим)\s+хочеться\b"#, in: text, with: "$1 хочется")
        text = replace(#"(?iu)(\bмне|\bтебе|\bему|\bей|\bнам|\bвам|\bим)\s+кажеться\b"#, in: text, with: "$1 кажется")

        // The correct conjugation is chosen by subject; rebuild the five verb families without broad rewriting.
        let conjugations: [(String, [String: String])] = [
            ("я", ["хочешь":"хочу", "хочет":"хочу", "хотим":"хочу", "хотите":"хочу", "хотят":"хочу",
                   "можешь":"могу", "может":"могу", "можем":"могу", "можете":"могу", "могут":"могу",
                   "знаешь":"знаю", "знает":"знаю", "знаем":"знаю", "знаете":"знаю", "знают":"знаю",
                   "делаешь":"делаю", "делает":"делаю", "делаем":"делаю", "делаете":"делаю", "делают":"делаю",
                   "любишь":"люблю", "любит":"люблю", "любим":"люблю", "любите":"люблю", "любят":"люблю"]),
            ("ты", ["хочу":"хочешь", "хочет":"хочешь", "хотим":"хочешь", "хотите":"хочешь", "хотят":"хочешь",
                    "могу":"можешь", "может":"можешь", "можем":"можешь", "можете":"можешь", "могут":"можешь",
                    "знаю":"знаешь", "знает":"знаешь", "знаем":"знаешь", "знаете":"знаешь", "знают":"знаешь",
                    "делаю":"делаешь", "делает":"делаешь", "делаем":"делаешь", "делаете":"делаешь", "делают":"делаешь",
                    "люблю":"любишь", "любит":"любишь", "любим":"любишь", "любите":"любишь", "любят":"любишь"]),
            ("он|она|оно", ["хочу":"хочет", "хочешь":"хочет", "хотим":"хочет", "хотите":"хочет", "хотят":"хочет",
                            "могу":"может", "можешь":"может", "можем":"может", "можете":"может", "могут":"может",
                            "знаю":"знает", "знаешь":"знает", "знаем":"знает", "знаете":"знает", "знают":"знает",
                            "делаю":"делает", "делаешь":"делает", "делаем":"делает", "делаете":"делает", "делают":"делает",
                            "люблю":"любит", "любишь":"любит", "любим":"любит", "любите":"любит", "любят":"любит"]),
            ("мы", ["хочу":"хотим", "хочешь":"хотим", "хочет":"хотим", "хотите":"хотим", "хотят":"хотим",
                    "могу":"можем", "можешь":"можем", "может":"можем", "можете":"можем", "могут":"можем",
                    "знаю":"знаем", "знаешь":"знаем", "знает":"знаем", "знаете":"знаем", "знают":"знаем",
                    "делаю":"делаем", "делаешь":"делаем", "делает":"делаем", "делаете":"делаем", "делают":"делаем",
                    "люблю":"любим", "любишь":"любим", "любит":"любим", "любите":"любим", "любят":"любим"]),
            ("вы", ["хочу":"хотите", "хочешь":"хотите", "хочет":"хотите", "хотим":"хотите", "хотят":"хотите",
                    "могу":"можете", "можешь":"можете", "может":"можете", "можем":"можете", "могут":"можете",
                    "знаю":"знаете", "знаешь":"знаете", "знает":"знаете", "знаем":"знаете", "знают":"знаете",
                    "делаю":"делаете", "делаешь":"делаете", "делает":"делаете", "делаем":"делаете", "делают":"делаете",
                    "люблю":"любите", "любишь":"любите", "любит":"любите", "любим":"любите", "любят":"любите"]),
            ("они", ["хочу":"хотят", "хочешь":"хотят", "хочет":"хотят", "хотим":"хотят", "хотите":"хотят",
                     "могу":"могут", "можешь":"могут", "может":"могут", "можем":"могут", "можете":"могут",
                     "знаю":"знают", "знаешь":"знают", "знает":"знают", "знаем":"знают", "знаете":"знают",
                     "делаю":"делают", "делаешь":"делают", "делает":"делают", "делаем":"делают", "делаете":"делают",
                     "люблю":"любят", "любишь":"любят", "любит":"любят", "любим":"любят", "любите":"любят"])
        ]
        for (subject, mappings) in conjugations {
            for (wrong, correct) in mappings {
                text = replace("(?iu)(?<![\\p{L}])(\(subject))\\s+\(wrong)(?![\\p{L}])", in: text, with: "$1 \(correct)")
            }
        }

        // Commas before subordinate clauses in common conversational Russian.
        text = replace(#"(?iu)(?<![\p{L}])(не знаю|знаю|не понимаю|понимаю|думаю|считаю|кажется)\s+(как|что|где|почему|зачем|когда|сколько|если)(?![\p{L}])"#,
                       in: text, with: "$1, $2")

        // Clear high-confidence punctuation patterns in common conversational Russian.
        text = replace(#"(?iu)(?<![\p{L}])(привет|здравствуйте|здравствуй|доброе утро|добрый день|добрый вечер)\s+(как|что|где|почему|зачем|когда)(?![\p{L}])"#,
                       in: text, with: "$1, $2")
        text = replace(#"(?iu)(?<![\p{L}])(дела|настроение|здоровье)\s+(как)(?![\p{L}])"#,
                       in: text, with: "$1, $2")
        text = replace(#"(?iu)(?<![\p{L}])(я думаю|я считаю|мне кажется|я уверен|я уверена|я знаю|он сказал|она сказала|мы думаем)\s+(что|когда|если|почему|как)(?![\p{L}])"#,
                       in: text, with: "$1, $2")

        return text
    }

    private static func correctEnglish(_ input: String) -> String {
        var text = input
        let pronounRules: [(String, String, String)] = [
            ("I", "is|are", "am"),
            ("he|she|it", "are", "is"),
            ("you|we|they", "is", "are"),
            ("he|she|it", "have", "has"),
            ("he|she|it", "do", "does"),
            ("he|she|it", "don't", "doesn't"),
            ("I|you|we|they", "doesn't", "don't"),
            ("I|you|we|they", "does", "do"),
            ("he|she|it", "go", "goes"),
            ("I|you|we|they", "goes", "go")
        ]
        for (subject, wrong, correct) in pronounRules {
            text = replace("(?iu)(?<![\\p{L}])(\(subject))\\s+(\(wrong))(?![\\p{L}])",
                           in: text, with: "$1 \(correct)")
        }

        let thirdPersonVerbs: [String: String] = [
            "like":"likes", "want":"wants", "need":"needs", "work":"works",
            "play":"plays", "study":"studies", "try":"tries", "carry":"carries",
            "live":"lives", "speak":"speaks", "know":"knows", "think":"thinks",
            "say":"says", "make":"makes", "take":"takes", "come":"comes",
            "run":"runs", "watch":"watches", "wash":"washes", "fix":"fixes",
            "pass":"passes", "miss":"misses", "go":"goes", "do":"does",
            "read":"reads", "write":"writes", "eat":"eats", "drink":"drinks"
        ]
        for (base, third) in thirdPersonVerbs {
            text = replace("(?iu)(?<![\\p{L}])(he|she|it)\\s+\\Q\(base)\\E(?![\\p{L}])", in: text, with: "$1 \(third)")
            text = replace("(?iu)(?<![\\p{L}])(I|you|we|they)\\s+\\Q\(third)\\E(?![\\p{L}])", in: text, with: "$1 \(base)")
        }

        // After auxiliaries and modal verbs, English uses the base form.
        let baseAfterAuxiliary: [String: String] = [
            "goes":"go", "does":"do", "watches":"watch", "washes":"wash",
            "fixes":"fix", "tries":"try", "studies":"study", "likes":"like",
            "wants":"want", "needs":"need", "works":"work", "plays":"play"
        ]
        for (inflected, base) in baseAfterAuxiliary {
            text = replace("(?iu)(?<![\\p{L}])(does|doesn't|did|can|could|will|would|should|must|may|might|to)\\s+\\Q\(inflected)\\E(?![\\p{L}])", in: text, with: "$1 \(base)")
        }


        let irregularAfterDid: [String: String] = [
            "went":"go", "gone":"go", "ate":"eat", "eaten":"eat", "saw":"see", "seen":"see",
            "took":"take", "taken":"take", "made":"make", "had":"have", "was":"be", "were":"be"
        ]
        for (wrong, correct) in irregularAfterDid {
            text = replace("(?iu)(?<![\\p{L}])did\\s+(I|you|he|she|it|we|they)\\s+\(wrong)(?![\\p{L}])",
                           in: text, with: "did $1 \(correct)")
        }


        // Past-tense verbs remain in base form after "did / didn't" and modal verbs.
        for (wrong, correct) in irregularAfterDid {
            text = replace("(?iu)(?<![\\p{L}])(did|didn't|did not)\\s+(I|you|he|she|it|we|they)\\s+\\Q\(wrong)\\E(?![\\p{L}])",
                           in: text, with: "$1 $2 \(correct)")
        }
        // Negative auxiliary phrases also require the base form.
        let baseAfterNegative: [String: String] = [
            "likes":"like", "wants":"want", "needs":"need", "works":"work",
            "plays":"play", "studies":"study", "goes":"go", "does":"do",
            "watches":"watch", "washes":"wash", "fixes":"fix", "tries":"try"
        ]
        for (inflected, base) in baseAfterNegative {
            text = replace("(?iu)(?<![\\p{L}])(do not|does not|don't|doesn't)\\s+\\Q\(inflected)\\E(?![\\p{L}])",
                           in: text, with: "$1 \(base)")
        }

        // Article choice: apply broad spelling rules first, then restore common
        // pronunciation exceptions (a university / an hour).
        text = replace(#"(?iu)(?<![\p{L}])a\s+([aeiou][\p{L}]*)\b"#, in: text, with: "an $1")
        text = replace(#"(?iu)(?<![\p{L}])an\s+([bcdfghjklmnpqrstvwxyz][\p{L}]*)\b"#, in: text, with: "a $1")
        text = replace(#"(?iu)(?<![\p{L}])an\s+(university|unicorn|user|useful|European|one|once)\b"#, in: text, with: "a $1")
        text = replace(#"(?iu)(?<![\p{L}])a\s+(hour|honest|honor|heir)\b"#, in: text, with: "an $1")
        text = replace(#"(?iu)(?<![\p{L}])i(?![\p{L}])"#, in: text, with: "I")
        return text
    }

    private static func capitalizeSentenceStarts(_ input: String) -> String {
        guard !input.isEmpty else { return input }
        var result = input
        let pattern = #"(^|[.!?]\s+|\n+)([\p{Ll}])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        let mutable = NSMutableString(string: input)
        for match in matches.reversed() where match.numberOfRanges > 2 {
            let letterRange = match.range(at: 2)
            let letter = ns.substring(with: letterRange).uppercased()
            mutable.replaceCharacters(in: letterRange, with: letter)
        }
        result = mutable as String
        return result
    }

    private static func replace(_ pattern: String, in input: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return input }
        let mutable = NSMutableString(string: input)
        for match in matches.reversed() {
            let replacement = regex.replacementString(for: match, in: input, offset: 0, template: template)
            mutable.replaceCharacters(in: match.range, with: replacement)
        }
        return mutable as String
    }
}
