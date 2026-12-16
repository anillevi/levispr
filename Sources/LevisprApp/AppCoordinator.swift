import AppKit
import Foundation
import LevisprCore
import Observation
import ServiceManagement
import SwiftUI

public enum MenuBarStatus: Sendable, Equatable {
    case idle
    case listening
    case processing
    case offline

    public var sfSymbol: String {
        switch self {
        case .idle: return "waveform.circle"
        case .listening: return "waveform.circle.fill"
        case .processing: return "ellipsis.circle.fill"
        case .offline: return "lock.shield.fill"
        }
    }

    public var label: String {
        switch self {
        case .idle: return "Ready"
        case .listening: return "Listening"
        case .processing: return "Processing"
        case .offline: return "Private / Offline"
        }
    }
}

private struct ActiveRecordingContext {
    let frontmostApp: FrontmostAppSnapshot
    let matchedRule: AppRule?
    let stylePreset: StylePreset
    let forceOffline: Bool
    let isCommandMode: Bool
    var capturedSelection: String?
    let usedLiveStream: Bool
}

public struct FailedDictationContext: Sendable {
    public let audio: RecordedAudio
    public let app: FrontmostAppSnapshot
    public let stylePreset: StylePreset
    public let forceOffline: Bool
    public let isCommandMode: Bool
    public let capturedSelection: String?
    public let errorMessage: String
}

@MainActor
@Observable
public final class AppCoordinator {
    public var settings: AppSettings = AppSettings()
    public var permissions: PermissionsSnapshot
    public var status: MenuBarStatus = .idle
    public var hotkeyMonitorActive: Bool = false

    public var apiKeyInput: String = ""
    public var hasStoredAPIKey: Bool = false

    public var historyRecords: [DictationRecord] = []
    public var historySearchQuery: String = ""
    public var vocabularyEntries: [VocabularyEntry] = []
    public var snippetEntries: [SnippetEntry] = []
    public var appRules: [AppRule] = []
    public var dailyUsageCount: Int = 0
    public let dailyUsageLimit: Int = DatabaseStore.dailyFreeTierLimit

    public var availableMicrophones: [AudioInputDevice] = []
    public var whisperBinaryDetectedPath: String? = nil
    public var whisperDownloadProgress: [WhisperModelVariant: Double] = [:]
    public var whisperStatusMessage: String? = nil

    public var lastDictationText: String = ""
    public var scratchpadText: String = ""
    public var lastFailedContext: FailedDictationContext? = nil
    public var lastErrorMessage: String? = nil
    public var pillViewModel: FloatingPillViewModel

    private let permissionsManager = PermissionsManager()
    private let pillController: FloatingPillController
    private let keychain = KeychainStore()
    private let audioEngine = AudioCaptureEngine()
    private let hotkeyMonitor = GlobalHotkeyMonitor()
    private let paster = ClipboardPaster()
    private let selectionCapturer: SelectionCapturer
    private let geminiClient = GeminiTranscribeClient()
    private let liveClient = GeminiLiveClient()
    private let styleRewriter = StyleRewriteClient()
    private let whisperEngine = LocalWhisperEngine()
    private let database: DatabaseStore?

    private var activeRecording: ActiveRecordingContext? = nil
    private var isHandsFreeLocked: Bool = false
    private var liveSessionReady: Bool = false
    private var errorDismissTask: Task<Void, Never>? = nil

    public init() {
        let initialPermissions = permissionsManager.currentSnapshot()
        let pillVM = FloatingPillViewModel()
        self.permissions = initialPermissions
        self.pillViewModel = pillVM
        self.pillController = FloatingPillController(model: pillVM)
        self.selectionCapturer = SelectionCapturer(paster: paster)

        if let dbURL = try? DatabaseStore.defaultDatabaseURL(),
           let store = try? DatabaseStore(path: dbURL.path) {
            self.database = store
        } else {
            self.database = try? DatabaseStore.inMemory()
        }

        loadInitialState()
        configureCallbacks()
        startHotkeyMonitorIfPermitted()
    }

    // MARK: - Initialization & Persistence

    private func loadInitialState() {
        if let storedSettings = try? database?.loadSettings() {
            settings = storedSettings
        }
        if let key = keychain.load(account: KeychainStore.geminiAPIKeyAccount), !key.isEmpty {
            apiKeyInput = key
            hasStoredAPIKey = true
        }
        reloadAllStoreData()
        refreshMicrophones()
        refreshWhisperStatus()
        refreshStatus()
    }

