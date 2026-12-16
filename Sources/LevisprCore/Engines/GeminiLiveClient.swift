import Foundation

public struct GeminiLiveConfig: Sendable {
    public let customVocabulary: [String]
    public let languageCodes: [String]
    public let sourceText: String?

    public init(
        customVocabulary: [String] = [],
        languageCodes: [String] = [],
        sourceText: String? = nil
    ) {
        self.customVocabulary = Array(customVocabulary.prefix(1_000))
        self.languageCodes = languageCodes
        self.sourceText = sourceText
    }
}

/// Real-time WebSocket streaming client for `gemini-transcribe-live-1` using 100ms 16kHz PCM16 chunks
/// and manual endpointing on key release.
public actor GeminiLiveClient {
    public static let baseWebSocketURL =
        "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"

    private var webSocketTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var accumulatedChunks: [String] = []
    private var turnCompleted = false
    private var finishContinuation: CheckedContinuation<String, Error>?
    private var streamError: Error?

    public init() {}

    // MARK: - Testable Frame Builders

    public static func buildSetupFrameJSON(config: GeminiLiveConfig) throws -> String {
        var inputTranscription: [String: Any] = [
            "mode": "SMART"
        ]
        let cleanedLangs = config.languageCodes
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanedLangs.isEmpty {
            inputTranscription["languageCodes"] = cleanedLangs
        }
        let cleanedVocab = config.customVocabulary
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanedVocab.isEmpty {
            inputTranscription["customVocabulary"] = Array(cleanedVocab.prefix(1_000))
        }
        if let sourceText = config.sourceText, !sourceText.isEmpty {
            inputTranscription["sourceText"] = sourceText
        }

        let payload: [String: Any] = [
            "setup": [
                "model": "models/gemini-transcribe-live-1",
                "generationConfig": [
                    "responseModalities": ["TEXT"]
                ],
                "realtimeInputConfig": [
                    "automaticActivityDetection": [
                        "disabled": true
                    ]
                ],
                "inputAudioTranscription": inputTranscription
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    public static func buildActivityStartFrameJSON() throws -> String {
        let payload: [String: Any] = [
            "realtimeInput": [
                "activityStart": [String: Any]()
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    public static func buildAudioChunkFrameJSON(pcm16Data: Data) throws -> String {
        let payload: [String: Any] = [
            "realtimeInput": [
                "audio": [
                    "mimeType": "audio/pcm;rate=16000",
                    "data": pcm16Data.base64EncodedString()
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    public static func buildActivityEndFrameJSON() throws -> String {
        let payload: [String: Any] = [
            "realtimeInput": [
                "activityEnd": [String: Any](),
                "audioStreamEnd": true
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    public static func parseServerFrameText(_ jsonData: Data) -> (text: String?, isTurnComplete: Bool) {
        guard let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let serverContent = obj["serverContent"] as? [String: Any] else {
            return (nil, false)
        }

        let turnComplete = (serverContent["turnComplete"] as? Bool) ?? false

        if let modelTurn = serverContent["modelTurn"] as? [String: Any],
           let parts = modelTurn["parts"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined()
            if !joined.isEmpty {
                return (joined, turnComplete)
            }
        }

        if let transcription = serverContent["inputTranscription"] as? [String: Any],
           let text = transcription["text"] as? String,
           !text.isEmpty {
            return (text, turnComplete)
        }

        return (nil, turnComplete)
    }

    // MARK: - Live Session Lifecycle

    public func connect(apiKey: String, config: GeminiLiveConfig) async throws {
        disconnect()

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw TranscriptionError.missingAPIKey
        }

        var components = URLComponents(string: Self.baseWebSocketURL)!
        components.queryItems = [URLQueryItem(name: "key", value: trimmedKey)]
        guard let url = components.url else {
            throw TranscriptionError.invalidResponse("Failed to construct Live WebSocket URL.")
        }

        let task = URLSession.shared.webSocketTask(with: url)
        self.webSocketTask = task
        self.accumulatedChunks = []
        self.turnCompleted = false
        self.streamError = nil

        task.resume()

        let setupFrame = try Self.buildSetupFrameJSON(config: config)
        try await task.send(.string(setupFrame))

        let startFrame = try Self.buildActivityStartFrameJSON()
        try await task.send(.string(startFrame))

        startReceiveLoop(task: task)
    }

    public func sendPCMChunk(_ pcm16Data: Data) async {
        guard let task = webSocketTask, !pcm16Data.isEmpty else { return }
        guard let frame = try? Self.buildAudioChunkFrameJSON(pcm16Data: pcm16Data) else { return }
        try? await task.send(.string(frame))
    }

    public func finishAndCollectTranscript(timeoutSeconds: Double = 8.0) async throws -> TranscriptionResult {
        guard let task = webSocketTask else {
            throw TranscriptionError.offline("Live WebSocket session is not connected.")
        }

        let endFrame = try Self.buildActivityEndFrameJSON()
        try await task.send(.string(endFrame))

        if turnCompleted {
            let final = finalizeText()
            disconnect()
            return TranscriptionResult(text: final, engineUsed: "gemini-transcribe-live-1")
        }

        if let streamError {
            disconnect()
            throw streamError
        }

        let resultText: String = try await withCheckedThrowingContinuation { continuation in
            self.finishContinuation = continuation
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                await self?.resolveOnTimeout()
            }
        }

        disconnect()
        let cleaned = resultText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw TranscriptionError.invalidResponse("Live stream returned an empty transcript.")
        }
        return TranscriptionResult(text: cleaned, engineUsed: "gemini-transcribe-live-1")
    }

    public func cancel() {
        if let continuation = finishContinuation {
            finishContinuation = nil
            continuation.resume(throwing: CancellationError())
        }
        disconnect()
    }

    private func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
    }

    private func startReceiveLoop(task: URLSessionWebSocketTask) {
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    let data: Data?
                    switch message {
                    case .data(let d):
                        data = d
                    case .string(let s):
                        data = s.data(using: .utf8)
                    @unknown default:
                        data = nil
                    }
                    if let data {
                        await self?.handleIncomingFrame(data)
                    }
                } catch {
                    await self?.handleReceiveError(error)
                    break
                }
            }
        }
    }

    private func handleIncomingFrame(_ data: Data) {
        let parsed = Self.parseServerFrameText(data)
        if let text = parsed.text {
            accumulatedChunks.append(text)
        }
        if parsed.isTurnComplete {
            turnCompleted = true
            if let continuation = finishContinuation {
                finishContinuation = nil
                continuation.resume(returning: finalizeText())
            }
        }
    }

    private func handleReceiveError(_ error: Error) {
        streamError = TranscriptionError.offline(error.localizedDescription)
        if let continuation = finishContinuation {
            finishContinuation = nil
            let partial = finalizeText()
            if !partial.isEmpty {
                continuation.resume(returning: partial)
            } else {
                continuation.resume(throwing: streamError!)
            }
        }
    }

    private func resolveOnTimeout() {
        guard let continuation = finishContinuation else { return }
        finishContinuation = nil
        let text = finalizeText()
        if !text.isEmpty {
            continuation.resume(returning: text)
        } else {
            continuation.resume(throwing: TranscriptionError.offline("Timed out waiting for live transcript."))
        }
    }

    private func finalizeText() -> String {
        accumulatedChunks.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
