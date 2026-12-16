import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

public struct PasteboardSnapshot: Sendable {
    public let items: [[NSPasteboard.PasteboardType: Data]]

    public init(items: [[NSPasteboard.PasteboardType: Data]]) {
        self.items = items
    }
}

@MainActor
public final class ClipboardPaster {
    public init() {}

    public func snapshotPasteboard(_ pasteboard: NSPasteboard = .general) -> PasteboardSnapshot {
        let items: [[NSPasteboard.PasteboardType: Data]] = (pasteboard.pasteboardItems ?? []).map { item in
            var map: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    map[type] = data
                }
            }
            return map
        }
        return PasteboardSnapshot(items: items)
    }

    public func restorePasteboard(_ snapshot: PasteboardSnapshot, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        guard !snapshot.items.isEmpty else { return }

        let restoredItems: [NSPasteboardItem] = snapshot.items.map { dataByType in
            let item = NSPasteboardItem()
            for (type, data) in dataByType {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restoredItems)
    }

    /// Clipboard-safe paste: snapshots NSPasteboard.general, writes `text`, fires Cmd+V,
    /// waits 150ms, optionally fires a Return key event, and restores the original pasteboard contents.
    public func pasteText(
        _ text: String,
        pressEnterAfterPaste: Bool = false,
        restoreDelayMilliseconds: UInt64 = 150
    ) async {
        let pasteboard = NSPasteboard.general
        let snapshot = snapshotPasteboard(pasteboard)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        sendKeyPress(virtualKey: CGKeyCode(kVK_ANSI_V), flags: .maskCommand)

        try? await Task.sleep(for: .milliseconds(restoreDelayMilliseconds))

        if pressEnterAfterPaste {
            sendKeyPress(virtualKey: CGKeyCode(kVK_Return), flags: [])
            try? await Task.sleep(for: .milliseconds(30))
        }

        restorePasteboard(snapshot, to: pasteboard)
    }

    public func sendKeyPress(virtualKey: CGKeyCode, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false) else {
            return
        }
        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
