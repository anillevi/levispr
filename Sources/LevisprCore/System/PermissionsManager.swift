import AVFoundation
import AppKit
@preconcurrency import ApplicationServices
import Foundation

public enum PermissionStatus: String, Sendable, Equatable {
    case granted
    case denied
    case notDetermined
}

public struct PermissionsSnapshot: Sendable, Equatable {
    public let microphone: PermissionStatus
    public let accessibility: Bool

    public init(microphone: PermissionStatus, accessibility: Bool) {
        self.microphone = microphone
        self.accessibility = accessibility
    }

    public var allGranted: Bool {
        microphone == .granted && accessibility
    }
}

@MainActor
public final class PermissionsManager {
    public static let microphoneSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
    )!
    public static let accessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!

    public init() {}

    public func currentSnapshot() -> PermissionsSnapshot {
        PermissionsSnapshot(
            microphone: microphoneStatus(),
            accessibility: isAccessibilityGranted(prompt: false)
        )
    }

    public func microphoneStatus() -> PermissionStatus {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return .granted
        case .denied, .restricted:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .denied
        }
    }

    public func requestMicrophoneAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    public func isAccessibilityGranted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    public func openMicrophoneSettings() {
        NSWorkspace.shared.open(Self.microphoneSettingsURL)
    }

    public func openAccessibilitySettings() {
        NSWorkspace.shared.open(Self.accessibilitySettingsURL)
    }
}
