import Foundation
import AppKit
import os

final class MultitouchManager {
    private typealias FnCreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias FnRegisterCallback = @convention(c) (MTDeviceRef, MTFrameCallbackFunction) -> Void
    private typealias FnUnregisterCallback = @convention(c) (MTDeviceRef, MTFrameCallbackFunction) -> Void
    private typealias FnDeviceStart = @convention(c) (MTDeviceRef, Int32) -> Int32
    private typealias FnDeviceStop = @convention(c) (MTDeviceRef) -> Int32
    private typealias FnDeviceGetDeviceID = @convention(c) (MTDeviceRef, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias FnDeviceIsBuiltIn = @convention(c) (MTDeviceRef) -> Bool

    private static weak var activeInstance: MultitouchManager?

    private var frameworkHandle: UnsafeMutableRawPointer?
    private var fnCreateList: FnCreateList?
    private var fnRegisterCallback: FnRegisterCallback?
    private var fnUnregisterCallback: FnUnregisterCallback?
    private var fnDeviceStart: FnDeviceStart?
    private var fnDeviceStop: FnDeviceStop?
    private var fnDeviceGetDeviceID: FnDeviceGetDeviceID?
    private var fnDeviceIsBuiltIn: FnDeviceIsBuiltIn?

    private var registeredDevices: [MTDeviceRef] = []
    private(set) var deviceIDs: [UInt64] = []

    private let stateLock = OSAllocatedUnfairLock()
    private let stateMachine = GestureStateMachine()
    private var configuration = TouchPadConfiguration()
    private let inputMonitor: InputMonitorService

    private var wakeObserver: NSObjectProtocol?
    private var hotplugTimer: Timer?
    private var lastVisualEmitTime: TimeInterval = 0
    private var lastSnapshotsWereEmpty: Bool = true

    var onGestureEvents: (([GestureEvent], [VisualTouchSnapshot]?) -> Void)?
    var onDevicesChanged: ((Int) -> Void)?

    init(inputMonitor: InputMonitorService) {
        self.inputMonitor = inputMonitor
        Self.activeInstance = self
        loadFramework()
    }

    deinit {
        stop()
    }

    func updateConfiguration(_ newConfig: TouchPadConfiguration) {
        stateLock.withLock {
            configuration = newConfig
            if !newConfig.isEnabled {
                stateMachine.reset()
                inputMonitor.setSuppressCursorMovement(false)
            }
        }
    }

    func start() {
        attachToAvailableDevices()
        observeWakeAndHotplug()
    }

    func stop() {
        if let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            wakeObserver = nil
        }
        hotplugTimer?.invalidate()
        hotplugTimer = nil
        detachAllDevices()
        inputMonitor.setSuppressCursorMovement(false)
    }

    private func loadFramework() {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(path, RTLD_LAZY) else { return }
        frameworkHandle = handle

        if let sym = dlsym(handle, "MTDeviceCreateList") {
            fnCreateList = unsafeBitCast(sym, to: FnCreateList.self)
        }
        if let sym = dlsym(handle, "MTRegisterContactFrameCallback") {
            fnRegisterCallback = unsafeBitCast(sym, to: FnRegisterCallback.self)
        }
        if let sym = dlsym(handle, "MTUnregisterContactFrameCallback") {
            fnUnregisterCallback = unsafeBitCast(sym, to: FnUnregisterCallback.self)
        }
        if let sym = dlsym(handle, "MTDeviceStart") {
            fnDeviceStart = unsafeBitCast(sym, to: FnDeviceStart.self)
        }
        if let sym = dlsym(handle, "MTDeviceStop") {
            fnDeviceStop = unsafeBitCast(sym, to: FnDeviceStop.self)
        }
        if let sym = dlsym(handle, "MTDeviceGetDeviceID") {
            fnDeviceGetDeviceID = unsafeBitCast(sym, to: FnDeviceGetDeviceID.self)
        }
        if let sym = dlsym(handle, "MTDeviceIsBuiltIn") {
            fnDeviceIsBuiltIn = unsafeBitCast(sym, to: FnDeviceIsBuiltIn.self)
        }
    }

    func refreshDevices() {
        detachAllDevices()
        attachToAvailableDevices()
    }

