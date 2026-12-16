import LevisprCore
import SwiftUI

public struct ModesAppsView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var showingAddRuleSheet = false
    @State private var newBundleId = ""
    @State private var newAppName = ""
    @State private var newStyle: StylePreset = .developer
    @State private var newForcePrivate = false
    @State private var runningApps: [RunningAppInfo] = []

    public var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Modes & Per-App Auto-Routing")
                    .font(.title2.bold())
                Text("Levispr detects the frontmost macOS app when you press the hotkey to automatically apply a writing style or enforce Private Offline Mode.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            builtInStylesSection
            perAppRulesSection
        }
        .sheet(isPresented: $showingAddRuleSheet) {
            addRuleSheet
        }
    }

    private var builtInStylesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Built-In Styles")
                .font(.headline)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                ForEach(StylePreset.allCases) { preset in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(preset.displayName)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(preset.requiresStageBRewrite ? "Stage B" : "Single-Call")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.cyan.opacity(0.16)))
                                .foregroundStyle(.cyan)
                        }
                        Text(preset.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )
                }
            }
        }
    }

    private var perAppRulesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Per-App Routing Rules")
                    .font(.headline)
                Spacer()
                Button {
                    runningApps = ActiveAppDetector.runningRegularApps()
                    newBundleId = ""
                    newAppName = ""
                    newStyle = .developer
                    newForcePrivate = false
                    showingAddRuleSheet = true
                } label: {
                    Label("Add App Rule", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            VStack(spacing: 8) {
                ForEach(coordinator.appRules) { rule in
                    appRuleRow(rule)
                }
            }
        }
    }

    private func appRuleRow(_ rule: AppRule) -> some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { rule.enabled },
                set: { enabled in
                    var updated = rule
                    updated.enabled = enabled
                    coordinator.saveAppRule(updated)
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)

            if let icon = ActiveAppDetector.icon(forBundleId: rule.bundleId) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 22, height: 22)
            } else {
                Image(systemName: "app.dashed")
                    .frame(width: 22, height: 22)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(rule.appName)
                    .font(.subheadline.weight(.semibold))
                Text(rule.bundleId)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Picker("Style", selection: Binding(
                get: { rule.stylePreset },
                set: { preset in
                    var updated = rule
                    updated.stylePreset = preset
                    coordinator.saveAppRule(updated)
                }
            )) {
                ForEach(StylePreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }
            .labelsHidden()
            .frame(width: 155)

            Toggle("Private Offline", isOn: Binding(
                get: { rule.forcePrivateOffline },
                set: { forced in
                    var updated = rule
                    updated.forcePrivateOffline = forced
                    coordinator.saveAppRule(updated)
                }
            ))
            .toggleStyle(.checkbox)
            .font(.caption)

            Button(role: .destructive) {
                coordinator.deleteAppRule(rule)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }

    private var addRuleSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add Per-App Auto-Mode Rule")
                .font(.headline)

            if !runningApps.isEmpty {
                Menu("Pick from Running Apps…") {
                    ForEach(runningApps) { app in
                        Button("\(app.name) (\(app.bundleId))") {
                            newAppName = app.name
                            newBundleId = app.bundleId
                        }
                    }
                }
            }

            TextField("App Name (e.g. Xcode)", text: $newAppName)
                .textFieldStyle(.roundedBorder)

            TextField("macOS Bundle ID (e.g. com.apple.dt.Xcode)", text: $newBundleId)
                .textFieldStyle(.roundedBorder)

            Picker("Auto Style", selection: $newStyle) {
                ForEach(StylePreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }

            Toggle("Force Private Offline Mode (Local Whisper only)", isOn: $newForcePrivate)

            HStack {
                Spacer()
                Button("Cancel") { showingAddRuleSheet = false }
                Button("Save Rule") {
                    let trimmedID = newBundleId.trimmingCharacters(in: .whitespacesAndNewlines)
                    let trimmedName = newAppName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedID.isEmpty else { return }
                    let rule = AppRule(
                        bundleId: trimmedID,
                        appName: trimmedName.isEmpty ? trimmedID : trimmedName,
                        stylePreset: newStyle,
                        forcePrivateOffline: newForcePrivate
                    )
                    coordinator.saveAppRule(rule)
                    showingAddRuleSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(newBundleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
