import AppKit
import Foundation

public struct FrontmostAppSnapshot: Sendable, Equatable {
    public let bundleId: String
    public let localizedName: String
    public let pid: pid_t

    public init(bundleId: String, localizedName: String, pid: pid_t) {
        self.bundleId = bundleId
        self.localizedName = localizedName
        self.pid = pid
    }
}

public struct RunningAppInfo: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { bundleId }
    public let bundleId: String
    public let name: String

    public init(bundleId: String, name: String) {
        self.bundleId = bundleId
        self.name = name
    }
}

@MainActor
public enum ActiveAppDetector {
    public static func captureFrontmostApp() -> FrontmostAppSnapshot {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            return FrontmostAppSnapshot(bundleId: "unknown", localizedName: "Unknown App", pid: 0)
        }
        return FrontmostAppSnapshot(
            bundleId: app.bundleIdentifier ?? "unknown",
            localizedName: app.localizedName ?? app.bundleIdentifier ?? "Unknown App",
            pid: app.processIdentifier
        )
    }

    public static func icon(forBundleId bundleId: String) -> NSImage? {
        guard !bundleId.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    public static func runningRegularApps() -> [RunningAppInfo] {
        var seen = Set<String>()
        var result: [RunningAppInfo] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bundleId = app.bundleIdentifier, !seen.contains(bundleId) else { continue }
            seen.insert(bundleId)
            result.append(RunningAppInfo(bundleId: bundleId, name: app.localizedName ?? bundleId))
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
