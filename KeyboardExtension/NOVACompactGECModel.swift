import Foundation
import SentencepieceTokenizer

/// Small offline bilingual grammar/spelling model used only after the user taps
/// the wand. Sessions are created lazily and reused for the lifetime of the
/// keyboard-extension process.
actor NOVACompactGECModel {
    static let shared = NOVACompactGECModel()

    private let sequenceLength = 96
    private let beginningOfSequence: Int64 = 2
    private let endOfSequence: Int64 = 3
    private let padToken: Int64 = 0

    private var environment: ORTEnv?
    private var encoder: ORTSession?
    private var decoder: ORTSession?
    private var tokenizer: SentencepieceTokenizer?
    private var encoderOutputName: String?
    private var decoderOutputName: String?

    private init() {}

    /// Releases the model after an iOS memory warning. It will be reloaded
    /// lazily the next time the user explicitly taps the proofreading wand.
    func unload() {
        encoder = nil
        decoder = nil
        tokenizer = nil
        encoderOutputName = nil
        decoderOutputName = nil
        environment = nil
    }

    func correct(_ text: String, preferredLanguage: NOVALanguage) throws -> String {
        guard !text.isEmpty else { return text }
        try loadIfNeeded()
        guard let tokenizer else { throw NOVACompactGECError.tokenizerUnavailable }

        let chunks = try makeChunks(text, tokenizer: tokenizer, language: preferredLanguage)
        return try chunks.map { chunk in
            try correctChunk(chunk, tokenizer: tokenizer, language: preferredLanguage)
        }.joined()
    }

    private func loadIfNeeded() throws {
        if encoder != nil, decoder != nil, tokenizer != nil { return }

        guard
            let encoderURL = Self.resourceURL(name: "gec-encoder-int8", extension: "onnx"),
            let decoderURL = Self.resourceURL(name: "gec-decoder-int8", extension: "onnx"),
            let tokenizerURL = Self.resourceURL(name: "spm", extension: "model")
        else {
            throw NOVACompactGECError.modelFilesMissing
        }

        let env = try ORTEnv(loggingLevel: .warning)
        let options = try ORTSessionOptions()
        // Keep the extension's transient allocations conservative. iOS runs a
        // custom keyboard in a separately memory-limited process; disabling the
        // CPU arena and memory-pattern cache avoids retaining large work buffers.
        try options.setIntraOpNumThreads(1)
        try options.addConfigEntry(withKey: "session.enable_cpu_mem_arena", value: "0")
        try options.addConfigEntry(withKey: "session.enable_mem_pattern", value: "0")
        try options.setGraphOptimizationLevel(.basic)

        let newEncoder = try ORTSession(env: env, modelPath: encoderURL.path, sessionOptions: options)
        let newDecoder = try ORTSession(env: env, modelPath: decoderURL.path, sessionOptions: options)
        let encoderInputs = Set(try newEncoder.inputNames())
        let decoderInputs = Set(try newDecoder.inputNames())
        guard encoderInputs.contains("src"),
              decoderInputs.isSuperset(of: ["tgt", "pos", "memory", "src"]),
              let encoderOutput = try newEncoder.outputNames().first,
              let decoderOutput = try newDecoder.outputNames().first else {
            throw NOVACompactGECError.modelContractMismatch
        }

        // The model expects raw SentencePiece IDs, exactly like the Python smoke test.
        // tokenOffset must therefore be zero. Language markers are dedicated pieces:
        // resolve them with tokenToId instead of encoding their literal spelling.
        let sentencepiece = try SentencepieceTokenizer(modelPath: tokenizerURL.path, tokenOffset: 0)
        let ruID = sentencepiece.tokenToId("<ru>")
        let enID = sentencepiece.tokenToId("<en>")
        guard ruID != sentencepiece.unkTokenId,
              enID != sentencepiece.unkTokenId,
              ruID != enID else {
            throw NOVACompactGECError.languageTokensMissing
        }

        // Publish the fully initialized objects only after every step succeeds.
        environment = env
        encoder = newEncoder
        decoder = newDecoder
        tokenizer = sentencepiece
        encoderOutputName = encoderOutput
        decoderOutputName = decoderOutput
    }

    private static func resourceURL(name: String, extension fileExtension: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: fileExtension, subdirectory: "Proofreader")
            ?? Bundle.main.url(forResource: name, withExtension: fileExtension)
    }

    private func correctChunk(
        _ chunk: String,
        tokenizer: SentencepieceTokenizer,
        language: NOVALanguage
    ) throws -> String {
        let leadingWhitespace = String(chunk.prefix(while: { $0.isWhitespace }))
        let trailingWhitespace = String(chunk.reversed().prefix(while: { $0.isWhitespace }).reversed())
        let leadingCount = leadingWhitespace.count
        let trailingCount = trailingWhitespace.count
        let chars = Array(chunk)
        let end = max(leadingCount, chars.count - trailingCount)
        let core = String(chars[leadingCount..<end])
        guard !core.isEmpty else { return chunk }

        let languageMarker = language == .russian ? "<ru>" : "<en>"
        let languageTokenID = tokenizer.tokenToId(languageMarker)
        guard languageTokenID != tokenizer.unkTokenId else {
            throw NOVACompactGECError.languageTokensMissing
        }

        let encodedCore = try tokenizer.encode(core)
        let sourceIDs = [Int64(languageTokenID)] + encodedCore.map { Int64($0) }
        // Preserve pathological single tokens rather than failing the whole check.
        guard sourceIDs.count <= sequenceLength else { return chunk }

        guard let encoder, let decoder,
              let encoderOutputName, let decoderOutputName else {
            throw NOVACompactGECError.modelNotInitialized
        }

        var source = [Int64](repeating: padToken, count: sequenceLength)
        source.replaceSubrange(0..<sourceIDs.count, with: sourceIDs)
        let sourceValue = try int64Tensor(source, shape: [1, sequenceLength])

        let encoderOutputs = try encoder.run(
            withInputs: ["src": sourceValue],
            outputNames: [encoderOutputName],
            runOptions: nil
        )
        guard let memory = encoderOutputs[encoderOutputName] else {
            throw NOVACompactGECError.encoderProducedNoOutput
        }

        var target = [Int64](repeating: padToken, count: sequenceLength)
        target[0] = beginningOfSequence
        var generated: [Int] = []
        let maximumSteps = min(sourceIDs.count + 8, sequenceLength - 1)

        for position in 0..<maximumSteps {
            let targetValue = try int64Tensor(target, shape: [1, sequenceLength])
            let positionValue = try int64Tensor([Int64(position)], shape: [1])
            let decoderOutputs = try decoder.run(
                withInputs: [
                    "tgt": targetValue,
                    "pos": positionValue,
                    "memory": memory,
                    "src": sourceValue
                ],
                outputNames: [decoderOutputName],
                runOptions: nil
            )
            guard let logits = decoderOutputs[decoderOutputName] else {
                throw NOVACompactGECError.decoderProducedNoOutput
            }
            let info = try logits.tensorTypeAndShapeInfo()
            guard info.elementType == .float else {
                throw NOVACompactGECError.unsupportedLogitsType
            }
            let logitsData = try logits.tensorData()
            let count = logitsData.length / MemoryLayout<Float>.size
            guard count > 0 else { throw NOVACompactGECError.emptyLogits }
            let values = logitsData.bytes.bindMemory(to: Float.self, capacity: count)
            var bestIndex = 0
            var bestValue = -Float.infinity
            for index in 0..<count where values[index] > bestValue {
                bestValue = values[index]
                bestIndex = index
            }

            let nextToken = Int64(bestIndex)
            if nextToken == endOfSequence { break }
            target[position + 1] = nextToken
            generated.append(Int(clamping: nextToken))
        }

        guard !generated.isEmpty else { return chunk }
        let decoded = try tokenizer.decode(generated)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decoded.isEmpty else { return chunk }
        return leadingWhitespace + decoded + trailingWhitespace
    }

    private func makeChunks(
        _ text: String,
        tokenizer: SentencepieceTokenizer,
        language: NOVALanguage
    ) throws -> [String] {
        let ns = text as NSString
        guard let regex = try? NSRegularExpression(pattern: #"\S+\s*"#) else { return [text] }
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [text] }

        // One dedicated language marker plus two reserved positions.
        let tokenLimit = sequenceLength - 3
        var chunks: [String] = []
        var current = ""
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                current += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            }
            let part = ns.substring(with: match.range)
            let candidate = current + part
            let candidateCount = try tokenizer.encode(candidate.trimmingCharacters(in: .whitespacesAndNewlines)).count
            if !current.isEmpty, candidateCount > tokenLimit {
                chunks.append(current)
                current = part
            } else {
                current = candidate
            }
            cursor = NSMaxRange(match.range)
        }
        if cursor < ns.length {
            current += ns.substring(from: cursor)
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks.isEmpty ? [text] : chunks
    }

    private func int64Tensor(_ values: [Int64], shape: [Int]) throws -> ORTValue {
        let data = values.withUnsafeBufferPointer { buffer -> NSMutableData in
            let byteCount = buffer.count * MemoryLayout<Int64>.size
            guard let baseAddress = buffer.baseAddress else { return NSMutableData(length: 0)! }
            return NSMutableData(bytes: baseAddress, length: byteCount)
        }
        return try ORTValue(
            tensorData: data,
            elementType: .int64,
            shape: shape.map { NSNumber(value: $0) }
        )
    }
}

