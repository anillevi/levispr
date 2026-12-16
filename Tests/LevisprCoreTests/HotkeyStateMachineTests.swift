import Testing
@testable import LevisprCore

@Suite("HotkeyStateMachine Tests")
struct HotkeyStateMachineTests {
    @Test("Push-to-Talk hold and release finishes recording")
    func pushToTalkHold() {
        var sm = HotkeyStateMachine(doubleTapWindow: 0.30, minimumHoldDuration: 0.25)
        #expect(sm.handleModifierDown(at: 1.0) == .startRecording(isCommandMode: false))
        #expect(sm.handleModifierUp(at: 1.8) == .finishRecording)
        #expect(sm.state == .idle)
    }

    @Test("Double-tap within 300ms locks Hands-Free mode, third tap stops it")
    func doubleTapHandsFree() {
        var sm = HotkeyStateMachine(doubleTapWindow: 0.30, minimumHoldDuration: 0.25)
        #expect(sm.handleModifierDown(at: 10.00) == .startRecording(isCommandMode: false))
        #expect(sm.handleModifierUp(at: 10.10) == .none) // Quick tap enters awaitingSecondTap
        #expect(sm.handleModifierDown(at: 10.25) == .lockHandsFree) // Within 300ms
        #expect(sm.handleModifierUp(at: 10.35) == .none) // Release stays locked
        #expect(sm.handleModifierDown(at: 14.00) == .finishRecording) // Next tap stops
        #expect(sm.state == .idle)
    }

    @Test("Other key press cancels recording so Option+Arrow or Fn+F1 passes through")
    func comboPassThroughCancelsDictation() {
        var sm = HotkeyStateMachine()
        #expect(sm.handleModifierDown(at: 2.0) == .startRecording(isCommandMode: false))
        #expect(sm.handleOtherKeyDown() == .cancelRecording)
        #expect(sm.state == .comboSuppressed)
        #expect(sm.handleModifierUp(at: 2.5) == .none)
        #expect(sm.state == .idle)
    }

    @Test("Escape cancels both Push-to-Talk and Hands-Free recording")
    func escapeCancels() {
        var sm = HotkeyStateMachine()
        _ = sm.handleModifierDown(at: 5.0)
        #expect(sm.handleEscape() == .cancelRecording)
        #expect(sm.state == .idle)

        _ = sm.handleModifierDown(at: 6.0)
        _ = sm.handleModifierUp(at: 6.1)
        _ = sm.handleModifierDown(at: 6.2)
        #expect(sm.handleEscape() == .cancelRecording)
        #expect(sm.state == .idle)
    }

    @Test("Single accidental quick tap cancels after 300ms timeout")
    func singleQuickTapTimeout() {
        var sm = HotkeyStateMachine(doubleTapWindow: 0.30, minimumHoldDuration: 0.25)
        _ = sm.handleModifierDown(at: 20.00)
        #expect(sm.handleModifierUp(at: 20.08) == .none)
        #expect(sm.handleDoubleTapTimeout(at: 20.40) == .cancelRecording)
        #expect(sm.state == .idle)
    }
}
