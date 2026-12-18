import Foundation
import AppKit
import ApplicationServices
import os

final class InputMonitorService {
    private let lock = OSAllocatedUnfairLock()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var fallbackKeyMonitor: Any?
    private var fallbackFlagsMonitor: Any?

    private var _lastKeyDownTimestamp: TimeInterval = 0
    private var _isMouseButtonDown: Bool = false
    private var _suppressCursorMovement: Bool = false
    private var _modifiersActive: Bool = false

    var onAccessibilityChanged: ((Bool) -> Void)?

    var lastKeyDownTimestamp: TimeInterval {
        lock.withLock { _lastKeyDownTimestamp }
    }

    func effectiveLastKeyDownTimestamp(now: TimeInterval) -> TimeInterval {
        let tracked = lock.withLock { _lastKeyDownTimestamp }
        let hidDown = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
        let hidUp = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyUp)
        let combinedDown = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)

        var best = tracked
        for elapsed in [hidDown, hidUp, combinedDown] where elapsed >= 0 && elapsed < 86400 {
            best = max(best, now - elapsed)
        }
        return best
    }

    var isMouseButtonDown: Bool {
        lock.withLock { _isMouseButtonDown }
    }

    var modifiersActive: Bool {
        let liveFlags = CGEventSource.flagsState(.combinedSessionState)
        let tracked = lock.withLock { _modifiersActive }
        let mask: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
        return tracked || !liveFlags.intersection(mask).isEmpty
    }

    func setSuppressCursorMovement(_ suppress: Bool) {
        lock.withLock {
            _suppressCursorMovement = suppress
        }
    }

    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    func start() {
        stop()
        startFallbackMonitors()
        startEventTapIfTrusted()
    }

    func restartEventTapIfNeeded() {
        if eventTap == nil && Self.isAccessibilityTrusted(prompt: false) {
            startEventTapIfTrusted()
            onAccessibilityChanged?(true)
        }
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
        }
        if let monitor = fallbackKeyMonitor {
            NSEvent.removeMonitor(monitor)
            fallbackKeyMonitor = nil
        }
        if let monitor = fallbackFlagsMonitor {
            NSEvent.removeMonitor(monitor)
            fallbackFlagsMonitor = nil
        }
        lock.withLock {
            _suppressCursorMovement = false
            _isMouseButtonDown = false
        }
    }

    private func startFallbackMonitors() {
        fallbackKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] _ in
            self?.recordKeyDown()
        }
        fallbackFlagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            self?.lock.withLock {
                self?._modifiersActive = !mods.isEmpty
            }
        }
    }

    private func startEventTapIfTrusted() {
        guard Self.isAccessibilityTrusted(prompt: false) else {
            onAccessibilityChanged?(false)
            return
        }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.rightMouseUp.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<InputMonitorService>.fromOpaque(userInfo).takeUnretainedValue()
                return service.handleEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: refcon
        ) else {
            onAccessibilityChanged?(false)
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        onAccessibilityChanged?(true)
    }

    private func handleEvent(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .keyDown:
            recordKeyDown()

        case .flagsChanged:
            let mask: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
            let active = !event.flags.intersection(mask).isEmpty
            lock.withLock {
                _modifiersActive = active
            }

        case .leftMouseDown, .rightMouseDown:
            lock.withLock {
                _isMouseButtonDown = true
            }

        case .leftMouseUp, .rightMouseUp:
            lock.withLock {
                _isMouseButtonDown = false
            }

        case .mouseMoved, .leftMouseDragged:
            let shouldSuppress = lock.withLock { _suppressCursorMovement && !_isMouseButtonDown }
            if shouldSuppress {
                return nil
            }

        default:
            break
        }

        return Unmanaged.passUnretained(event)
    }

    private func recordKeyDown() {
        let now = ProcessInfo.processInfo.systemUptime
        lock.withLock {
            _lastKeyDownTimestamp = now
        }
    }
}
