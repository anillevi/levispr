import LevisprCore
import SwiftUI

public struct EnginesPrivacyView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var revealAPIKey = false
    @State private var savedBanner = false

    private let localeOptions: [(label: String, code: String)] = [
        ("Auto-Detect (Recommended)", ""),
        ("English (US) — en-US", "en-US"),
        ("English (UK) — en-GB", "en-GB"),
        ("Spanish — es-ES", "es-ES"),
        ("French — fr-FR", "fr-FR"),
        ("German — de-DE", "de-DE"),
        ("Japanese — ja-JP", "ja-JP"),
        ("Portuguese (BR) — pt-BR", "pt-BR"),
        ("Turkish — tr-TR", "tr-TR")
    ]

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("AI Engines & Privacy")
                    .font(.title2.bold())
                Text("Configure Google Gemini Transcribe 1 (BYOK stored in macOS Keychain), Live Streaming, optional Stage B style formatting, and local Apple Silicon Metal Whisper fallback.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !coordinator.settings.acknowledgedFreeTierNotice {
                freeTierPrivacyNotice
            }

            apiKeyCard
            primaryEngineCard
            stageBCard
            localWhisperCard
        }
    }

    private var freeTierPrivacyNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(.yellow)
                Text("Google AI Studio Free Tier Privacy Notice")
                    .font(.subheadline.weight(.semibold))
            }
            Text("When using Google's Gemini Developer API free tier (300 requests/day), Google may use submitted audio and text data to improve its products. For sensitive dictation (passwords, banking, confidential notes), switch to Local Private Offline Mode with one click or configure Per-App Offline rules.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button("Switch to Local Private Mode") {
                    coordinator.settings.privateOfflineMode = true
                    coordinator.settings.acknowledgedFreeTierNotice = true
                    coordinator.saveSettings()
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.small)

                Button("I Understand") {
                    coordinator.acknowledgeFreeTierNotice()
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.yellow.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.yellow.opacity(0.35))
                )
        )
    }

    private var apiKeyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Google AI Studio API Key (macOS Keychain)", systemImage: "key.fill")
                    .font(.headline)
                Spacer()
                if coordinator.hasStoredAPIKey {
                    Label("Stored in Keychain", systemImage: "checkmark.seal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }
            }

            HStack(spacing: 8) {
                if revealAPIKey {
                    TextField("AIza…", text: $coordinator.apiKeyInput)
                        .textFieldStyle(.roundedBorder)
                } else {
                    SecureField("AIza…", text: $coordinator.apiKeyInput)
                        .textFieldStyle(.roundedBorder)
                }

                Button {
                    revealAPIKey.toggle()
                } label: {
                    Image(systemName: revealAPIKey ? "eye.slash" : "eye")
                }

                Button("Save Key") {
                    coordinator.saveAPIKey(coordinator.apiKeyInput)
                    savedBanner = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        savedBanner = false
                    }
                }
                .buttonStyle(.borderedProminent)
            }

            HStack {
                Text("Saved securely under Keychain service `com.levi.levispr`.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if savedBanner {
                    Text("Saved!")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }
                Spacer()
                if coordinator.hasStoredAPIKey {
                    Button("Remove Key", role: .destructive) {
                        coordinator.saveAPIKey("")
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private var primaryEngineCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Primary Transcription Engine")
                .font(.headline)

            Toggle("Private Offline Mode (100% Local Apple Silicon Whisper)", isOn: Binding(
                get: { coordinator.settings.privateOfflineMode },
                set: { val in
                    coordinator.settings.privateOfflineMode = val
                    coordinator.saveSettings()
                }
            ))
            .toggleStyle(.switch)

            Picker("Cloud Engine Mode", selection: Binding(
                get: { coordinator.settings.primaryEngine == .localOffline ? .geminiStandard : coordinator.settings.primaryEngine },
                set: { mode in
                    coordinator.settings.primaryEngine = mode
                    coordinator.saveSettings()
                }
            )) {
                Text("Standard Smart Mode — gemini-transcribe-1 (REST WAV, 300/day free)").tag(DictationEngineMode.geminiStandard)
                Text("Low-Latency Streaming — gemini-transcribe-live-1 (WebSocket PCM)").tag(DictationEngineMode.geminiLive)
            }
            .pickerStyle(.radioGroup)
            .disabled(coordinator.settings.privateOfflineMode)

            Picker("Language Hint (BCP-47)", selection: Binding(
                get: { coordinator.settings.languageCode },
                set: { code in
                    coordinator.settings.languageCode = code
                    coordinator.saveSettings()
                }
            )) {
                ForEach(localeOptions, id: \.code) { option in
                    Text(option.label).tag(option.code)
                }
            }
            .frame(maxWidth: 340)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private var stageBCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Optional Stage B Custom Style Rewrite")
                .font(.headline)
            Text("Runs only when the frontmost app matches a custom style preset (Developer Mode, Casual Chat, Formal Email, or Structured Notes).")
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker("Stage B Provider", selection: Binding(
                get: { coordinator.settings.stageBProvider },
                set: { provider in
                    coordinator.settings.stageBProvider = provider
                    coordinator.saveSettings()
                }
            )) {
                ForEach(StageBProvider.allCases) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .frame(maxWidth: 320)

            if coordinator.settings.stageBProvider == .geminiFlash {
                TextField("Gemini Flash Model", text: Binding(
                    get: { coordinator.settings.geminiFlashModel },
                    set: { val in
                        coordinator.settings.geminiFlashModel = val
                        coordinator.saveSettings()
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
            } else if coordinator.settings.stageBProvider == .ollama {
                HStack(spacing: 10) {
                    TextField("Ollama URL", text: Binding(
                        get: { coordinator.settings.ollamaBaseURL },
                        set: { val in
                            coordinator.settings.ollamaBaseURL = val
                            coordinator.saveSettings()
                        }
                    ))
                    .textFieldStyle(.roundedBorder)

                    TextField("Model (e.g. llama3.2)", text: Binding(
                        get: { coordinator.settings.ollamaModel },
                        set: { val in
                            coordinator.settings.ollamaModel = val
                            coordinator.saveSettings()
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private var localWhisperCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Local Metal Whisper (Apple Silicon Offline Fallback)", systemImage: "desktopcomputer")
                    .font(.headline)
                Spacer()
                Button("Re-check Binary") {
                    coordinator.refreshWhisperStatus()
                }
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                Image(systemName: coordinator.whisperBinaryDetectedPath != nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(coordinator.whisperBinaryDetectedPath != nil ? .green : .orange)
                if let path = coordinator.whisperBinaryDetectedPath {
                    Text("whisper-cli detected at \(path)")
                        .font(.caption.monospaced())
                } else {
                    Text("whisper-cli not found. Install via `brew install whisper-cpp` or set a custom binary path below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            TextField("Optional custom whisper-cli path (leave blank for auto-detect)", text: Binding(
                get: { coordinator.settings.whisperBinaryPath },
                set: { path in
                    coordinator.settings.whisperBinaryPath = path
                    coordinator.saveSettings()
                }
            ))
            .textFieldStyle(.roundedBorder)

            Picker("Active Local Model", selection: Binding(
                get: { coordinator.settings.selectedWhisperModel },
                set: { variant in
                    coordinator.settings.selectedWhisperModel = variant
                    coordinator.saveSettings()
                }
            )) {
                ForEach(WhisperModelVariant.allCases) { variant in
                    Text(variant.displayName).tag(variant)
                }
            }
            .frame(maxWidth: 380)

            VStack(spacing: 8) {
                ForEach(WhisperModelVariant.allCases) { variant in
                    whisperModelRow(variant)
                }
            }

            if let msg = coordinator.whisperStatusMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private func whisperModelRow(_ variant: WhisperModelVariant) -> some View {
        let downloaded = LocalWhisperEngine.isModelDownloaded(variant)
        let progress = coordinator.whisperDownloadProgress[variant]

        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(variant.displayName)
                    .font(.subheadline.weight(.medium))
                Text(variant.rawValue)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer()

            if let progress {
                ProgressView(value: progress)
                    .frame(width: 120)
                Text("\(Int(progress * 100))%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 36, alignment: .trailing)
            } else if downloaded {
                Label("Downloaded", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                Button("Remove", role: .destructive) {
                    coordinator.deleteWhisperModel(variant)
                }
                .controlSize(.small)
            } else {
                Button("Download") {
                    coordinator.downloadWhisperModel(variant)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .textBackgroundColor).opacity(0.6))
        )
    }
}
