import Foundation
import Tokenizers

/// Russian text correction model based on the MIT-licensed SAGE/FRED-T5 ONNX export.
/// Both encoder and decoder run locally inside the keyboard extension.
actor NOVASageRussianModel {
    static let shared = NOVASageRussianModel()

    private let maxInputTokens = 256
    private let maxNewTokens = 128
    private let padTokenID: Int64 = 0

    private var environment: ORTEnv?
    private var encoder: ORTSession?
    private var decoder: ORTSession?
    private var tokenizer: Tokenizer?
    private var decoderStartTokenID: Int64?
    private var endTokenID: Int64?
    private var encoderOutputName: String?
    private var decoderOutputName: String?

    private init() {}

    func unload() {
        encoder = nil
        decoder = nil
        tokenizer = nil
        environment = nil
        decoderStartTokenID = nil
        endTokenID = nil
        encoderOutputName = nil
        decoderOutputName = nil
    }

    func correct(_ text: String) async throws -> String {
        guard !text.isEmpty else { return text }
        try await loadIfNeeded()

        guard let encoder,
              let decoder,
              let tokenizer,
              let decoderStartTokenID,
              let endTokenID,
              let encoderOutputName,
              let decoderOutputName else {
            throw NOVASageRussianModelError.modelNotReady
        }

        let chunks = makeChunks(text, tokenizer: tokenizer)
        var corrected = ""
        corrected.reserveCapacity(text.count + 24)

        for chunk in chunks {
            corrected += try correctChunk(
                chunk,
                tokenizer: tokenizer,
                encoder: encoder,
                decoder: decoder,
                decoderStartTokenID: decoderStartTokenID,
                endTokenID: endTokenID,
                encoderOutputName: encoderOutputName,
                decoderOutputName: decoderOutputName
            )
        }
        return corrected
    }

    private func loadIfNeeded() async throws {
        if encoder != nil, decoder != nil, tokenizer != nil { return }

        guard let resources = tokenizerResourceFolder(),
              let encoderURL = resourceURL(name: "encoder_model.int8", extension: "onnx"),
              let decoderURL = resourceURL(name: "decoder_model.int8", extension: "onnx"),
              let configURL = resourceURL(name: "config", extension: "json") else {
            throw NOVASageRussianModelError.modelFilesMissing
        }

        let configData = try Data(contentsOf: configURL)
        guard let config = try JSONSerialization.jsonObject(with: configData) as? [String: Any],
              let startID = Self.integerValue(config["decoder_start_token_id"]),
              let eosID = Self.integerValue(config["eos_token_id"]) else {
            throw NOVASageRussianModelError.invalidModelConfiguration
        }

        // Local folder loading reads the bundled tokenizer files; no Hub/network request is made.
        let localTokenizer = try await AutoTokenizer.from(modelFolder: resources)

        let env = try ORTEnv(loggingLevel: .warning)
        let options = try ORTSessionOptions()
        try options.setIntraOpNumThreads(1)
        try options.setGraphOptimizationLevel(.basic)
        try options.addConfigEntry(withKey: "session.enable_cpu_mem_arena", value: "0")
        try options.addConfigEntry(withKey: "session.enable_mem_pattern", value: "0")
        try options.setLogSeverityLevel(.error)

        let encoderSession = try ORTSession(
            env: env,
            modelPath: encoderURL.path,
            sessionOptions: options
        )
        let decoderSession = try ORTSession(
            env: env,
            modelPath: decoderURL.path,
            sessionOptions: options
        )

        let encoderInputs = Set(try encoderSession.inputNames())
        let decoderInputs = Set(try decoderSession.inputNames())
        guard encoderInputs.contains("input_ids"),
              encoderInputs.contains("attention_mask") else {
            throw NOVASageRussianModelError.modelInputMissing("encoder input_ids/attention_mask")
        }
        guard decoderInputs.contains("decoder_input_ids"),
              decoderInputs.contains("encoder_hidden_states"),
              decoderInputs.contains("encoder_attention_mask") else {
            throw NOVASageRussianModelError.modelInputMissing("decoder inputs")
        }

        guard let encoderOutput = try encoderSession.outputNames().first,
              let decoderOutput = try decoderSession.outputNames().first else {
            throw NOVASageRussianModelError.modelOutputMissing
        }

        environment = env
        encoder = encoderSession
        decoder = decoderSession
        tokenizer = localTokenizer
        decoderStartTokenID = Int64(startID)
        endTokenID = Int64(eosID)
        encoderOutputName = encoderOutput
        decoderOutputName = decoderOutput
    }

    private func correctChunk(
        _ chunk: String,
        tokenizer: Tokenizer,
        encoder: ORTSession,
        decoder: ORTSession,
        decoderStartTokenID: Int64,
        endTokenID: Int64,
        encoderOutputName: String,
        decoderOutputName: String
    ) throws -> String {
        let leading = String(chunk.prefix { $0.isWhitespace })
        let trailing = String(chunk.reversed().prefix { $0.isWhitespace }.reversed())
        let withoutLeading = chunk.dropFirst(leading.count)
        let core = String(withoutLeading.dropLast(trailing.count))
        guard !core.isEmpty else { return chunk }

        let encoded = tokenizer.encode(text: core)
        guard !encoded.isEmpty, encoded.count <= maxInputTokens else { return chunk }

        let sourceIDs = encoded.map(Int64.init)
        let sourceMask = [Int64](repeating: 1, count: sourceIDs.count)
        let sourceIDsValue = try int64Tensor(sourceIDs, shape: [1, sourceIDs.count])
        let sourceMaskValue = try int64Tensor(sourceMask, shape: [1, sourceMask.count])

        let encoderOutputs = try encoder.run(
            withInputs: [
                "input_ids": sourceIDsValue,
                "attention_mask": sourceMaskValue
            ],
            outputNames: [encoderOutputName],
            runOptions: nil
        )
        guard let hiddenStates = encoderOutputs[encoderOutputName] else {
            throw NOVASageRussianModelError.modelOutputMissing
        }

        var decoderIDs: [Int64] = [decoderStartTokenID]
        var generated: [Int] = []
        generated.reserveCapacity(48)

        for _ in 0..<maxNewTokens {
            let decoderInput = try int64Tensor(decoderIDs, shape: [1, decoderIDs.count])
            let decoderOutputs = try decoder.run(
                withInputs: [
                    "decoder_input_ids": decoderInput,
                    "encoder_hidden_states": hiddenStates,
                    "encoder_attention_mask": sourceMaskValue
                ],
                outputNames: [decoderOutputName],
                runOptions: nil
            )
            guard let logits = decoderOutputs[decoderOutputName] else {
                throw NOVASageRussianModelError.modelOutputMissing
            }

            let info = try logits.tensorTypeAndShapeInfo()
            guard info.elementType == .float else {
                throw NOVASageRussianModelError.unsupportedLogitsType
            }
            let data = try logits.tensorData()
            let count = data.length / MemoryLayout<Float>.size
            guard count > 0, count % decoderIDs.count == 0 else {
                throw NOVASageRussianModelError.invalidLogitsShape
            }

            let vocabularySize = count / decoderIDs.count
            let lastPositionOffset = (decoderIDs.count - 1) * vocabularySize
            let values = data.bytes.bindMemory(to: Float.self, capacity: count)

            var bestToken = 0
            var bestScore = -Float.greatestFiniteMagnitude
            for token in 0..<vocabularySize {
                let score = values[lastPositionOffset + token]
                if score > bestScore {
                    bestScore = score
                    bestToken = token
                }
            }

            if Int64(bestToken) == endTokenID { break }
            if Int64(bestToken) != padTokenID {
                generated.append(bestToken)
            }
            decoderIDs.append(Int64(bestToken))
        }

        let decoded = tokenizer.decode(tokens: generated, skipSpecialTokens: true)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decoded.isEmpty else { return chunk }
        return leading + decoded + trailing
    }

    private func makeChunks(_ text: String, tokenizer: Tokenizer) -> [String] {
        let expression = try? NSRegularExpression(pattern: "\\S+\\s*")
        let nsText = text as NSString
        let matches = expression?.matches(
            in: text,
            range: NSRange(location: 0, length: nsText.length)
        ) ?? []

        guard !matches.isEmpty else { return [text] }

        var chunks: [String] = []
        var current = ""
        for match in matches {
            let piece = nsText.substring(with: match.range)
            let candidate = current + piece
            if tokenizer.encode(text: candidate).count <= maxInputTokens {
                current = candidate
            } else {
                if !current.isEmpty {
                    chunks.append(current)
                }
                current = piece
            }
        }
        if !current.isEmpty {
            chunks.append(current)
        }
        return chunks.isEmpty ? [text] : chunks
    }

    private func tokenizerResourceFolder() -> URL? {
        var candidates: [URL] = []
        if let root = Bundle.main.resourceURL {
            candidates.append(root.appendingPathComponent("Proofreader", isDirectory: true))
            candidates.append(root)
        }
        return candidates.first { folder in
            FileManager.default.fileExists(atPath: folder.appendingPathComponent("tokenizer.json").path)
                && FileManager.default.fileExists(atPath: folder.appendingPathComponent("tokenizer_config.json").path)
        }
    }

    private func resourceURL(name: String, extension fileExtension: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: fileExtension, subdirectory: "Proofreader")
            ?? Bundle.main.url(forResource: name, withExtension: fileExtension)
    }

    private func int64Tensor(_ values: [Int64], shape: [Int]) throws -> ORTValue {
        let data = NSMutableData(
            bytes: values,
            length: MemoryLayout<Int64>.size * values.count
        )
        return try ORTValue(
            tensorData: data,
            elementType: .int64,
            shape: shape.map { NSNumber(value: $0) }
        )
    }

    private static func integerValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let values = value as? [NSNumber] { return values.first?.intValue }
        return nil
    }
}

private enum NOVASageRussianModelError: LocalizedError {
    case modelFilesMissing
    case invalidModelConfiguration
    case modelInputMissing(String)
    case modelOutputMissing
    case modelNotReady
    case unsupportedLogitsType
    case invalidLogitsShape

    var errorDescription: String? {
        switch self {
        case .modelFilesMissing:
            return "Не найдены локальные файлы русской модели коррекции."
        case .invalidModelConfiguration:
            return "Некорректная конфигурация русской модели коррекции."
        case .modelInputMissing(let name):
            return "В модели отсутствуют необходимые входы: \(name)."
        case .modelOutputMissing:
            return "Модель не вернула выходные данные."
        case .modelNotReady:
            return "Русская модель коррекции не загружена."
        case .unsupportedLogitsType:
            return "Модель вернула неподдерживаемый тип выходных данных."
        case .invalidLogitsShape:
            return "Некорректная форма выходного тензора модели."
        }
    }
}
