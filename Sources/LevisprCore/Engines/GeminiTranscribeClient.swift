import Foundation

public struct GeminiTranscribeClient: Sendable {
    public static let endpointURL = URL(
        string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-transcribe-1:generateContent"
    )!
    public static let maxSourceTextBytes = 64 * 1024
    public static let maxCustomVocabularyTerms = 1_000

    private let session: URLSession
    private let endpoint: URL

    public init(
        session: URLSession = .shared,
        endpoint: URL = GeminiTranscribeClient.endpointURL
    ) {
        self.session = session
        self.endpoint = endpoint
    }

    // MARK: - Wire Models (snake_case REST JSON)

    public struct GenerateContentRequest: Codable, Sendable, Equatable {
        public let contents: [Content]
        public let generationConfig: GenerationConfig

        enum CodingKeys: String, CodingKey {
            case contents
            case generationConfig = "generation_config"
        }

        public struct Content: Codable, Sendable, Equatable {
            public let parts: [Part]
        }

        public struct Part: Codable, Sendable, Equatable {
            public let inlineData: InlineData

            enum CodingKeys: String, CodingKey {
                case inlineData = "inline_data"
            }
        }

        public struct InlineData: Codable, Sendable, Equatable {
            public let mimeType: String
            public let data: String

            enum CodingKeys: String, CodingKey {
                case mimeType = "mime_type"
                case data
            }
        }

        public struct GenerationConfig: Codable, Sendable, Equatable {
            public let audioTranscriptionConfig: AudioTranscriptionConfig

            enum CodingKeys: String, CodingKey {
                case audioTranscriptionConfig = "audio_transcription_config"
            }
        }

        public struct AudioTranscriptionConfig: Codable, Sendable, Equatable {
            public let mode: Mode
            public let customVocabulary: [String]?
            public let languageCodes: [String]?

            enum CodingKeys: String, CodingKey {
                case mode
                case customVocabulary = "custom_vocabulary"
                case languageCodes = "language_codes"
            }

            public struct Mode: Codable, Sendable, Equatable {
                public let type: String
                public let sourceText: String?

                enum CodingKeys: String, CodingKey {
                    case type
                    case sourceText = "source_text"
                }
            }
        }
    }

    public struct GenerateContentResponse: Codable, Sendable {
        public let candidates: [Candidate]?
        public let error: APIErrorPayload?

        public struct Candidate: Codable, Sendable {
            public let content: CandidateContent?
        }

        public struct CandidateContent: Codable, Sendable {
            public let parts: [CandidatePart]?
        }

        public struct CandidatePart: Codable, Sendable {
            public let text: String?
        }

        public struct APIErrorPayload: Codable, Sendable {
            public let code: Int?
            public let message: String?
            public let status: String?
        }
    }

    // MARK: - Request & Response Builders (Testable)

    public static func buildRequestPayload(from request: TranscriptionRequest) throws -> GenerateContentRequest {
        guard !request.wavData.isEmpty else {
            throw TranscriptionError.emptyAudio
        }

        var validatedSourceText: String? = nil
        if let sourceText = request.sourceText, !sourceText.isEmpty {
            let byteCount = sourceText.utf8.count
            guard byteCount <= maxSourceTextBytes else {
                throw TranscriptionError.sourceTextTooLarge(byteCount)
            }
            validatedSourceText = sourceText
        }

        let cleanedVocab = Array(
            request.customVocabulary
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(maxCustomVocabularyTerms)
        )

        let cleanedLanguages = request.languageCodes
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return GenerateContentRequest(
            contents: [
                .init(parts: [
                    .init(inlineData: .init(
                        mimeType: "audio/wav",
                        data: request.wavData.base64EncodedString()
                    ))
                ])
            ],
            generationConfig: .init(
                audioTranscriptionConfig: .init(
                    mode: .init(
                        type: "smart",
                        sourceText: validatedSourceText
                    ),
                    customVocabulary: cleanedVocab.isEmpty ? nil : cleanedVocab,
                    languageCodes: cleanedLanguages.isEmpty ? nil : cleanedLanguages
                )
            )
        )
    }

    public static func buildURLRequest(
        payload: GenerateContentRequest,
        apiKey: String,
        endpoint: URL = endpointURL
    ) throws -> URLRequest {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw TranscriptionError.missingAPIKey
        }

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 45
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")
        urlRequest.httpBody = try JSONEncoder().encode(payload)
        return urlRequest
    }

    public static func parseResponseText(from data: Data) throws -> String {
        let decoded: GenerateContentResponse
        do {
            decoded = try JSONDecoder().decode(GenerateContentResponse.self, from: data)
        } catch {
            throw TranscriptionError.invalidResponse(error.localizedDescription)
        }

        if let apiError = decoded.error {
            let message = apiError.message ?? apiError.status ?? "Unknown Gemini error"
            if apiError.code == 429 {
                throw TranscriptionError.rateLimited429(message)
            }
            throw TranscriptionError.httpError(statusCode: apiError.code ?? 500, message: message)
        }

        let partsText = decoded.candidates?
            .first?
            .content?
            .parts?
            .compactMap(\.text)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let text = partsText, !text.isEmpty else {
            throw TranscriptionError.invalidResponse("Empty transcript returned.")
        }
        return text
    }

    // MARK: - Execution

    public func transcribe(request: TranscriptionRequest, apiKey: String) async throws -> TranscriptionResult {
        let payload = try Self.buildRequestPayload(from: request)
        let urlRequest = try Self.buildURLRequest(payload: payload, apiKey: apiKey, endpoint: endpoint)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let urlError as URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut:
                throw TranscriptionError.offline(urlError.localizedDescription)
            default:
                throw TranscriptionError.offline(urlError.localizedDescription)
            }
        } catch {
            throw TranscriptionError.offline(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TranscriptionError.invalidResponse("Non-HTTP response received.")
        }

        if httpResponse.statusCode == 429 {
            let bodyMessage = (try? JSONDecoder().decode(GenerateContentResponse.self, from: data).error?.message)
                ?? "Too many requests"
            throw TranscriptionError.rateLimited429(bodyMessage)
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let bodyMessage = (try? JSONDecoder().decode(GenerateContentResponse.self, from: data).error?.message)
                ?? String(data: data, encoding: .utf8)
                ?? "HTTP \(httpResponse.statusCode)"
            throw TranscriptionError.httpError(statusCode: httpResponse.statusCode, message: bodyMessage)
        }

        let text = try Self.parseResponseText(from: data)
        return TranscriptionResult(text: text, engineUsed: "gemini-transcribe-1")
    }
}
