import AppKit
import LevisprCore
import SwiftUI

public struct GeneralHotkeysView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var isRecordingHotkey = false
    @State private var keyMonitor: Any? = nil

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("General & Global Hotkeys")
                    .font(.title2.bold())
                Text("Bind a bare single modifier key for Push-to-Talk & 300ms double-tap Hands-Free Lock without disrupting normal modifier shortcuts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            hotkeyCard
            audioCard
            systemCard
        }
        .onDisappear {
            stopHotkeyRecorder()
        }
    }

    private var hotkeyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Global Hotkey Engine (CGEventTap)", systemImage: "keyboard")
                    .font(.headline)
                Spacer()
                Label(
                    coordinator.hotkeyMonitorActive ? "Tap Active" : "Requires Accessibility",
                    systemImage: coordinator.hotkeyMonitorActive ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(coordinator.hotkeyMonitorActive ? .green : .orange)
            }

            HStack(spacing: 12) {
                Picker("Primary Dictation Key", selection: Binding(
                    get: { coordinator.settings.primaryHotkey },
                    set: { binding in
                        coordinator.settings.primaryHotkey = binding
                        coordinator.saveSettings()
                    }
                )) {
                    ForEach(HotkeyBinding.allCases) { binding in
                        Text(binding.displayName).tag(binding)
                    }
                }
                .frame(maxWidth: 320)

                Button(isRecordingHotkey ? "Press Right ⌥ / Fn / ⌘ / ⌃…" : "Record Modifier") {
                    if isRecordingHotkey {
                        stopHotkeyRecorder()
                    } else {
                        startHotkeyRecorder()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Picker("Command Mode Secondary Hotkey", selection: Binding(
                get: { coordinator.settings.commandHotkey },
                set: { binding in
                    coordinator.settings.commandHotkey = binding
                    coordinator.saveSettings()
                }
            )) {
                ForEach(CommandHotkeyBinding.allCases) { binding in
                    Text(binding.displayName).tag(binding)
                }
            }
            .frame(maxWidth: 380)

            VStack(alignment: .leading, spacing: 4) {
                Text("• Hold primary key: Push-to-Talk (release to transcribe & paste).")
                Text("• Double-tap within 300ms: Hands-Free Lock (tap again to finish).")
                Text("• Press Esc while recording: Cancel without pasting.")
                Text("• Normal combos (e.g. Option+Arrow, Fn+F1) pass through uninterrupted.")
                Text("• Say \"Hey Levispr …\" with highlighted text or use the Command hotkey for in-place rewriting.")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private var audioCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Microphone & Feedback", systemImage: "mic")
                    .font(.headline)
                Spacer()
                Button("Refresh Devices") {
                    coordinator.refreshMicrophones()
                }
                .controlSize(.small)
            }

            Picker("Input Microphone", selection: Binding(
                get: { coordinator.settings.selectedMicrophoneUID },
                set: { uid in
                    coordinator.settings.selectedMicrophoneUID = uid
                    coordinator.saveSettings()
                }
            )) {
                Text("System Default Microphone").tag("")
                ForEach(coordinator.availableMicrophones) { device in
                    Text(device.name).tag(device.id)
                }
            }
            .frame(maxWidth: 380)

            Toggle("Play subtle macOS audio chimes on start, lock, and completion", isOn: Binding(
                get: { coordinator.settings.playAudioChimes },
                set: { enabled in
                    coordinator.settings.playAudioChimes = enabled
                    coordinator.saveSettings()
                }
            ))

            Button("Preview Floating Pill (Non-Focus-Stealing)") {
                coordinator.previewFloatingPill()
            }
            .controlSize(.small)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private var systemCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Startup & System", systemImage: "gearshape")
                .font(.headline)

            Toggle("Launch Levispr at Login (SMAppService)", isOn: Binding(
                get: { coordinator.settings.launchAtLogin },
                set: { enabled in
                    coordinator.setLaunchAtLogin(enabled)
                }
            ))

            if let error = coordinator.lastErrorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private func startHotkeyRecorder() {
        isRecordingHotkey = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            if let matched = HotkeyBinding.allCases.first(where: { $0.keyCode == event.keyCode }) {
                coordinator.settings.primaryHotkey = matched
                coordinator.saveSettings()
                stopHotkeyRecorder()
            }
            return event
        }
    }

    private func stopHotkeyRecorder() {
        isRecordingHotkey = false
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}