    public func reloadAllStoreData() {
        historyRecords = (try? database?.fetchHistory(searchQuery: historySearchQuery)) ?? []
        vocabularyEntries = (try? database?.fetchVocabulary()) ?? []
        snippetEntries = (try? database?.fetchSnippets()) ?? []
        appRules = (try? database?.fetchAppRules()) ?? []
        dailyUsageCount = (try? database?.dailyUsageCount()) ?? 0
        if lastDictationText.isEmpty, let latest = historyRecords.first {
            lastDictationText = latest.finalText
        }
    }

    public func saveSettings() {
        try? database?.saveSettings(settings)
        hotkeyMonitor.updateBindings(primary: settings.primaryHotkey, command: settings.commandHotkey)
        refreshWhisperStatus()
        refreshStatus()
    }

    public func saveAPIKey(_ newKey: String) {
        let trimmed = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        apiKeyInput = trimmed
        if trimmed.isEmpty {
            try? keychain.delete(account: KeychainStore.geminiAPIKeyAccount)
            hasStoredAPIKey = false
        } else {
            try? keychain.save(trimmed, account: KeychainStore.geminiAPIKeyAccount)
            hasStoredAPIKey = true
        }
    }

    public func acknowledgeFreeTierNotice() {
        settings.acknowledgedFreeTierNotice = true
        saveSettings()
    }

    // MARK: - Permissions & Hotkey Tap

    public func refreshPermissions() {
        permissions = permissionsManager.currentSnapshot()
        if permissions.accessibility && !hotkeyMonitorActive {
            startHotkeyMonitorIfPermitted()
        }
    }

    public func requestMicrophone() {
        Task {
            _ = await permissionsManager.requestMicrophoneAccess()
            refreshPermissions()
        }
    }

    public func openMicrophoneSettings() {
        permissionsManager.openMicrophoneSettings()
    }

    public func promptAccessibility() {
        _ = permissionsManager.isAccessibilityGranted(prompt: true)
        refreshPermissions()
    }

    public func openAccessibilitySettings() {
        permissionsManager.openAccessibilitySettings()
    }

    public func startHotkeyMonitorIfPermitted() {
        hotkeyMonitor.updateBindings(primary: settings.primaryHotkey, command: settings.commandHotkey)
        if permissionsManager.isAccessibilityGranted(prompt: false) {
            hotkeyMonitorActive = hotkeyMonitor.start()
        }
    }

    public func refreshMicrophones() {
        availableMicrophones = AudioCaptureEngine.availableInputDevices()
    }

