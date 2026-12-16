import Foundation

public struct TranscriptionRequest: Sendable {
    public let wavData: Data
    public let customVocabulary: [String]
    public let languageCodes: [String]
    public let sourceText: String?

    public init(
        wavData: Data,
        customVocabulary: [String] = [],
        languageCodes: [String] = [],
        sourceText: String? = nil
    ) {
        self.wavData = wavData
        self.customVocabulary = Array(customVocabulary.prefix(1_000))
        self.languageCodes = languageCodes
        self.sourceText = sourceText
    }
}

public struct TranscriptionResult: Sendable, Equatable {
    public let text: String
    public let engineUsed: String

    public init(text: String, engineUsed: String) {
        self.text = text
        self.engineUsed = engineUsed
    }
}

public enum TranscriptionError: Error, LocalizedError, Sendable, Equatable {
    case missingAPIKey
    case emptyAudio
    case rateLimited429(String)
    case offline(String)
    case sourceTextTooLarge(Int)
    case httpError(statusCode: Int, message: String)
    case invalidResponse(String)
    case localEngineUnavailable(String)

    public var isFallbackEligible: Bool {
        switch self {
        case .rateLimited429, .offline:
            return true
        default:
            return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Google AI Studio API key is not configured. Add it in Engines & Privacy."
        case .emptyAudio:
            return "No speech audio was captured."
        case .rateLimited429(let detail):
            return "Gemini free-tier rate limit reached (429): \(detail)"
        case .offline(let detail):
            return "Network offline: \(detail)"
        case .sourceTextTooLarge(let bytes):
            return "Selected text exceeds the 64 KiB Command Mode limit (\(bytes) bytes)."
        case .httpError(let code, let message):
            return "Gemini API error (\(code)): \(message)"
        case .invalidResponse(let detail):
            return "Unexpected transcription response: \(detail)"
        case .localEngineUnavailable(let detail):
            return "Local Whisper unavailable: \(detail)"
        }
    }
}
