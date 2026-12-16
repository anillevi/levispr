import LevisprCore
import SwiftUI

public struct PermissionsOnboardingView: View {
    let snapshot: PermissionsSnapshot
    let onRequestMicrophone: () -> Void
    let onOpenMicrophoneSettings: () -> Void
    let onPromptAccessibility: () -> Void
    let onOpenAccessibilitySettings: () -> Void
    let onRefresh: () -> Void

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "checkmark.shield.fill")
                    .font(.title2)
                    .foregroundStyle(.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text("macOS Permissions Setup")
                        .font(.headline)
                    Text("Levispr requires Microphone and Accessibility access to record voice and paste cleanly without stealing focus.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh", action: onRefresh)
                    .controlSize(.small)
            }

            Divider()

            permissionRow(
                title: "Microphone Access",
                description: "Captures 16 kHz mono audio for Gemini Transcribe 1 and Local Whisper.",
                granted: snapshot.microphone == .granted,
                statusText: snapshot.microphone == .granted ? "Granted" : (snapshot.microphone == .denied ? "Denied" : "Not Requested"),
                primaryActionTitle: snapshot.microphone == .notDetermined ? "Grant Access" : "Open Settings",
                primaryAction: snapshot.microphone == .notDetermined ? onRequestMicrophone : onOpenMicrophoneSettings
            )

            permissionRow(
                title: "Accessibility Access",
                description: "Enables global hotkeys (Right ⌥ / Fn), selected text capture for Command Mode, and clipboard-safe Cmd+V pasting.",
                granted: snapshot.accessibility,
                statusText: snapshot.accessibility ? "Granted" : "Required",
                primaryActionTitle: "Open Accessibility Settings",
                primaryAction: {
                    onPromptAccessibility()
                    onOpenAccessibilitySettings()
                }
            )
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.2))
                )
        )
    }

    private func permissionRow(
        title: String,
        description: String,
        granted: Bool,
        statusText: String,
        primaryActionTitle: String,
        primaryAction: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? .green : .orange)
                .font(.title3)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(statusText)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill((granted ? Color.green : Color.orange).opacity(0.18)))
                        .foregroundStyle(granted ? .green : .orange)
                }
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !granted {
                Button(primaryActionTitle, action: primaryAction)
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}
