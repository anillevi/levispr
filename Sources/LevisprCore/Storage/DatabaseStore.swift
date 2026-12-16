import Foundation
import GRDB

public final class DatabaseStore: Sendable {
    public static let dailyFreeTierLimit = 300
    public static let maxVocabularyCount = 1_000

    private let dbQueue: DatabaseQueue

    public static func defaultDatabaseURL() throws -> URL {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = appSupport.appendingPathComponent("Levispr", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("levispr.sqlite")
    }

    public init(path: String) throws {
        var config = Configuration()
        config.prepareDatabase { db in
            db.trace { _ in }
        }
        self.dbQueue = try DatabaseQueue(path: path, configuration: config)
        try migrate()
        try seedDefaultsIfNeeded()
    }

    public static func inMemory() throws -> DatabaseStore {
        let store = try DatabaseStore(queue: DatabaseQueue())
        return store
    }

    private init(queue: DatabaseQueue) throws {
        self.dbQueue = queue
        try migrate()
        try seedDefaultsIfNeeded()
    }

    private func migrate() throws {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_initial_schema") { db in
            try db.create(table: "dictation_history", ifNotExists: true) { t in
                t.primaryKey("id", .text)
                t.column("createdAt", .datetime).notNull().indexed()
                t.column("appBundleId", .text).notNull()
                t.column("appName", .text).notNull()
                t.column("rawText", .text).notNull()
                t.column("finalText", .text).notNull()
                t.column("engine", .text).notNull()
                t.column("mode", .text).notNull()
                t.column("isCommandMode", .boolean).notNull().defaults(to: false)
                t.column("durationSeconds", .double).notNull().defaults(to: 0)
            }

            try db.create(table: "vocabulary_entries", ifNotExists: true) { t in
                t.primaryKey("id", .text)
                t.column("term", .text).notNull().unique(onConflict: .replace)
                t.column("replacement", .text).notNull().defaults(to: "")
                t.column("caseSensitive", .boolean).notNull().defaults(to: true)
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "snippet_entries", ifNotExists: true) { t in
                t.primaryKey("id", .text)
                t.column("triggerPhrase", .text).notNull().unique(onConflict: .replace)
                t.column("expansion", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "app_rules", ifNotExists: true) { t in
                t.primaryKey("id", .text)
                t.column("bundleId", .text).notNull().unique(onConflict: .replace)
                t.column("appName", .text).notNull()
                t.column("stylePreset", .text).notNull()
                t.column("forcePrivateOffline", .boolean).notNull().defaults(to: false)
                t.column("enabled", .boolean).notNull().defaults(to: true)
            }

            try db.create(table: "daily_usage", ifNotExists: true) { t in
                t.primaryKey("pacificDayKey", .text)
                t.column("requestCount", .integer).notNull().defaults(to: 0)
            }

            try db.create(table: "app_settings", ifNotExists: true) { t in
                t.primaryKey("id", .integer)
                t.column("json", .text).notNull()
            }
        }

        try migrator.migrate(dbQueue)
    }

    private func seedDefaultsIfNeeded() throws {
        try dbQueue.write { db in
            let ruleCount = try AppRule.fetchCount(db)
            if ruleCount == 0 {
                let defaults: [AppRule] = [
                    AppRule(bundleId: "com.microsoft.VSCode", appName: "Visual Studio Code", stylePreset: .developer),
                    AppRule(bundleId: "com.todesktop.230313mzl4w4u92", appName: "Cursor", stylePreset: .developer),
                    AppRule(bundleId: "com.apple.Terminal", appName: "Terminal", stylePreset: .developer),
                    AppRule(bundleId: "com.googlecode.iterm2", appName: "iTerm2", stylePreset: .developer),
                    AppRule(bundleId: "com.tinyspeck.slackmacgap", appName: "Slack", stylePreset: .casualChat),
                    AppRule(bundleId: "ru.keepcoder.Telegram", appName: "Telegram", stylePreset: .casualChat),
                    AppRule(bundleId: "com.apple.MobileSMS", appName: "Messages", stylePreset: .casualChat),
                    AppRule(bundleId: "com.apple.mail", appName: "Mail", stylePreset: .formalEmail),
                    AppRule(bundleId: "com.1password.1password", appName: "1Password", stylePreset: .smartDefault, forcePrivateOffline: true)
                ]
                for rule in defaults {
                    try rule.insert(db)
                }
            }
        }
    }

    // MARK: - Settings

    public func loadSettings() throws -> AppSettings {
        try dbQueue.read { db in
            guard let row = try Row.fetchOne(db, sql: "SELECT json FROM app_settings WHERE id = 1"),
                  let json: String = row["json"],
                  let data = json.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
                return AppSettings()
            }
            return decoded
        }
    }