    public func refreshWhisperStatus() {
        whisperBinaryDetectedPath = LocalWhisperEngine.resolveWhisperBinary(customPath: settings.whisperBinaryPath)?.path
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        saveSettings()
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            lastErrorMessage = "Launch at Login requires running from Levispr.app in /Applications."
        }
    }

    // MARK: - Callbacks

    private func configureCallbacks() {
        audioEngine.onRMSLevel = { [weak self] rms in
            Task { @MainActor [weak self] in
                self?.pillViewModel.pushAudioLevel(rms)
            }
        }

        audioEngine.onPCMChunk = { [weak self] chunk in
            Task { [weak self] in
                guard let self else { return }
                let shouldStream = await MainActor.run { self.liveSessionReady }
                if shouldStream {
                    await self.liveClient.sendPCMChunk(chunk)
                }
            }
        }

        hotkeyMonitor.onAction = { [weak self] action in
            Task { @MainActor [weak self] in
                await self?.handleHotkeyAction(action)
            }
        }

        pillViewModel.onRetry = { [weak self] in
            Task { @MainActor [weak self] in
                await self?.retryLastFailedDictation()
            }
        }

        pillViewModel.onCancel = { [weak self] in
            self?.dismissErrorToast()
        }

        pillViewModel.onStopHandsFree = { [weak self] in
            self?.hotkeyMonitor.finishHandsFreeFromUI()
        }
    }

    // MARK: - Dictation Lifecycle

    private func handleHotkeyAction(_ action: HotkeyAction) async {
        switch action {
        case .none:
            break
        case .startRecording(let isCommandMode):
            await beginRecording(isCommandMode: isCommandMode)
        case .lockHandsFree:
            isHandsFreeLocked = true
            playChime("Pop")
            if let ctx = activeRecording {
                pillController.update(
                    state: .listening(
                        badge: pillBadge(for: ctx),
                        isHandsFree: true,
                        isCommandMode: ctx.isCommandMode
                    )
                )
            }
        case .finishRecording:
            await finishRecordingAndProcess()
        case .cancelRecording:
            cancelActiveRecording()
        }
    }

    public func toggleManualRecordingFromUI() async {
        if activeRecording != nil {
            hotkeyMonitor.cancelActiveSession()
            await finishRecordingAndProcess()
        } else {
            await beginRecording(isCommandMode: false)
            isHandsFreeLocked = true
            if let ctx = activeRecording {
                pillController.update(
                    state: .listening(
                        badge: pillBadge(for: ctx),
                        isHandsFree: true,
                        isCommandMode: false
                    )
                )
            }
        }
    }

    private func beginRecording(isCommandMode: Bool) async {
        errorDismissTask?.cancel()
        lastErrorMessage = nil

        let frontmostApp = ActiveAppDetector.captureFrontmostApp()
        let matchedRule = try? database?.rule(forBundleId: frontmostApp.bundleId)
        let stylePreset = matchedRule?.stylePreset ?? .smartDefault
        let forceOffline = settings.privateOfflineMode || (matchedRule?.forcePrivateOffline ?? false)

        var capturedSelection: String? = nil
        if isCommandMode {
            capturedSelection = await selectionCapturer.captureSelectedText(allowClipboardFallback: true)
        } else {
            // Fast zero-clipboard AX check so "Hey Levispr" wake phrase works without interrupting normal dictation
            capturedSelection = selectionCapturer.captureViaAccessibility()
        }

        let useLive = !forceOffline && settings.primaryEngine == .geminiLive && !isCommandMode && hasStoredAPIKey
        liveSessionReady = false

        let context = ActiveRecordingContext(
            frontmostApp: frontmostApp,
            matchedRule: matchedRule,
            stylePreset: stylePreset,
            forceOffline: forceOffline,
            isCommandMode: isCommandMode,
            capturedSelection: capturedSelection,
            usedLiveStream: useLive
        )
        activeRecording = context
        isHandsFreeLocked = false
        status = .listening
        pillViewModel.resetWaveform()

        do {
            try audioEngine.startRecording(preferredDeviceUID: settings.selectedMicrophoneUID)
        } catch {
            activeRecording = nil
            refreshStatus()
            showError(error.localizedDescription, canRetry: false)
            return
        }

        playChime("Tink")
        pillController.update(
            state: .listening(
                badge: pillBadge(for: context),
                isHandsFree: false,
                isCommandMode: isCommandMode
            )
        )

        if useLive, let apiKey = keychain.load(account: KeychainStore.geminiAPIKeyAccount) {
            let vocabTerms = vocabularyEntries.map(\.term)
            let langs = settings.languageCode.isEmpty ? [] : [settings.languageCode]
            let liveConfig = GeminiLiveConfig(
                customVocabulary: vocabTerms,
                languageCodes: langs,
                sourceText: isCommandMode ? capturedSelection : nil
            )
            Task { [weak self] in
                guard let self else { return }
                do {
                    try await self.liveClient.connect(apiKey: apiKey, config: liveConfig)
                    await MainActor.run {
                        self.liveSessionReady = true
                    }
                } catch {
                    await MainActor.run {
                        self.liveSessionReady = false
                    }
                }
            }
        }
    }

    private func cancelActiveRecording() {
        audioEngine.cancelRecording()
        if liveSessionReady {
            liveSessionReady = false
            Task { await liveClient.cancel() }
        }
        activeRecording = nil
        isHandsFreeLocked = false
        pillController.update(state: .hidden)
        refreshStatus()
    }

    private func finishRecordingAndProcess() async {
        guard let ctx = activeRecording else { return }
        activeRecording = nil
        isHandsFreeLocked = false

        let recorded = audioEngine.stopRecording()
        let wasStreaming = liveSessionReady
        liveSessionReady = false

        guard recorded.durationSeconds >= 0.15, !recorded.pcm16Data.isEmpty else {
            if wasStreaming {
                await liveClient.cancel()
            }
            pillController.update(state: .hidden)
            refreshStatus()
            return
        }

        await runTranscriptionPipeline(
            audio: recorded,
            app: ctx.frontmostApp,
            stylePreset: ctx.stylePreset,
            forceOffline: ctx.forceOffline,
            isCommandMode: ctx.isCommandMode,
            capturedSelection: ctx.capturedSelection,
            useActiveLiveStream: wasStreaming
        )
    }

    public func retryLastFailedDictation() async {
        guard let failed = lastFailedContext else { return }
        lastFailedContext = nil
        lastErrorMessage = nil
        await runTranscriptionPipeline(
            audio: failed.audio,
            app: failed.app,
            stylePreset: failed.stylePreset,
            forceOffline: failed.forceOffline,
            isCommandMode: failed.isCommandMode,
            capturedSelection: failed.capturedSelection,
            useActiveLiveStream: false
        )
    }

    private func runTranscriptionPipeline(
        audio: RecordedAudio,
        app: FrontmostAppSnapshot,
        stylePreset: StylePreset,
        forceOffline: Bool,
        isCommandMode: Bool,
        capturedSelection: String?,
        useActiveLiveStream: Bool
    ) async {
        status = .processing
        let badge = isCommandMode ? "Command" : (forceOffline ? "Offline" : settings.primaryEngine.pillBadge)
        pillController.update(state: .processing(badge: badge))

        let vocabTerms = vocabularyEntries.map(\.term)
        let languageCodes = settings.languageCode.isEmpty ? [] : [settings.languageCode]
        let apiKey = keychain.load(account: KeychainStore.geminiAPIKeyAccount) ?? ""

        do {
            var effectiveCommandMode = isCommandMode
            var transcription: TranscriptionResult

            if forceOffline {
                transcription = try await whisperEngine.transcribe(
                    wavData: audio.wavData,
                    variant: settings.selectedWhisperModel,
                    customBinaryPath: settings.whisperBinaryPath,
                    languageCode: settings.languageCode,
                    customVocabulary: vocabTerms
                )
            } else if useActiveLiveStream {
                do {
                    transcription = try await liveClient.finishAndCollectTranscript()
                } catch {
                    // Graceful fallback to batch gemini-transcribe-1 using the buffered WAV
                    transcription = try await transcribeBatchWithFallback(
                        wavData: audio.wavData,
                        apiKey: apiKey,
                        vocabTerms: vocabTerms,
                        languageCodes: languageCodes,
                        sourceText: isCommandMode ? capturedSelection : nil
                    )
                }
            } else {
                transcription = try await transcribeBatchWithFallback(
                    wavData: audio.wavData,
                    apiKey: apiKey,
                    vocabTerms: vocabTerms,
                    languageCodes: languageCodes,
                    sourceText: isCommandMode ? capturedSelection : nil
                )
            }

            // Wake-phrase Command Mode ("Hey Levispr ...") when triggered during standard dictation
            let wakeCheck = TextPostProcessor.extractWakePhraseCommand(from: transcription.text)
            if !effectiveCommandMode && wakeCheck.matched {
                effectiveCommandMode = true
                let selection = capturedSelection ?? selectionCapturer.captureViaAccessibility()
                if let selection, !selection.isEmpty {
                    if !forceOffline && !apiKey.isEmpty {
                        transcription = try await transcribeBatchWithFallback(
                            wavData: audio.wavData,
                            apiKey: apiKey,
                            vocabTerms: vocabTerms,
                            languageCodes: languageCodes,
                            sourceText: selection
                        )
                    } else if settings.stageBProvider != .disabled {
                        let rewritten = try await styleRewriter.rewrite(
                            text: selection,
                            style: .smartDefault,
                            provider: settings.stageBProvider,
                            apiKey: apiKey,
                            geminiFlashModel: settings.geminiFlashModel,
                            ollamaBaseURL: settings.ollamaBaseURL,
                            ollamaModel: settings.ollamaModel,
                            customInstruction: "Apply this voice editing instruction to the user text and return only the updated text: \(wakeCheck.stripped)"
                        )
                        transcription = TranscriptionResult(text: rewritten, engineUsed: transcription.engineUsed)
                    }
                } else {
                    transcription = TranscriptionResult(text: wakeCheck.stripped, engineUsed: transcription.engineUsed)
                }
            }

            let rawTranscript = transcription.text
            var styledText = rawTranscript

            // Optional Stage B Style Pass only when active app matches a custom style preset
            if !effectiveCommandMode && stylePreset.requiresStageBRewrite && settings.stageBProvider != .disabled {
                let effectiveStageBProvider: StageBProvider = (forceOffline && settings.stageBProvider == .geminiFlash)
                    ? .disabled
                    : settings.stageBProvider
                if effectiveStageBProvider != .disabled {
                    styledText = (try? await styleRewriter.rewrite(
                        text: rawTranscript,
                        style: stylePreset,
                        provider: effectiveStageBProvider,
                        apiKey: apiKey,
                        geminiFlashModel: settings.geminiFlashModel,
                        ollamaBaseURL: settings.ollamaBaseURL,
                        ollamaModel: settings.ollamaModel
                    )) ?? rawTranscript
                }
            }

            // Deterministic post-processing (voice commands, snippets, custom dictionary replacements)
            let postProcessed = TextPostProcessor.process(
                styledText,
                snippets: snippetEntries,
                vocabulary: vocabularyEntries
            )

            guard !postProcessed.text.isEmpty else {
                pillController.update(state: .hidden)
                refreshStatus()
                return
            }

            // Clipboard-safe paste + optional trailing Return
            await paster.pasteText(postProcessed.text, pressEnterAfterPaste: postProcessed.shouldPressEnter)

            lastDictationText = postProcessed.text
            lastFailedContext = nil
            lastErrorMessage = nil

            let record = DictationRecord(
                appBundleId: app.bundleId,
                appName: app.localizedName,
                rawText: rawTranscript,
                finalText: postProcessed.text,
                engine: transcription.engineUsed,
                mode: effectiveCommandMode ? "Command Mode" : stylePreset.displayName,
                isCommandMode: effectiveCommandMode,
                durationSeconds: audio.durationSeconds
            )
            try? database?.saveHistory(record)
            reloadAllStoreData()

            playChime("Glass")
            pillController.update(state: .hidden)
            refreshStatus()
        } catch {
            let message = error.localizedDescription
            lastFailedContext = FailedDictationContext(
                audio: audio,
                app: app,
                stylePreset: stylePreset,
                forceOffline: forceOffline,
                isCommandMode: isCommandMode,
                capturedSelection: capturedSelection,
                errorMessage: message
            )
            lastErrorMessage = message
            playChime("Basso")
            showError(message, canRetry: true)
            refreshStatus()
        }
    }

    private func transcribeBatchWithFallback(
        wavData: Data,
        apiKey: String,
        vocabTerms: [String],
        languageCodes: [String],
        sourceText: String?
    ) async throws -> TranscriptionResult {
        let request = TranscriptionRequest(
            wavData: wavData,
            customVocabulary: vocabTerms,
            languageCodes: languageCodes,
            sourceText: sourceText
        )

        do {
            let result = try await geminiClient.transcribe(request: request, apiKey: apiKey)
            if let updatedCount = try? database?.incrementDailyUsage() {
                dailyUsageCount = updatedCount
            }
            return result
        } catch let err as TranscriptionError where err.isFallbackEligible {
            if LocalWhisperEngine.isReady(
                variant: settings.selectedWhisperModel,
                customBinaryPath: settings.whisperBinaryPath
            ) {
                return try await whisperEngine.transcribe(
                    wavData: wavData,
                    variant: settings.selectedWhisperModel,
                    customBinaryPath: settings.whisperBinaryPath,
                    languageCode: settings.languageCode,
                    customVocabulary: vocabTerms
                )
            }
            throw err
        }
    }

    // MARK: - Whisper Model Manager

    public func downloadWhisperModel(_ variant: WhisperModelVariant) {
        guard whisperDownloadProgress[variant] == nil else { return }
        whisperDownloadProgress[variant] = 0.01
        whisperStatusMessage = "Downloading \(variant.rawValue)…"

        Task {
            do {
                _ = try await whisperEngine.downloadModel(variant) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.whisperDownloadProgress[variant] = progress
                    }
                }
                whisperDownloadProgress.removeValue(forKey: variant)
                whisperStatusMessage = "Downloaded \(variant.rawValue)."
                refreshWhisperStatus()
            } catch {
                whisperDownloadProgress.removeValue(forKey: variant)
                whisperStatusMessage = "Download failed: \(error.localizedDescription)"
            }
        }
    }

    public func deleteWhisperModel(_ variant: WhisperModelVariant) {
        try? LocalWhisperEngine.deleteModel(variant)
        whisperStatusMessage = "Removed \(variant.rawValue)."
    }

    // MARK: - Store CRUD Helpers

    public func updateHistorySearch(_ query: String) {
        historySearchQuery = query
        historyRecords = (try? database?.fetchHistory(searchQuery: query)) ?? []
    }

    public func deleteHistoryRecord(_ record: DictationRecord) {
        try? database?.deleteHistory(id: record.id)
        reloadAllStoreData()
    }

    public func clearHistory() {
        try? database?.clearHistory()
        reloadAllStoreData()
    }

    public func addVocabulary(term: String, replacement: String, caseSensitive: Bool) {
        let cleanedTerm = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTerm.isEmpty else { return }
        let entry = VocabularyEntry(
            term: cleanedTerm,
            replacement: replacement.trimmingCharacters(in: .whitespacesAndNewlines),
            caseSensitive: caseSensitive
        )
        do {
            try database?.saveVocabulary(entry)
            reloadAllStoreData()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    public func deleteVocabulary(_ entry: VocabularyEntry) {
        try? database?.deleteVocabulary(id: entry.id)
        reloadAllStoreData()
    }

    public func addSnippet(trigger: String, expansion: String) {
        let cleanedTrigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedExpansion = expansion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTrigger.isEmpty, !cleanedExpansion.isEmpty else { return }
        let entry = SnippetEntry(triggerPhrase: cleanedTrigger, expansion: cleanedExpansion)
        try? database?.saveSnippet(entry)
        reloadAllStoreData()
    }

    public func deleteSnippet(_ entry: SnippetEntry) {
        try? database?.deleteSnippet(id: entry.id)
        reloadAllStoreData()
    }

    public func saveAppRule(_ rule: AppRule) {
        try? database?.saveAppRule(rule)
        reloadAllStoreData()
    }

    public func deleteAppRule(_ rule: AppRule) {
        try? database?.deleteAppRule(id: rule.id)
        reloadAllStoreData()
    }

    // MARK: - Quick Actions & UI Helpers

    public func togglePrivateOfflineMode() {
        settings.privateOfflineMode.toggle()
        saveSettings()
    }

    public func toggleStreamingMode() {
        settings.primaryEngine = settings.primaryEngine == .geminiLive ? .geminiStandard : .geminiLive
        saveSettings()
    }

    public func copyToClipboard(_ text: String) {
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    public func copyLastDictation() {
        copyToClipboard(lastDictationText)
    }

    public func previewFloatingPill() {
        pillViewModel.pushAudioLevel(0.45)
        pillController.update(
            state: .listening(
                badge: settings.privateOfflineMode ? "Offline" : settings.primaryEngine.pillBadge,
                isHandsFree: false,
                isCommandMode: false
            )
        )
        Task {
            try? await Task.sleep(for: .seconds(2))
            if activeRecording == nil {
                pillController.update(state: .hidden)
            }
        }
    }

    private func showError(_ message: String, canRetry: Bool) {
        pillController.update(state: .error(message: message, canRetry: canRetry))
        errorDismissTask?.cancel()
        errorDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(canRetry ? 10 : 5))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self?.activeRecording == nil {
                    self?.pillController.update(state: .hidden)
                }
            }
        }
    }

    public func dismissErrorToast() {
        errorDismissTask?.cancel()
        pillController.update(state: .hidden)
    }

    private func pillBadge(for ctx: ActiveRecordingContext) -> String {
        if ctx.isCommandMode { return "Command" }
        if ctx.forceOffline { return "Offline" }
        if ctx.stylePreset != .smartDefault { return ctx.stylePreset.displayName }
        return settings.primaryEngine.pillBadge
    }

    private func playChime(_ soundName: String) {
        guard settings.playAudioChimes else { return }
        NSSound(named: NSSound.Name(soundName))?.play()
    }

    private func refreshStatus() {
        if activeRecording != nil {
            status = .listening
        } else {
            status = settings.privateOfflineMode ? .offline : .idle
        }
    }
}
