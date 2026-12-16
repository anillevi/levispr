import Testing
@testable import LevisprCore

@Suite("TextPostProcessor Tests")
struct TextPostProcessorTests {
    @Test("Detects and strips trailing press enter and send message commands")
    func trailingEnterCommands() {
        let first = TextPostProcessor.process("Sounds good, see you at 3pm press enter.")
        #expect(first.text == "Sounds good, see you at 3pm")
        #expect(first.shouldPressEnter == true)

        let second = TextPostProcessor.process("Deployed the build, send message!")
        #expect(second.text == "Deployed the build")
        #expect(second.shouldPressEnter == true)

        let normal = TextPostProcessor.process("Please press enter when the installer finishes.")
        #expect(normal.shouldPressEnter == false)
    }

    @Test("Converts spoken new line and new paragraph commands")
    func spokenNewlines() {
        let result = TextPostProcessor.process("First line new line second line new paragraph third paragraph.")
        #expect(result.text == "First line\nsecond line\n\nthird paragraph.")
    }

    @Test("Expands voice snippets and applies deterministic custom vocabulary")
    func snippetsAndVocabulary() {
        let snippets = [
            SnippetEntry(triggerPhrase: "my email", expansion: "alex@levispr.dev"),
            SnippetEntry(triggerPhrase: "my booking link", expansion: "https://cal.com/alex")
        ]
        let vocab = [
            VocabularyEntry(term: "wispr", replacement: "Levispr", caseSensitive: false),
            VocabularyEntry(term: "GRDB", replacement: "GRDB.swift", caseSensitive: true)
        ]

        let out = TextPostProcessor.process(
            "Reach me at my email or grab time via my booking link to talk about wispr and GRDB.",
            snippets: snippets,
            vocabulary: vocab
        )
        #expect(out.text == "Reach me at alex@levispr.dev or grab time via https://cal.com/alex to talk about Levispr and GRDB.swift.")
    }

    @Test("Extracts Hey Levispr wake phrase for Command Mode")
    func wakePhraseExtraction() {
        let matched = TextPostProcessor.extractWakePhraseCommand(from: "Hey Levispr, make this sound more formal.")
        #expect(matched.matched == true)
        #expect(matched.stripped == "make this sound more formal.")

        let unmatched = TextPostProcessor.extractWakePhraseCommand(from: "Hello team, here is the update.")
        #expect(unmatched.matched == false)
    }
}
