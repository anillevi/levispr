import AppKit
import LevisprCore
import SwiftUI

@MainActor
public final class FloatingPillPanel: NSPanel {
    public init(contentView: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 64),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.contentView = contentView
        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isMovable = false
        self.hidesOnDeactivate = false
        self.isFloatingPanel = true
        self.becomesKeyOnlyIfNeeded = true
        self.animationBehavior = .none
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public func positionBottomCenterOnActiveScreen(bottomMargin: CGFloat = 28) {
        let screen = Self.activeScreen() ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }

        let visibleFrame = screen.visibleFrame
        let size = frame.size
        let originX = visibleFrame.midX - (size.width / 2.0)
        let originY = visibleFrame.minY + bottomMargin
        setFrameOrigin(NSPoint(x: round(originX), y: round(originY)))
    }

    public func showNonActivating(interactive: Bool) {
        ignoresMouseEvents = !interactive
        positionBottomCenterOnActiveScreen()
        alphaValue = 1.0
        orderFrontRegardless()
    }

    public func hidePill() {
        orderOut(nil)
    }

    private static func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) {
            return screen
        }
        return NSScreen.main
    }
}

@MainActor
public final class FloatingPillController {
    private var panel: FloatingPillPanel?
    private let model: FloatingPillViewModel

    public init(model: FloatingPillViewModel) {
        self.model = model
    }

    public func update(state: PillDisplayState) {
        model.state = state
        switch state {
        case .hidden:
            panel?.hidePill()
        case .listening(_, let isHandsFree, _):
            ensurePanel()
            resizePanel(width: 300, height: 60)
            panel?.showNonActivating(interactive: isHandsFree)
        case .processing:
            ensurePanel()
            resizePanel(width: 280, height: 60)
            panel?.showNonActivating(interactive: false)
        case .error(_, let canRetry):
            ensurePanel()
            resizePanel(width: 380, height: 68)
            panel?.showNonActivating(interactive: canRetry)
        }
    }

    private func ensurePanel() {
        if panel != nil { return }
        let hostingView = NSHostingView(rootView: FloatingPillView(model: model))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel = FloatingPillPanel(contentView: hostingView)
    }

    private func resizePanel(width: CGFloat, height: CGFloat) {
        guard let panel else { return }
        panel.setContentSize(NSSize(width: width, height: height))
    }
}
