import Foundation
import GRDB

public enum DictationEngineMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case geminiStandard = "gemini_standard"
    case geminiLive = "gemini_live"
    case localOffline = "local_offline"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .geminiStandard: return "Gemini Transcribe 1 (Smart)"
        case .geminiLive: return "Gemini Transcribe Live 1 (Streaming)"
        case .localOffline: return "Local Metal Whisper (Offline)"
        }
    }

    public var pillBadge: String {
        switch self {
        case .geminiStandard: return "Gemini Smart"
        case .geminiLive: return "Gemini Live"
        case .localOffline: return "Offline"
        }
    }
}

public enum StylePreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case smartDefault = "smart_default"
    case developer = "developer"
    case casualChat = "casual_chat"
    case formalEmail = "formal_email"
    case notesBullet = "notes_bullet"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .smartDefault: return "Smart Default"
        case .developer: return "Developer Mode"
        case .casualChat: return "Casual Chat"
        case .formalEmail: return "Formal Email"
        case .notesBullet: return "Structured Notes"
        }
    }

    public var summary: String {
        switch self {
        case .smartDefault:
            return "Clean punctuation, filler removal, and smart lists via Gemini Transcribe 1."
        case .developer:
            return "Preserves camelCase, snake_case, CLI flags, code identifiers, and technical terms."
        case .casualChat:
            return "Concise, natural phrasing suited for Slack, iMessage, and Telegram."
        case .formalEmail:
            return "Polished, professional prose with clear paragraphing for email."
        case .notesBullet:
            return "Tightly organized bullet points and action items."
        }
    }

    public var requiresStageBRewrite: Bool {
        self != .smartDefault
    }

    public var systemPrompt: String {
        switch self {
        case .smartDefault:
            return "Return the text cleanly punctuated without altering its meaning."
        case .developer:
            return """
            You are a developer dictation formatter. Preserve exact programming identifiers (camelCase, snake_case, PascalCase, kebab-case), CLI flags (e.g. --release, -rf), file paths, and code syntax. Do not add commentary or markdown fences unless spoken. Return only the formatted text.
            """
        case .casualChat:
            return """
            Rewrite the dictated message in a natural, concise, casual chat tone suitable for Slack or instant messaging. Keep meaning intact, avoid stiff formality, and return only the final message.
            """
        case .formalEmail:
            return """
            Rewrite the dictated text into clear, polite, professional email prose with clean paragraph breaks. Preserve all facts and intent. Return only the final text.
            """
        case .notesBullet:
            return """
            Format the dictated text into crisp, scannable bullet points preserving all details and action items. Return only the formatted notes.
            """
        }
    }
}

public enum StageBProvider: String, Codable, CaseIterable, Sendable, Identifiable {
    case disabled = "disabled"
    case geminiFlash = "gemini_flash"
    case ollama = "ollama"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .disabled: return "Disabled (Single-Pass)"
        case .geminiFlash: return "Gemini Flash (Cloud)"
        case .ollama: return "Local Ollama"
        }
    }
}

public enum HotkeyBinding: String, Codable, CaseIterable, Sendable, Identifiable {
    case rightOption = "right_option"
    case fnGlobe = "fn_globe"
    case rightCommand = "right_command"
    case rightControl = "right_control"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rightOption: return "Right Option (⌥)"
        case .fnGlobe: return "Fn / Globe (🌐)"
        case .rightCommand: return "Right Command (⌘)"
        case .rightControl: return "Right Control (⌃)"
        }
    }

    public var keyCode: UInt16 {
        switch self {
        case .rightOption: return 61
        case .fnGlobe: return 63
        case .rightCommand: return 54
        case .rightControl: return 62
        }
    }
}

public enum CommandHotkeyBinding: String, Codable, CaseIterable, Sendable, Identifiable {
    case disabled = "disabled"
    case optionShiftSpace = "option_shift_space"
    case controlShiftSpace = "control_shift_space"
    case rightControl = "right_control"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .disabled: return "Wake Phrase Only (\"Hey Levispr\")"
        case .optionShiftSpace: return "⌥⇧Space"
        case .controlShiftSpace: return "⌃⇧Space"
        case .rightControl: return "Right Control (⌃)"
        }
    }
}

public enum WhisperModelVariant: String, Codable, CaseIterable, Sendable, Identifiable {
    case baseEn = "ggml-base.en.bin"
    case largeV3TurboQ5 = "ggml-large-v3-turbo-q5_0.bin"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .baseEn: return "Whisper Base English (~148 MB)"
        case .largeV3TurboQ5: return "Whisper Large v3 Turbo Q5_0 (~574 MB)"
        }
    }

    public var downloadURL: URL {
        URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/\(rawValue)")!
    }
}

public struct DictationRecord: Codable, FetchableRecord, PersistableRecord, Identifiable, Sendable, Equatable {
    public static let databaseTableName = "dictation_history"

    public var id: String
    public var createdAt: Date
    public var appBundleId: String
    public var appName: String
    public var rawText: String
    public var finalText: String
    public var engine: String
    public var mode: String
    public var isCommandMode: Bool
    public var durationSeconds: Double

