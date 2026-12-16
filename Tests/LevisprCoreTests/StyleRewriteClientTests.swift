import Foundation
import Testing
@testable import LevisprCore

@Suite("StyleRewriteClient Tests")
struct StyleRewriteClientTests {
    @Test("Builds Gemini Flash Stage B request with Developer Mode system instruction")
    func geminiFlashRequest() throws {
        let request = try StyleRewriteClient.buildGeminiFlashRequest(
            text: "create a function get user profile",
            systemPrompt: StylePreset.developer.systemPrompt,
            model: "gemini-2.5-flash",
            apiKey: "flash-key"
        )
        #expect(request.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent")
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "flash-key")

        let json = try JSONSerialization.jsonObject(with: try #require(request.httpBody)) as? [String: Any]
        #expect(json?["system_instruction"] != nil)
        #expect(json?["contents"] != nil)
    }

    @Test("Builds Local Ollama Stage B request")
    func ollamaRequest() throws {
        let request = try StyleRewriteClient.buildOllamaRequest(
            text: "hello team",
            systemPrompt: StylePreset.casualChat.systemPrompt,
            baseURL: "http://127.0.0.1:11434/",
            model: "llama3.2"
        )
        #expect(request.url?.absoluteString == "http://127.0.0.1:11434/api/generate")
        let body = try JSONDecoder().decode(StyleRewriteClient.OllamaGenerateRequest.self, from: try #require(request.httpBody))
        #expect(body.model == "llama3.2")
        #expect(body.stream == false)
    }
}