enum NOVACompactGECError: LocalizedError {
    case modelFilesMissing
    case tokenizerUnavailable
    case modelContractMismatch
    case languageTokensMissing
    case tokenSequenceTooLong
    case modelNotInitialized
    case encoderProducedNoOutput
    case decoderProducedNoOutput
    case unsupportedLogitsType
    case emptyLogits

    var errorDescription: String? {
        switch self {
        case .modelFilesMissing: return "Файлы офлайн-модели не включены в клавиатуру."
        case .tokenizerUnavailable: return "Не удалось загрузить токенизатор офлайн-модели."
        case .modelContractMismatch: return "Формат входов или выходов ONNX-модели не совпадает с ожидаемым."
        case .languageTokensMissing: return "В токенизаторе отсутствует маркер русского или английского языка."
        case .tokenSequenceTooLong: return "Фрагмент текста превышает контекст модели."
        case .modelNotInitialized: return "Офлайн-модель не инициализирована."
        case .encoderProducedNoOutput: return "Кодировщик офлайн-модели не вернул результат."
        case .decoderProducedNoOutput: return "Декодировщик офлайн-модели не вернул результат."
        case .unsupportedLogitsType: return "Модель вернула неподдерживаемый тип данных."
        case .emptyLogits: return "Модель вернула пустой результат."
        }
    }
}
