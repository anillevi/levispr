import Foundation
import Testing
@testable import LevisprCore

@Suite("GeminiLiveClient Tests")
struct GeminiLiveClientTests {
    @Test("Builds setup frame with SMART mode, manual VAD endpointing, and custom vocabulary")
    func setupFramePayload() throws {
        let jsonString = try GeminiLiveClient.buildSetupFrameJSON(
            config: GeminiLiveConfig(
                customVocabulary: ["Levispr", "Metal"],
                languageCodes: ["en-US"],
                sourceText: "Draft text"
            )
        )
        let data = try #require(jsonString.data(using: .utf8))
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let setup = try #require(root["setup"] as? [String: Any])

        #expect(setup["model"] as? String == "models/gemini-transcribe-live-1")
        let realtimeInputConfig = try #require(setup["realtimeInputConfig"] as? [String: Any])
        let vad = try #require(realtimeInputConfig["automaticActivityDetection"] as? [String: Any])
        #expect(vad["disabled"] as? Bool == true)

        let inputTranscription = try #require(setup["inputAudioTranscription"] as? [String: Any])
        #expect(inputTranscription["mode"] as? String == "SMART")
        #expect(inputTranscription["languageCodes"] as? [String] == ["en-US"])
        #expect(inputTranscription["customVocabulary"] as? [String] == ["Levispr", "Metal"])
        #expect(inputTranscription["sourceText"] as? String == "Draft text")
    }

    @Test("Builds 16kHz PCM audio chunk and activityEnd frames and parses server frames")
    func chunkAndServerParsing() throws {
        let pcm = Data(repeating: 0x05, count: WAVEncoder.chunkBytes100ms)
        let chunkJSON = try GeminiLiveClient.buildAudioChunkFrameJSON(pcm16Data: pcm)
        #expect(chunkJSON.contains("audio/pcm;rate=16000"))

        let endJSON = try GeminiLiveClient.buildActivityEndFrameJSON()
        #expect(endJSON.contains("audioStreamEnd"))

        let serverFrame = """
        {
          "serverContent": {
            "modelTurn": {
              "parts": [ { "text": "Hello streaming world." } ]
            },
            "turnComplete": true
          }
        }
        """.data(using: .utf8)!
        let parsed = GeminiLiveClient.parseServerFrameText(serverFrame)
        #expect(parsed.text == "Hello streaming world.")
        #expect(parsed.isTurnComplete == true)
    }
}
