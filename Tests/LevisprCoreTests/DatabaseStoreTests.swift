import Foundation
import Testing
@testable import LevisprCore

@Suite("DatabaseStore Tests")
struct DatabaseStoreTests {
    @Test("Seeds default per-app routing rules on initial creation")
    func seedsDefaultRules() throws {
        let store = try DatabaseStore.inMemory()
        let rules = try store.fetchAppRules()
        #expect(rules.count >= 8)

        let vscodeRule = try store.rule(forBundleId: "com.microsoft.VSCode")
        #expect(vscodeRule?.stylePreset == .developer)
        #expect(vscodeRule?.forcePrivateOffline == false)

        let onePasswordRule = try store.rule(forBundleId: "com.1password.1password")
        #expect(onePasswordRule?.forcePrivateOffline == true)
    }

    @Test("Saves and searches dictation history, vocabulary, snippets, and settings")
    func crudOperations() throws {
        let store = try DatabaseStore.inMemory()

        let record = DictationRecord(
            appBundleId: "com.microsoft.VSCode",
            appName: "Visual Studio Code",
            rawText: "um refactor the audio buffer",
            finalText: "Refactor the audioBuffer.",
            engine: "gemini-transcribe-1",
            mode: "Developer Mode",
            isCommandMode: false,
            durationSeconds: 2.5
        )
        try store.saveHistory(record)
        let matches = try store.fetchHistory(searchQuery: "audioBuffer")
        #expect(matches.count == 1)
        #expect(matches.first?.id == record.id)

        let vocab = VocabularyEntry(term: "Levispr", replacement: "Levispr", caseSensitive: false)
        try store.saveVocabulary(vocab)
        #expect(try store.fetchVocabulary().count == 1)

        let snippet = SnippetEntry(triggerPhrase: "my email", expansion: "dev@levispr.app")
        try store.saveSnippet(snippet)
        #expect(try store.fetchSnippets().count == 1)

        var settings = try store.loadSettings()
        settings.primaryHotkey = .fnGlobe
        settings.privateOfflineMode = true
        try store.saveSettings(settings)
        let reloaded = try store.loadSettings()
        #expect(reloaded.primaryHotkey == .fnGlobe)
        #expect(reloaded.privateOfflineMode == true)
    }

    @Test("Daily free-tier usage resets at midnight Pacific time")
    func dailyUsagePacificReset() throws {
        let store = try DatabaseStore.inMemory()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!

        let beforeMidnight = calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 59))!
        let afterMidnight = calendar.date(from: DateComponents(year: 2026, month: 6, day: 16, hour: 0, minute: 1))!

        #expect(try store.incrementDailyUsage(for: beforeMidnight) == 1)
        #expect(try store.incrementDailyUsage(for: beforeMidnight) == 2)
        #expect(try store.dailyUsageCount(for: beforeMidnight) == 2)
        #expect(try store.dailyUsageCount(for: afterMidnight) == 0)
        #expect(try store.incrementDailyUsage(for: afterMidnight) == 1)
    }
}
