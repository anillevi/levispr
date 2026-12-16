import AppKit
import LevisprCore
import SwiftUI

public struct HomeHistoryView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var showRawTextIDs: Set<String> = []

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            headerSection
            usageMeterCard

            if let failed = coordinator.lastFailedContext {
                retryBanner(failed)
            }

            scratchpadCard
            historySection
        }
    }

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Home & History")
                    .font(.title2.bold())
                Text("Hold \(coordinator.settings.primaryHotkey.displayName) to dictate, double-tap for hands-free lock, or press Esc to cancel.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await coordinator.toggleManualRecordingFromUI() }
            } label: {
                Label(
                    coordinator.status == .listening ? "Stop Recording" : "Start Dictation",
                    systemImage: coordinator.status == .listening ? "stop.circle.fill" : "mic.fill"
                )
            }
            .buttonStyle(.borderedProminent)
            .tint(coordinator.status == .listening ? .red : .cyan)
        }
    }

    private var usageMeterCard: some View {
        let ratio = min(Double(coordinator.dailyUsageCount) / Double(coordinator.dailyUsageLimit), 1.0)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Gemini Transcribe 1 Daily Free-Tier Usage", systemImage: "gauge.with.dots.needle.33percent")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(coordinator.dailyUsageCount) / \(coordinator.dailyUsageLimit) requests")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(ratio >= 0.9 ? .orange : .primary)
            }

            ProgressView(value: ratio)
                .tint(ratio >= 0.9 ? .orange : .cyan)

            HStack {
                Text("Resets daily at midnight Pacific Time (30 RPM limit). Live streaming & Local Offline do not count toward this cap.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if coordinator.settings.privateOfflineMode {
                    Label("Private Offline Active", systemImage: "lock.shield.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private func retryBanner(_ failed: FailedDictationContext) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.clockwise.circle.fill")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Last dictation buffered in memory (zero-loss retry ready)")
                    .font(.subheadline.weight(.semibold))
                Text(failed.errorMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Retry Now") {
                Task { await coordinator.retryLastFailedDictation() }
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.35))
                )
        )
    }

    private var scratchpadCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Quick Dictation Scratchpad", systemImage: "square.and.pencil")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Copy") {
                    coordinator.copyToClipboard(coordinator.scratchpadText)
                }
                .controlSize(.small)
                .disabled(coordinator.scratchpadText.isEmpty)

                Button("Clear") {
                    coordinator.scratchpadText = ""
                }
                .controlSize(.small)
                .disabled(coordinator.scratchpadText.isEmpty)
            }

            TextEditor(text: $coordinator.scratchpadText)
                .font(.body)
                .frame(minHeight: 84, maxHeight: 120)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.secondary.opacity(0.2))
                )
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Dictation History")
                    .font(.headline)
                Spacer()
                TextField("Search transcripts or apps…", text: Binding(
                    get: { coordinator.historySearchQuery },
                    set: { coordinator.updateHistorySearch($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)

                if !coordinator.historyRecords.isEmpty {
                    Button("Clear All", role: .destructive) {
                        coordinator.clearHistory()
                    }
                    .controlSize(.small)
                }
            }

            if coordinator.historyRecords.isEmpty {
                ContentUnavailableView(
                    "No Dictations Yet",
                    systemImage: "waveform.badge.mic",
                    description: Text("Hold \(coordinator.settings.primaryHotkey.displayName) in any app to start dictating.")
                )
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(coordinator.historyRecords) { record in
                        historyRow(record)
                    }
                }
            }
        }
    }

    private func historyRow(_ record: DictationRecord) -> some View {
        let showingRaw = showRawTextIDs.contains(record.id)
        let displayedText = showingRaw ? record.rawText : record.finalText

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let icon = ActiveAppDetector.icon(forBundleId: record.appBundleId) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 18, height: 18)
                } else {
                    Image(systemName: "app.dashed")
                        .frame(width: 18, height: 18)
                }

                Text(record.appName)
                    .font(.subheadline.weight(.semibold))

                Text(record.mode)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill((record.isCommandMode ? Color.purple : Color.cyan).opacity(0.18)))
                    .foregroundStyle(record.isCommandMode ? .purple : .cyan)

                Text(record.engine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer()

                Text(record.createdAt, format: .dateTime.month().day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if record.rawText != record.finalText {
                    Button(showingRaw ? "Cleaned" : "Raw") {
                        if showingRaw {
                            showRawTextIDs.remove(record.id)
                        } else {
                            showRawTextIDs.insert(record.id)
                        }
                    }
                    .controlSize(.mini)
                }

                Button {
                    coordinator.copyToClipboard(displayedText)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Copy text")

                Button(role: .destructive) {
                    coordinator.deleteHistoryRecord(record)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete entry")
            }

            Text(displayedText)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}
