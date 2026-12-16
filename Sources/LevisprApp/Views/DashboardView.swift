import LevisprCore
import SwiftUI

public enum DashboardSection: String, CaseIterable, Identifiable {
    case homeHistory = "Home & History"
    case modesApps = "Modes & Apps"
    case dictionarySnippets = "Dictionary & Snippets"
    case enginesPrivacy = "Engines & Privacy"
    case generalHotkeys = "General & Hotkeys"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .homeHistory: return "clock.arrow.circlepath"
        case .modesApps: return "apps.iphone"
        case .dictionarySnippets: return "text.book.closed"
        case .enginesPrivacy: return "cpu"
        case .generalHotkeys: return "keyboard"
        }
    }
}

public struct DashboardView: View {
    @Bindable var coordinator: AppCoordinator
    @State private var selection: DashboardSection = .homeHistory

    public var body: some View {
        NavigationSplitView {
            List(DashboardSection.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.icon)
                    .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 195, ideal: 215, max: 240)
            .listStyle(.sidebar)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !coordinator.permissions.allGranted {
                        PermissionsOnboardingView(
                            snapshot: coordinator.permissions,
                            onRequestMicrophone: { coordinator.requestMicrophone() },
                            onOpenMicrophoneSettings: { coordinator.openMicrophoneSettings() },
                            onPromptAccessibility: { coordinator.promptAccessibility() },
                            onOpenAccessibilitySettings: { coordinator.openAccessibilitySettings() },
                            onRefresh: { coordinator.refreshPermissions() }
                        )
                    }

                    switch selection {
                    case .homeHistory:
                        HomeHistoryView(coordinator: coordinator)
                    case .modesApps:
                        ModesAppsView(coordinator: coordinator)
                    case .dictionarySnippets:
                        DictionarySnippetsView(coordinator: coordinator)
                    case .enginesPrivacy:
                        EnginesPrivacyView(coordinator: coordinator)
                    case .generalHotkeys:
                        GeneralHotkeysView(coordinator: coordinator)
                    }
                }
                .padding(24)
            }
        }
        .frame(minWidth: 800, minHeight: 560)
        .onAppear {
            coordinator.refreshPermissions()
            coordinator.reloadAllStoreData()
        }
    }
}