    public init(
        id: String = UUID().uuidString,
        createdAt: Date = Date(),
        appBundleId: String,
        appName: String,
        rawText: String,
        finalText: String,
        engine: String,
        mode: String,
        isCommandMode: Bool = false,
        durationSeconds: Double = 0
    ) {
        self.id = id
        self.createdAt = createdAt
        self.appBundleId = appBundleId
        self.appName = appName
        self.rawText = rawText
        self.finalText = finalText
        self.engine = engine
        self.mode = mode
        self.isCommandMode = isCommandMode
        self.durationSeconds = durationSeconds
    }
}

public struct VocabularyEntry: Codable, FetchableRecord, PersistableRecord, Identifiable, Sendable, Equatable {
    public static let databaseTableName = "vocabulary_entries"

    public var id: String
    public var term: String
    public var replacement: String
    public var caseSensitive: Bool
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        term: String,
        replacement: String = "",
        caseSensitive: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.term = term
        self.replacement = replacement
        self.caseSensitive = caseSensitive
        self.createdAt = createdAt
    }

    public var effectiveReplacement: String {
        replacement.isEmpty ? term : replacement
    }
}

public struct SnippetEntry: Codable, FetchableRecord, PersistableRecord, Identifiable, Sendable, Equatable {
    public static let databaseTableName = "snippet_entries"

    public var id: String
    public var triggerPhrase: String
    public var expansion: String
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        triggerPhrase: String,
        expansion: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.triggerPhrase = triggerPhrase
        self.expansion = expansion
        self.createdAt = createdAt
    }
}

public struct AppRule: Codable, FetchableRecord, PersistableRecord, Identifiable, Sendable, Equatable {
    public static let databaseTableName = "app_rules"

    public var id: String
    public var bundleId: String
    public var appName: String
    public var stylePreset: StylePreset
    public var forcePrivateOffline: Bool
    public var enabled: Bool

    public init(
        id: String = UUID().uuidString,
        bundleId: String,
        appName: String,
        stylePreset: StylePreset = .smartDefault,
        forcePrivateOffline: Bool = false,
        enabled: Bool = true
    ) {
        self.id = id
        self.bundleId = bundleId
        self.appName = appName
        self.stylePreset = stylePreset
        self.forcePrivateOffline = forcePrivateOffline
        self.enabled = enabled
    }
}

public struct DailyUsageRecord: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    public static let databaseTableName = "daily_usage"

    /// YYYY-MM-DD in America/Los_Angeles (Pacific Time)
    public var pacificDayKey: String
    public var requestCount: Int

    public init(pacificDayKey: String, requestCount: Int) {
        self.pacificDayKey = pacificDayKey
        self.requestCount = requestCount
    }
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var primaryEngine: DictationEngineMode
    public var privateOfflineMode: Bool
    public var languageCode: String
    public var primaryHotkey: HotkeyBinding
    public var commandHotkey: CommandHotkeyBinding
    public var selectedMicrophoneUID: String
    public var playAudioChimes: Bool
    public var launchAtLogin: Bool
    public var stageBProvider: StageBProvider
    public var geminiFlashModel: String
    public var ollamaBaseURL: String
    public var ollamaModel: String
    public var selectedWhisperModel: WhisperModelVariant
    public var whisperBinaryPath: String
    public var acknowledgedFreeTierNotice: Bool

    public init(
        primaryEngine: DictationEngineMode = .geminiStandard,
        privateOfflineMode: Bool = false,
        languageCode: String = "",
        primaryHotkey: HotkeyBinding = .rightOption,
        commandHotkey: CommandHotkeyBinding = .optionShiftSpace,
        selectedMicrophoneUID: String = "",
        playAudioChimes: Bool = true,
        launchAtLogin: Bool = false,
        stageBProvider: StageBProvider = .geminiFlash,
        geminiFlashModel: String = "gemini-2.5-flash",
        ollamaBaseURL: String = "http://127.0.0.1:11434",
        ollamaModel: String = "llama3.2",
        selectedWhisperModel: WhisperModelVariant = .baseEn,
        whisperBinaryPath: String = "",
        acknowledgedFreeTierNotice: Bool = false
    ) {
        self.primaryEngine = primaryEngine
        self.privateOfflineMode = privateOfflineMode
        self.languageCode = languageCode
        self.primaryHotkey = primaryHotkey
        self.commandHotkey = commandHotkey
        self.selectedMicrophoneUID = selectedMicrophoneUID
        self.playAudioChimes = playAudioChimes
        self.launchAtLogin = launchAtLogin
        self.stageBProvider = stageBProvider
        self.geminiFlashModel = geminiFlashModel
        self.ollamaBaseURL = ollamaBaseURL
        self.ollamaModel = ollamaModel
        self.selectedWhisperModel = selectedWhisperModel
        self.whisperBinaryPath = whisperBinaryPath
        self.acknowledgedFreeTierNotice = acknowledgedFreeTierNotice
    }
}

public enum PillDisplayState: Equatable, Sendable {
    case hidden
    case listening(badge: String, isHandsFree: Bool, isCommandMode: Bool)
    case processing(badge: String)
    case error(message: String, canRetry: Bool)
}
