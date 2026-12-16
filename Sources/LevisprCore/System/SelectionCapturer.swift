import AppKit
@preconcurrency import ApplicationServices
import Carbon.HIToolbox
import Foundation

@MainActor
public final class SelectionCapturer {
    private let paster: ClipboardPaster

    public init(paster: ClipboardPaster = ClipboardPaster()) {
        self.paster = paster
    }

    /// Fast, zero-clipboard check via macOS Accessibility API (`kAXSelectedTextAttribute`).
    public func captureViaAccessibility() -> String? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        let focusStatus = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedObj
        )
        guard focusStatus == .success, let focusedElement = focusedObj else {
            return nil
        }

        var selectedTextObj: CFTypeRef?
        let axElement = focusedElement as! AXUIElement
        let textStatus = AXUIElementCopyAttributeValue(
            axElement,
            kAXSelectedTextAttribute as CFString,
            &selectedTextObj
        )
        guard textStatus == .success,
              let selected = selectedTextObj as? String,
              !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return selected
    }

    /// Attempts AXUIElement selection capture first, falling back to a clipboard-safe `Cmd+C`
    /// capture for Electron/web apps that do not expose `kAXSelectedTextAttribute`.
    public func captureSelectedText(allowClipboardFallback: Bool = true) async -> String? {
        if let axText = captureViaAccessibility() {
            return axText
        }
        guard allowClipboardFallback else { return nil }

        let pasteboard = NSPasteboard.general
        let snapshot = paster.snapshotPasteboard(pasteboard)
        let beforeCount = pasteboard.changeCount

        paster.sendKeyPress(virtualKey: CGKeyCode(kVK_ANSI_C), flags: .maskCommand)
        try? await Task.sleep(for: .milliseconds(120))

        var captured: String? = nil
        if pasteboard.changeCount != beforeCount {
            if let text = pasteboard.string(forType: .string),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                captured = text
            }
        }

        paster.restorePasteboard(snapshot, to: pasteboard)
        return captured
    }
}
