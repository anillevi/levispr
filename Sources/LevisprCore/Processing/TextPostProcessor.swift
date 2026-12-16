import Foundation

public struct PostProcessOutput: Sendable, Equatable {
    public let text: String
    public let shouldPressEnter: Bool
    public let detectedWakePhrase: Bool

    public init(text: String, shouldPressEnter: Bool, detectedWakePhrase: Bool = false) {
        self.text = text
        self.shouldPressEnter = shouldPressEnter
        self.detectedWakePhrase = detectedWakePhrase
    }
}

public enum TextPostProcessor {
    /// Checks if the transcript begins with the Command Mode wake phrase ("Hey Levispr")
    /// and returns the remaining instruction if present.
    public static func extractWakePhraseCommand(from text: String) -> (matched: Bool, stripped: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(?i)hey[\s,]+levispr(?:[\s,.:;!?-]+|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let range = Range(match.range, in: trimmed) else {
            return (false, trimmed)
        }
        let remainder = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (true, remainder)
    }

    /// Full deterministic post-processing:
    /// 1. Detect/strip trailing "press enter" / "send message" command
    /// 2. Convert spoken "new paragraph" and "new line"
    /// 3. Expand voice snippets
    /// 4. Apply deterministic custom dictionary find-and-replace rules
    public static func process(
        _ rawText: String,
        snippets: [SnippetEntry] = [],
        vocabulary: [VocabularyEntry] = []
    ) -> PostProcessOutput {
        var working = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let wake = extractWakePhraseCommand(from: working)

        // 1. Detect trailing "press enter" or "send message"
        var shouldPressEnter = false
        let trailingCommandPattern = #"(?i)(?:[\s,;:-]+|^)(?:press enter|send message)[.!?]*\s*$"#
        if let regex = try? NSRegularExpression(pattern: trailingCommandPattern) {
            let fullRange = NSRange(working.startIndex..., in: working)
            if let match = regex.firstMatch(in: working, range: fullRange),
               let swiftRange = Range(match.range, in: working) {
                shouldPressEnter = true
                working.removeSubrange(swiftRange)
                working = working.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // 2. Spoken formatting commands: "new paragraph" and "new line"
        working = replaceRegex(
            in: working,
            pattern: #"(?i)\s*\bnew paragraph\b[.,:;]?\s*"#,
            with: "\n\n"
        )
        working = replaceRegex(
            in: working,
            pattern: #"(?i)\s*\bnew line\b[.,:;]?\s*"#,
            with: "\n"
        )

        // 3. Voice snippets (longer triggers matched first)
        let sortedSnippets = snippets
            .filter { !$0.triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.triggerPhrase.count > $1.triggerPhrase.count }

        for snippet in sortedSnippets {
            let escaped = NSRegularExpression.escapedPattern(for: snippet.triggerPhrase.trimmingCharacters(in: .whitespacesAndNewlines))
            let pattern = #"(?i)(?<![A-Za-z0-9_])"# + escaped + #"(?![A-Za-z0-9_])"#
            working = replaceRegexLiteral(in: working, pattern: pattern, replacement: snippet.expansion)
        }

        // 4. Deterministic custom dictionary find-and-replace rules
        let sortedVocab = vocabulary
            .filter { !$0.term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.term.count > $1.term.count }

        for entry in sortedVocab {
            let target = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
            let replacement = entry.effectiveReplacement.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !target.isEmpty else { continue }

            // If entry has an explicit replacement different from term, or case-insensitive correction to canonical casing:
            if entry.caseSensitive {
                // Only apply case-sensitive find-and-replace when an explicit replacement differs from term
                guard target != replacement else { continue }
                let escaped = NSRegularExpression.escapedPattern(for: target)
                let pattern = #"(?<![A-Za-z0-9_])"# + escaped + #"(?![A-Za-z0-9_])"#
                working = replaceRegexLiteral(in: working, pattern: pattern, replacement: replacement)
            } else {
                // Case-insensitive match enforcing canonical casing (or explicit replacement)
                let escaped = NSRegularExpression.escapedPattern(for: target)
                let pattern = #"(?i)(?<![A-Za-z0-9_])"# + escaped + #"(?![A-Za-z0-9_])"#
                working = replaceRegexLiteral(in: working, pattern: pattern, replacement: replacement)
            }
        }

        // Normalize spaces around newlines without stripping intentional indentation
        working = working
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " ")) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return PostProcessOutput(
            text: working,
            shouldPressEnter: shouldPressEnter,
            detectedWakePhrase: wake.matched
        )
    }

    private static func replaceRegex(in string: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return string }
        let range = NSRange(string.startIndex..., in: string)
        return regex.stringByReplacingMatches(in: string, range: range, withTemplate: template)
    }

    private static func replaceRegexLiteral(in string: String, pattern: String, replacement: String) -> String {
        let escapedTemplate = NSRegularExpression.escapedTemplate(for: replacement)
        return replaceRegex(in: string, pattern: pattern, with: escapedTemplate)
    }
}
