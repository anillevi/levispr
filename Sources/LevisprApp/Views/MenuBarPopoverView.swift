import AppKit
import LevisprCore
import SwiftUI

public struct MenuBarPopoverView: View {
    @Bindable var coordinator: AppCoordinator
    let onOpenDashboard: () -> Void

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: coordinator.status.sfSymbol)
                    .foregroundStyle(statusColor)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Levispr")
                        .font(.headline)
                    Text(coordinator.status.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(coordinator.settings.primaryHotkey.displayName)
                    .font(.caption2.monospaced())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.15)))
            }

            if !coordinator.permissions.allGranted {
                Button {
                    onOpenDashboard()
                } label: {
                    Label("Complete macOS Permissions Setup", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
            }

            Divider()

            Toggle(isOn: Binding(
                get: { coordinator.settings.privateOfflineMode },
                set: { _ in coordinator.togglePrivateOfflineMode() }
            )) {
                Label("Private Offline Mode", systemImage: "lock.shield")
            }
            .toggleStyle(.switch)

            Toggle(isOn: Binding(
                get: { coordinator.settings.primaryEngine == .geminiLive },
                set: { _ in coordinator.toggleStreamingMode() }
            )) {
                Label("Streaming Mode (live-1)", systemImage: "bolt.horizontal")
            }
            .toggleStyle(.switch)
            .disabled(coordinator.settings.privateOfflineMode)

            Divider()

            Button {
                coordinator.copyLastDictation()
            } label: {
                Label("Copy Last Dictation", systemImage: "doc.on.doc")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .disabled(coordinator.lastDictationText.isEmpty)

            Button {
                coordinator.previewFloatingPill()
            } label: {
                Label("Preview Floating Pill", systemImage: "waveform")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Button {
                onOpenDashboard()
            } label: {
                Label("Open Levispr Dashboard", systemImage: "macwindow")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            Divider()

            Button(role: .destructive) {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Quit Levispr", systemImage: "power")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(width: 270)
    }

    private var statusColor: Color {
        switch coordinator.status {
        case .idle: return .primary
        case .listening: return .red
        case .processing: return .cyan
        case .offline: return .green
        }
    }
}
