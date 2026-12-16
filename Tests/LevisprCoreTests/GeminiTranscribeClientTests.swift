import Foundation
import Testing
@testable import LevisprCore

@Suite("GeminiTranscribeClient Tests")
struct GeminiTranscribeClientTests {
    @Test("Builds standard Smart Mode JSON payload with custom vocabulary and language codes")
    func standardSmartPayload() throws {
        let wav = WAVEncoder.encodePCM16ToWAV(pcmData: Data([0x10, 0x20, 0x30, 0x40]))
        let req = TranscriptionRequest(
            wavData: wav,
            customVocabulary: ["Levispr", "GRDB", "AVAudioEngine"],
            languageCodes: ["en-US"]
        )

        let payload = try GeminiTranscribeClient.buildRequestPayload(from: req)
        let urlRequest = try GeminiTranscribeClient.buildURLRequest(payload: payload, apiKey: "test-key-123")

        #expect(urlRequest.httpMethod == "POST")
        #expect(urlRequest.value(forHTTPHeaderField: "x-goog-api-key") == "test-key-123")
        #expect(urlRequest.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-transcribe-1:generateContent")

        let json = try JSONSerialization.jsonObject(with: try #require(urlRequest.httpBody)) as? [String: Any]
        let genConfig = json?["generation_config"] as? [String: Any]
        let transcriptionConfig = genConfig?["audio_transcription_config"] as? [String: Any]
        let mode = transcriptionConfig?["mode"] as? [String: Any]

        #expect(mode?["type"] as? String == "smart")
        #expect(mode?["source_text"] == nil)
        #expect(transcriptionConfig?["custom_vocabulary"] as? [String] == ["Levispr", "GRDB", "AVAudioEngine"])
        #expect(transcriptionConfig?["language_codes"] as? [String] == ["en-US"])

        let contents = json?["contents"] as? [[String: Any]]
        let parts = contents?.first?["parts"] as? [[String: Any]]
        let inlineData = parts?.first?["inline_data"] as? [String: Any]
        #expect(inlineData?["mime_type"] as? String == "audio/wav")
        #expect(inlineData?["data"] as? String == wav.base64EncodedString())
    }

    @Test("Builds Command Mode payload with source_text and rejects > 64 KiB")
    func commandModePayloadAndLimit() throws {
        let wav = WAVEncoder.encodePCM16ToWAV(pcmData: Data([0x01, 0x02]))
        let req = TranscriptionRequest(
            wavData: wav,
            sourceText: "Make this more concise please."
        )
        let payload = try GeminiTranscribeClient.buildRequestPayload(from: req)
        #expect(payload.generationConfig.audioTranscriptionConfig.mode.type == "smart")
        #expect(payload.generationConfig.audioTranscriptionConfig.mode.sourceText == "Make this more concise please.")

        let oversized = String(repeating: "a", count: GeminiTranscribeClient.maxSourceTextBytes + 1)
        let badReq = TranscriptionRequest(wavData: wav, sourceText: oversized)
        #expect(throws: TranscriptionError.sourceTextTooLarge(GeminiTranscribeClient.maxSourceTextBytes + 1)) {
            _ = try GeminiTranscribeClient.buildRequestPayload(from: badReq)
        }
    }

    @Test("Caps custom vocabulary at 1,000 terms")
    func capsVocabularyAt1000() throws {
        let wav = WAVEncoder.encodePCM16ToWAV(pcmData: Data([0x01, 0x02]))
        let vocab = (0..<1_250).map { "Term\($0)" }
        let payload = try GeminiTranscribeClient.buildRequestPayload(
            from: TranscriptionRequest(wavData: wav, customVocabulary: vocab)
        )
        #expect(payload.generationConfig.audioTranscriptionConfig.customVocabulary?.count == 1_000)
    }

    @Test("Parses valid response JSON and surfaces 429 errors")
    func responseParsing() throws {
        let okJSON = """
        {
          "candidates": [
            {
              "content": {
                "parts": [
                  { "text": "Hello from Gemini Transcribe 1." }
                ]
              }
            }
          ]
        }
        """.data(using: .utf8)!
        let parsed = try GeminiTranscribeClient.parseResponseText(from: okJSON)
        #expect(parsed == "Hello from Gemini Transcribe 1.")

        let rateLimitJSON = """
        {
          "error": {
            "code": 429,
            "message": "Resource exhausted",
            "status": "RESOURCE_EXHAUSTED"
          }
        }
        """.data(using: .utf8)!
        #expect(throws: TranscriptionError.rateLimited429("Resource exhausted")) {
            _ = try GeminiTranscribeClient.parseResponseText(from: rateLimitJSON)
        }
    }
}
