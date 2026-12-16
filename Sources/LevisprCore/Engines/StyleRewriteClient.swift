import Foundation

public struct StyleRewriteClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func rewrite(
        text: String,
        style: StylePreset,
        provider: StageBProvider,
        apiKey: String?,
        geminiFlashModel: String,
        ollamaBaseURL: String,
        ollamaModel: String,
        customInstruction: String? = nil
    ) async throws -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return text }

        switch provider {
        case .disabled:
            return text
        case .geminiFlash:
            guard let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
                return text
            }
            return try await rewriteWithGeminiFlash(
                text: text,
                systemPrompt: customInstruction ?? style.systemPrompt,
                model: geminiFlashModel,
                apiKey: key
            )
        case .ollama:
            return try await rewriteWithOllama(
                text: text,
                systemPrompt: customInstruction ?? style.systemPrompt,
                baseURL: ollamaBaseURL,
                model: ollamaModel
            )
        }
    }

    // MARK: - Gemini Flash Stage B

    public struct GeminiFlashRequest: Codable, Sendable {
        public let systemInstruction: SystemInstruction
        public let contents: [Content]
        public let generationConfig: GenerationConfig

        enum CodingKeys: String, CodingKey {
            case systemInstruction = "system_instruction"
            case contents
            case generationConfig = "generation_config"
        }

        public struct SystemInstruction: Codable, Sendable {
            public let parts: [Part]
        }

        public struct Content: Codable, Sendable {
            public let role: String
            public let parts: [Part]
        }

        public struct Part: Codable, Sendable {
            public let text: String
        }

        public struct GenerationConfig: Codable, Sendable {
            public let temperature: Double
        }
    }

    public static func buildGeminiFlashRequest(
        text: String,
        systemPrompt: String,
        model: String,
        apiKey: String
    ) throws -> URLRequest {
        let sanitizedModel = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "gemini-2.5-flash"
            : model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(sanitizedModel):generateContent") else {
            throw TranscriptionError.invalidResponse("Invalid Gemini Flash model name.")
        }

        let payload = GeminiFlashRequest(
            systemInstruction: .init(parts: [.init(text: systemPrompt)]),
            contents: [.init(role: "user", parts: [.init(text: text)])],
            generationConfig: .init(temperature: 0.1)
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONEncoder().encode(payload)
        return request
    }

    private func rewriteWithGeminiFlash(
        text: String,
        systemPrompt: String,
        model: String,
        apiKey: String
    ) async throws -> String {
        let request = try Self.buildGeminiFlashRequest(
            text: text,
            systemPrompt: systemPrompt,
            model: model,
            apiKey: apiKey
        )
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return text
        }
        return (try? GeminiTranscribeClient.parseResponseText(from: data)) ?? text
    }

    // MARK: - Local Ollama Stage B

    public struct OllamaGenerateRequest: Codable, Sendable {
        public let model: String
        public let system: String
        public let prompt: String
        public let stream: Bool
    }

    public struct OllamaGenerateResponse: Codable, Sendable {
        public let response: String?
    }

    public static func buildOllamaRequest(
        text: String,
        systemPrompt: String,
        baseURL: String,
        model: String
    ) throws -> URLRequest {
        let trimmedBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmedBase)/api/generate") else {
            throw TranscriptionError.invalidResponse("Invalid Ollama base URL.")
        }

        let payload = OllamaGenerateRequest(
            model: model.trimmingCharacters(in: .whitespacesAndNewlines),
            system: systemPrompt,
            prompt: text,
            stream: false
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        return request
    }

    private func rewriteWithOllama(
        text: String,
        systemPrompt: String,
        baseURL: String,
        model: String
    ) async throws -> String {
        let request = try Self.buildOllamaRequest(
            text: text,
            systemPrompt: systemPrompt,
            baseURL: baseURL,
            model: model
        )
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            return text
        }
        let decoded = try JSONDecoder().decode(OllamaGenerateResponse.self, from: data)
        let cleaned = decoded.response?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return cleaned.isEmpty ? text : cleaned
    }
}