    public func saveSettings(_ settings: AppSettings) throws {
        let data = try JSONEncoder().encode(settings)
        guard let json = String(data: data, encoding: .utf8) else { return }
        try dbQueue.write { db in
            try db.execute(
                sql: "INSERT INTO app_settings (id, json) VALUES (1, ?) ON CONFLICT(id) DO UPDATE SET json = excluded.json",
                arguments: [json]
            )
        }
    }

    // MARK: - Dictation History

    public func saveHistory(_ record: DictationRecord) throws {
        try dbQueue.write { db in
            try record.save(db)
        }
    }

    public func fetchHistory(searchQuery: String = "", limit: Int = 200) throws -> [DictationRecord] {
        try dbQueue.read { db in
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return try DictationRecord
                    .order(Column("createdAt").desc)
                    .limit(limit)
                    .fetchAll(db)
            } else {
                let pattern = "%\(trimmed)%"
                return try DictationRecord
                    .filter(
                        Column("finalText").like(pattern) ||
                        Column("rawText").like(pattern) ||
                        Column("appName").like(pattern)
                    )
                    .order(Column("createdAt").desc)
                    .limit(limit)
                    .fetchAll(db)
            }
        }
    }

    public func deleteHistory(id: String) throws {
        try dbQueue.write { db in
            _ = try DictationRecord.deleteOne(db, key: id)
        }
    }

    public func clearHistory() throws {
        try dbQueue.write { db in
            _ = try DictationRecord.deleteAll(db)
        }
    }

    // MARK: - Custom Vocabulary (Up to 1,000 Terms)

    public func fetchVocabulary() throws -> [VocabularyEntry] {
        try dbQueue.read { db in
            try VocabularyEntry.order(Column("term").asc).fetchAll(db)
        }
    }

    public func saveVocabulary(_ entry: VocabularyEntry) throws {
        try dbQueue.write { db in
            let existingCount = try VocabularyEntry.fetchCount(db)
            let isUpdate = try VocabularyEntry.fetchOne(db, key: entry.id) != nil
            if !isUpdate && existingCount >= Self.maxVocabularyCount {
                throw TranscriptionError.invalidResponse("Maximum custom dictionary size (1,000 terms) reached.")
            }
            try entry.save(db)
        }
    }

    public func deleteVocabulary(id: String) throws {
        try dbQueue.write { db in
            _ = try VocabularyEntry.deleteOne(db, key: id)
        }
    }

    // MARK: - Snippets

    public func fetchSnippets() throws -> [SnippetEntry] {
        try dbQueue.read { db in
            try SnippetEntry.order(Column("triggerPhrase").asc).fetchAll(db)
        }
    }

    public func saveSnippet(_ snippet: SnippetEntry) throws {
        try dbQueue.write { db in
            try snippet.save(db)
        }
    }

    public func deleteSnippet(id: String) throws {
        try dbQueue.write { db in
            _ = try SnippetEntry.deleteOne(db, key: id)
        }
    }

    // MARK: - Per-App Auto-Mode Rules

    public func fetchAppRules() throws -> [AppRule] {
        try dbQueue.read { db in
            try AppRule.order(Column("appName").asc).fetchAll(db)
        }
    }

    public func rule(forBundleId bundleId: String) throws -> AppRule? {
        try dbQueue.read { db in
            try AppRule
                .filter(Column("bundleId") == bundleId && Column("enabled") == true)
                .fetchOne(db)
        }
    }

    public func saveAppRule(_ rule: AppRule) throws {
        try dbQueue.write { db in
            try rule.save(db)
        }
    }

    public func deleteAppRule(id: String) throws {
        try dbQueue.write { db in
            _ = try AppRule.deleteOne(db, key: id)
        }
    }

    // MARK: - Daily Free-Tier Usage Meter (300 RPD, midnight Pacific reset)

    public static func pacificDayKey(for date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public func dailyUsageCount(for date: Date = Date()) throws -> Int {
        let key = Self.pacificDayKey(for: date)
        return try dbQueue.read { db in
            try DailyUsageRecord.fetchOne(db, key: key)?.requestCount ?? 0
        }
    }

    @discardableResult
    public func incrementDailyUsage(for date: Date = Date()) throws -> Int {
        let key = Self.pacificDayKey(for: date)
        return try dbQueue.write { db in
            let current = try DailyUsageRecord.fetchOne(db, key: key)?.requestCount ?? 0
            let updated = current + 1
            try DailyUsageRecord(pacificDayKey: key, requestCount: updated).save(db)
            return updated
        }
    }
}
