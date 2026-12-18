import Foundation
import AppKit

final class HapticService {
    private typealias FnCreateActuator = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias FnActuatorOpen = @convention(c) (CFTypeRef) -> Int32
    private typealias FnActuatorClose = @convention(c) (CFTypeRef) -> Int32
    private typealias FnActuatorActuate = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

    private var fnCreate: FnCreateActuator?
    private var fnOpen: FnActuatorOpen?
    private var fnClose: FnActuatorClose?
    private var fnActuate: FnActuatorActuate?

    private var knownDeviceIDs: [UInt64] = []
    private var actuators: [UInt64: CFTypeRef] = [:]
    private var lastTriggerTime: TimeInterval = 0
    private let minimumInterval: TimeInterval = 0.032

    init() {
        loadActuatorSymbols()
    }

    deinit {
        closeAllActuators()
    }

    func updateDevices(deviceIDs: [UInt64]) {
        knownDeviceIDs = deviceIDs
        let newSet = Set(deviceIDs)
        for (id, actuator) in actuators where !newSet.contains(id) {
            _ = fnClose?(actuator)
            actuators.removeValue(forKey: id)
        }
        guard let fnCreate, let fnOpen else { return }
        for id in deviceIDs where actuators[id] == nil {
            if let ref = fnCreate(id)?.takeRetainedValue() {
                if fnOpen(ref) == 0 {
                    actuators[id] = ref
                }
            }
        }
    }

    func trigger(enabled: Bool, intensity: HapticIntensity, force: Bool = false) {
        guard enabled else { return }

        let now = ProcessInfo.processInfo.systemUptime
        if !force && (now - lastTriggerTime) < minimumInterval {
            return
        }
        lastTriggerTime = now

        // Waveform IDs supported across Apple Force Touch trackpads (including 0x6e Apple Silicon):
        // 1 = light alignment tick, 2 = medium click, 6 = firm/strong Force Touch click, 3 = deep click.
        let candidateIDs: [Int32]
        switch intensity {
        case .small:
            candidateIDs = [1, 4]
        case .medium:
            candidateIDs = [2, 5, 4]
        case .high:
            candidateIDs = [6, 3, 15, 16]
        }

        if actuateWithCandidates(candidateIDs) {
            return
        }

        // If actuators went stale (e.g. after sleep), reopen once and retry
        if !knownDeviceIDs.isEmpty {
            closeAllActuators()
            updateDevices(deviceIDs: knownDeviceIDs)
            if actuateWithCandidates(candidateIDs) {
                return
            }
        }

        // Fallback to AppKit NSHapticFeedbackManager
        DispatchQueue.main.async {
            let pattern: NSHapticFeedbackManager.FeedbackPattern
            switch intensity {
            case .small: pattern = .alignment
            case .medium: pattern = .levelChange
            case .high: pattern = .generic
            }
            NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
        }
    }

    private func actuateWithCandidates(_ candidateIDs: [Int32]) -> Bool {
        guard !actuators.isEmpty, let fnActuate else { return false }
        var anySucceeded = false
        for actuator in actuators.values {
            for wid in candidateIDs {
                if fnActuate(actuator, wid, 0, 0, 0) == 0 {
                    anySucceeded = true
                    break
                }
            }
        }
        return anySucceeded
    }

    private func loadActuatorSymbols() {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let handle = dlopen(path, RTLD_LAZY) else { return }
        if let sym = dlsym(handle, "MTActuatorCreateFromDeviceID") {
            fnCreate = unsafeBitCast(sym, to: FnCreateActuator.self)
        }
        if let sym = dlsym(handle, "MTActuatorOpen") {
            fnOpen = unsafeBitCast(sym, to: FnActuatorOpen.self)
        }
        if let sym = dlsym(handle, "MTActuatorClose") {
            fnClose = unsafeBitCast(sym, to: FnActuatorClose.self)
        }
        if let sym = dlsym(handle, "MTActuatorActuate") {
            fnActuate = unsafeBitCast(sym, to: FnActuatorActuate.self)
        }
    }

    private func closeAllActuators() {
        for actuator in actuators.values {
            _ = fnClose?(actuator)
        }
        actuators.removeAll()
    }
}
