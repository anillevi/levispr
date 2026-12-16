import Foundation

public enum HotkeyAction: Equatable, Sendable {
    case none
    case startRecording(isCommandMode: Bool)
    case lockHandsFree
    case finishRecording
    case cancelRecording
}

public enum HotkeyState: Equatable, Sendable {
    case idle
    case pushToTalk(startedAt: TimeInterval, isCommandMode: Bool)
    case awaitingSecondTap(releasedAt: TimeInterval, isCommandMode: Bool)
    case handsFreeLocked(isCommandMode: Bool)
    case comboSuppressed
}

/// Pure, deterministic state machine for bare single-modifier Push-to-Talk,
/// 300ms double-tap Hands-Free Lock, Esc cancellation, and combo pass-through.
public struct HotkeyStateMachine: Sendable {
    public private(set) var state: HotkeyState = .idle
    public let doubleTapWindow: TimeInterval
    public let minimumHoldDuration: TimeInterval

    public init(
        doubleTapWindow: TimeInterval = 0.30,
        minimumHoldDuration: TimeInterval = 0.28
    ) {
        self.doubleTapWindow = doubleTapWindow
        self.minimumHoldDuration = minimumHoldDuration
    }

    /// Call when the bound bare modifier transitions from up -> down (with no other modifiers active).
    public mutating func handleModifierDown(at timestamp: TimeInterval, isCommandMode: Bool = false) -> HotkeyAction {
        switch state {
        case .idle:
            state = .pushToTalk(startedAt: timestamp, isCommandMode: isCommandMode)
            return .startRecording(isCommandMode: isCommandMode)

        case .awaitingSecondTap(let releasedAt, let previousCommandMode):
            if (timestamp - releasedAt) <= doubleTapWindow {
                let effectiveCommand = isCommandMode || previousCommandMode
                state = .handsFreeLocked(isCommandMode: effectiveCommand)
                return .lockHandsFree
            } else {
                state = .pushToTalk(startedAt: timestamp, isCommandMode: isCommandMode)
                return .startRecording(isCommandMode: isCommandMode)
            }

        case .handsFreeLocked:
            // Tapping the modifier again while locked stops hands-free recording.
            state = .idle
            return .finishRecording

        case .pushToTalk, .comboSuppressed:
            return .none
        }
    }

    /// Call when the bound bare modifier transitions from down -> up.
    public mutating func handleModifierUp(at timestamp: TimeInterval) -> HotkeyAction {
        switch state {
        case .pushToTalk(let startedAt, let isCommandMode):
            let heldDuration = timestamp - startedAt
            if heldDuration < minimumHoldDuration {
                // Quick tap: enter double-tap window; keep recording briefly so a second tap locks hands-free seamlessly.
                state = .awaitingSecondTap(releasedAt: timestamp, isCommandMode: isCommandMode)
                return .none
            } else {
                state = .idle
                return .finishRecording
            }

        case .comboSuppressed:
            state = .idle
            return .none

        case .handsFreeLocked, .awaitingSecondTap, .idle:
            return .none
        }
    }

    /// Call when any other non-bound key is pressed while the modifier is down (e.g. Option+Arrow or Fn+F1).
    /// Always lets the underlying event pass through untouched; cancels dictation immediately if active.
    public mutating func handleOtherKeyDown() -> HotkeyAction {
        switch state {
        case .pushToTalk:
            state = .comboSuppressed
            return .cancelRecording
        case .awaitingSecondTap:
            state = .idle
            return .cancelRecording
        case .idle, .handsFreeLocked, .comboSuppressed:
            return .none
        }
    }

    /// Call when Escape is pressed. Returns `.cancelRecording` if recording was active (caller may swallow Esc).
    public mutating func handleEscape() -> HotkeyAction {
        switch state {
        case .pushToTalk, .handsFreeLocked, .awaitingSecondTap:
            state = .idle
            return .cancelRecording
        case .idle, .comboSuppressed:
            return .none
        }
    }

    /// Call after `doubleTapWindow` elapses from a quick tap release to discard accidental single taps.
    public mutating func handleDoubleTapTimeout(at timestamp: TimeInterval) -> HotkeyAction {
        if case .awaitingSecondTap(let releasedAt, _) = state,
           (timestamp - releasedAt) >= doubleTapWindow {
            state = .idle
            return .cancelRecording
        }
        return .none
    }

    /// Triggered by a dedicated secondary Command Mode shortcut (e.g. Option+Shift+Space).
    public mutating func handleCommandShortcutToggle() -> HotkeyAction {
        switch state {
        case .idle:
            state = .handsFreeLocked(isCommandMode: true)
            return .startRecording(isCommandMode: true)
        case .handsFreeLocked, .pushToTalk, .awaitingSecondTap:
            state = .idle
            return .finishRecording
        case .comboSuppressed:
            state = .idle
            return .none
        }
    }

    public mutating func reset() {
        state = .idle
    }
}