    private func attachToAvailableDevices() {
        guard let fnCreateList, let fnRegisterCallback, let fnDeviceStart else {
            onDevicesChanged?(0)
            return
        }
        guard let cfArray = fnCreateList()?.takeRetainedValue() else {
            onDevicesChanged?(0)
            return
        }

        let count = CFArrayGetCount(cfArray)
        var attached: [MTDeviceRef] = []
        var ids: [UInt64] = []

        for index in 0..<count {
            guard let ptr = CFArrayGetValueAtIndex(cfArray, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: ptr)
            fnRegisterCallback(device, Self.cFrameCallback)
            _ = fnDeviceStart(device, 0)
            attached.append(device)

            if let fnDeviceGetDeviceID {
                var devID: UInt64 = 0
                if fnDeviceGetDeviceID(device, &devID) == 0 && devID != 0 {
                    ids.append(devID)
                }
            }
        }

        registeredDevices = attached
        deviceIDs = ids
        onDevicesChanged?(attached.count)
    }

    private func detachAllDevices() {
        for device in registeredDevices {
            fnUnregisterCallback?(device, Self.cFrameCallback)
            _ = fnDeviceStop?(device)
        }
        registeredDevices.removeAll()
        deviceIDs.removeAll()
    }

    private func observeWakeAndHotplug() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                self?.refreshDevices()
            }
        }

        // Periodically verify device count in case an external Magic Trackpad connects/disconnects
        hotplugTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            guard let self, let fnCreateList = self.fnCreateList else { return }
            let currentCount = (fnCreateList()?.takeRetainedValue()).map { CFArrayGetCount($0) } ?? 0
            if currentCount != self.registeredDevices.count {
                self.refreshDevices()
            }
            self.inputMonitor.restartEventTapIfNeeded()
        }
    }

    private static let cFrameCallback: MTFrameCallbackFunction = { _, touchesPtr, numTouches, _, _ in
        guard let instance = MultitouchManager.activeInstance else { return 0 }
        instance.handleHardwareFrame(touchesPtr: touchesPtr, numTouches: numTouches)
        return 0
    }

    private func handleHardwareFrame(touchesPtr: UnsafeMutablePointer<MTTouch>?, numTouches: Int) {
        var samples: [TouchSample] = []
        if let touchesPtr, numTouches > 0 {
            samples.reserveCapacity(numTouches)
            for i in 0..<numTouches {
                let raw = touchesPtr[i]
                guard let phase = mapPhase(raw.state) else { continue }
                samples.append(TouchSample(
                    fingerID: raw.fingerID,
                    x: Double(raw.normalizedVector.position.x),
                    y: Double(raw.normalizedVector.position.y),
                    size: Double(raw.zTotal),
                    majorAxis: Double(raw.majorAxis),
                    minorAxis: Double(raw.minorAxis),
                    phase: phase
                ))
            }
        }

        let now = ProcessInfo.processInfo.systemUptime
        let frameInput = GestureFrameInput(
            touches: samples,
            timestamp: now,
            modifiersActive: inputMonitor.modifiersActive,
            lastKeyDownTimestamp: inputMonitor.effectiveLastKeyDownTimestamp(now: now),
            isMouseButtonDown: inputMonitor.isMouseButtonDown
        )

        let (events, snapshotsToEmit, sliding) = stateLock.withLock { () -> ([GestureEvent], [VisualTouchSnapshot]?, Bool) in
            let ev = stateMachine.process(frame: frameInput, config: configuration)
            let snap = stateMachine.visualSnapshots()
            let shouldEmitVisual: Bool
            if snap.isEmpty {
                shouldEmitVisual = !lastSnapshotsWereEmpty
                lastSnapshotsWereEmpty = true
            } else if (now - lastVisualEmitTime) >= 0.033 {
                shouldEmitVisual = true
                lastVisualEmitTime = now
                lastSnapshotsWereEmpty = false
            } else {
                shouldEmitVisual = false
            }
            return (ev, shouldEmitVisual ? snap : nil, stateMachine.isActivelySliding)
        }

        inputMonitor.setSuppressCursorMovement(sliding)

        if !events.isEmpty || snapshotsToEmit != nil {
            DispatchQueue.main.async { [weak self] in
                self?.onGestureEvents?(events, snapshotsToEmit)
            }
        }
    }

    private func mapPhase(_ state: UInt32) -> TouchPhase? {
        // Apple MTTouchState:
        // 0 = NotTracking, 1 = StartInRange, 2 = HoverInRange (not touching glass yet)
        // 3 = MakeTouch, 4 = Touching, 5 = BreakTouch, 6 = LingerInRange, 7 = OutOfRange
        switch state {
        case 3:
            return .began
        case 4:
            return .moved
        case 5, 6, 7:
            return .ended
        default:
            return nil
        }
    }
}
