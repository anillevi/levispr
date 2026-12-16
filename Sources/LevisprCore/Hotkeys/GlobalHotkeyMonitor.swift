import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

public final class GlobalHotkeyMonitor: @unchecked Sendable {
    public var onAction: (@Sendable (HotkeyAction) -> Void)?

    private let lock = NSLock()
    private var stateMachine = HotkeyStateMachine()
    private var primaryBinding: HotkeyBinding = .rightOption
    private var commandBinding: CommandHotkeyBinding = .optionShiftSpace
    private var boundModifierIsDown = false
    private var timeoutWorkItem: DispatchWorkItem?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let timeoutQueue = DispatchQueue(label: "com.levi.levispr.hotkey.timeout")

    public init() {}

    deinit {
        stop()
    }

    public func updateBindings(primary: HotkeyBinding, command: CommandHotkeyBinding) {
        lock.lock()
        primaryBinding = primary
        commandBinding = command
        boundModifierIsDown = false
        stateMachine.reset()
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        lock.unlock()
    }

    public func cancelActiveSession() {
        lock.lock()
        stateMachine.reset()
        boundModifierIsDown = false
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        lock.unlock()
    }

    public func finishHandsFreeFromUI() {
        lock.lock()
        let action: HotkeyAction
        if case .handsFreeLocked = stateMachine.state {
            stateMachine.reset()
            action = .finishRecording
        } else {
            action = .none
        }
        lock.unlock()
        if action != .none {
            onAction?(action)
        }
    }

    @discardableResult
    public func start() -> Bool {
        if eventTap != nil { return true }

        let eventMask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<GlobalHotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
                return monitor.handleCGEvent(type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        return true
    }

    public func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    private func handleCGEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let now = ProcessInfo.processInfo.systemUptime
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags

        if type == .flagsChanged {
            return handleFlagsChanged(keyCode: keyCode, flags: flags, now: now, event: event)
        } else if type == .keyDown {
            return handleKeyDown(keyCode: keyCode, flags: flags, event: event)
        }

        return Unmanaged.passUnretained(event)
    }

    private func handleFlagsChanged(
        keyCode: UInt16,
        flags: CGEventFlags,
        now: TimeInterval,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        lock.lock()
        let binding = primaryBinding
        let cmdBinding = commandBinding

        // Check if secondary command hotkey is a bare Right Control modifier
        if cmdBinding == .rightControl && keyCode == HotkeyBinding.rightControl.keyCode && binding != .rightControl {
            let isDown = flags.contains(.maskControl) && !hasExtraModifiers(flags, excluding: .maskControl)
            let action: HotkeyAction
            if isDown {
                action = stateMachine.handleModifierDown(at: now, isCommandMode: true)
            } else {
                action = stateMachine.handleModifierUp(at: now)
            }
            lock.unlock()
            emit(action)
            return Unmanaged.passUnretained(event)
        }

        guard keyCode == binding.keyCode else {
            // Another modifier was pressed while bound modifier is held -> treat as combo
            if boundModifierIsDown {
                let action = stateMachine.handleOtherKeyDown()
                lock.unlock()
                emit(action)
                return Unmanaged.passUnretained(event)
            }
            lock.unlock()
            return Unmanaged.passUnretained(event)
        }

        let targetFlag = flagFor(binding)
        let isPressed = flags.contains(targetFlag)
        let otherModifiersActive = hasExtraModifiers(flags, excluding: targetFlag)

        var action: HotkeyAction = .none
        if isPressed && !boundModifierIsDown {
            if otherModifiersActive {
                boundModifierIsDown = false
            } else {
                boundModifierIsDown = true
                timeoutWorkItem?.cancel()
                timeoutWorkItem = nil
                action = stateMachine.handleModifierDown(at: now, isCommandMode: false)
            }
        } else if !isPressed && boundModifierIsDown {
            boundModifierIsDown = false
            action = stateMachine.handleModifierUp(at: now)
            if case .awaitingSecondTap = stateMachine.state {
                scheduleDoubleTapTimeoutLocked()
            }
        }
        lock.unlock()

        emit(action)
        return Unmanaged.passUnretained(event)
    }

    private func handleKeyDown(
        keyCode: UInt16,
        flags: CGEventFlags,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        // Esc key (53) cancels active dictation and is consumed so it won't disturb active app
        if keyCode == UInt16(kVK_Escape) {
            lock.lock()
            let action = stateMachine.handleEscape()
            if action == .cancelRecording {
                timeoutWorkItem?.cancel()
                timeoutWorkItem = nil
            }
            lock.unlock()
            if action == .cancelRecording {
                emit(action)
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        // Check dedicated Command Mode combo shortcuts (e.g., Option+Shift+Space or Control+Shift+Space)
        lock.lock()
        let cmdBinding = commandBinding
        let matchedCommandCombo = matchesCommandCombo(binding: cmdBinding, keyCode: keyCode, flags: flags)
        if matchedCommandCombo {
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            let action = stateMachine.handleCommandShortcutToggle()
            lock.unlock()
            emit(action)
            return nil
        }

        // Any other key pressed while bound modifier is held -> normal combo (e.g., Option+Arrow, Fn+F1)
        let action = stateMachine.handleOtherKeyDown()
        if action == .cancelRecording {
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
        }
        lock.unlock()
        emit(action)
        return Unmanaged.passUnretained(event)
    }

    private func scheduleDoubleTapTimeoutLocked() {
        timeoutWorkItem?.cancel()
        let window = stateMachine.doubleTapWindow
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let now = ProcessInfo.processInfo.systemUptime
            let action = self.stateMachine.handleDoubleTapTimeout(at: now)
            self.lock.unlock()
            self.emit(action)
        }
        timeoutWorkItem = item
        timeoutQueue.asyncAfter(deadline: .now() + window + 0.02, execute: item)
    }

    private func emit(_ action: HotkeyAction) {
        guard action != .none else { return }
        onAction?(action)
    }

    private func flagFor(_ binding: HotkeyBinding) -> CGEventFlags {
        switch binding {
        case .rightOption: return .maskAlternate
        case .fnGlobe: return .maskSecondaryFn
        case .rightCommand: return .maskCommand
        case .rightControl: return .maskControl
        }
    }

    private func hasExtraModifiers(_ flags: CGEventFlags, excluding excluded: CGEventFlags) -> Bool {
        let relevant: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn]
        let active = flags.intersection(relevant)
        return !active.subtracting(excluded).isEmpty
    }

    private func matchesCommandCombo(
        binding: CommandHotkeyBinding,
        keyCode: UInt16,
        flags: CGEventFlags
    ) -> Bool {
        guard keyCode == UInt16(kVK_Space) else { return false }
        switch binding {
        case .optionShiftSpace:
            return flags.contains(.maskAlternate) && flags.contains(.maskShift) &&
                !flags.contains(.maskCommand) && !flags.contains(.maskControl)
        case .controlShiftSpace:
            return flags.contains(.maskControl) && flags.contains(.maskShift) &&
                !flags.contains(.maskCommand) && !flags.contains(.maskAlternate)
        case .disabled, .rightControl:
            return false
        }
    }
}
