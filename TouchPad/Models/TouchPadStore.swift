import Foundation
import SwiftUI
import ServiceManagement
import Combine

@MainActor
final class TouchPadStore: ObservableObject {
    @Published var config: TouchPadConfiguration {
        didSet {
            saveConfiguration()
            multitouchManager.updateConfiguration(config)
        }
    }

    @Published var selectedArea: TouchPadArea = .edge(.left)
    @Published var liveTouches: [VisualTouchSnapshot] = []
    @Published var statusText: String = "Ready — touch an edge or corner"
    @Published var connectedTrackpadCount: Int = 0
    @Published var isAccessibilityTrusted: Bool = InputMonitorService.isAccessibilityTrusted(prompt: false)
    @Published var launchAtLogin: Bool = false
    let updateService = UpdateService()

    private let defaultsKey = "com.touchpad.configuration.v2"

    private let inputMonitor: InputMonitorService
    private let multitouchManager: MultitouchManager
    private let hapticService: HapticService
    private let hudService: HUDService
    private let systemService: SystemControlService
    private let coordinator: ActionCoordinator

    private var accessibilityPollTimer: Timer?

    init() {
        let loaded = Self.loadConfiguration(key: "com.touchpad.configuration.v2")
        self.config = loaded

        let monitor = InputMonitorService()
        let mtManager = MultitouchManager(inputMonitor: monitor)
        let haptics = HapticService()
        let hud = HUDService()
        let system = SystemControlService()
        let coord = ActionCoordinator(system: system, haptics: haptics, hud: hud)

        self.inputMonitor = monitor
        self.multitouchManager = mtManager
        self.hapticService = haptics
        self.hudService = hud
        self.systemService = system
        self.coordinator = coord

        self.launchAtLogin = SMAppService.mainApp.status == .enabled

        bindServices()
        startServices()
    }

    private func bindServices() {
        multitouchManager.updateConfiguration(config)

        inputMonitor.onAccessibilityChanged = { [weak self] trusted in
            Task { @MainActor in
                self?.isAccessibilityTrusted = trusted
            }
        }

        multitouchManager.onDevicesChanged = { [weak self] count in
            Task { @MainActor in
                guard let self else { return }
                self.connectedTrackpadCount = count
                self.hapticService.updateDevices(deviceIDs: self.multitouchManager.deviceIDs)
            }
        }

        multitouchManager.onGestureEvents = { [weak self] events, snapshots in
            guard let self else { return }
            if let snapshots {
                if NSApp.windows.contains(where: { $0.isVisible }) || snapshots.isEmpty {
                    self.liveTouches = snapshots
                }
            }
            if !events.isEmpty {
                self.coordinator.handle(events: events, config: self.config)
            }
        }

        coordinator.onStatusMessage = { [weak self] message in
            self?.statusText = message
        }
    }

    private func startServices() {
        inputMonitor.start()
        multitouchManager.start()
        hapticService.updateDevices(deviceIDs: multitouchManager.deviceIDs)

        accessibilityPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let trusted = InputMonitorService.isAccessibilityTrusted(prompt: false)
                if trusted != self.isAccessibilityTrusted {
                    self.isAccessibilityTrusted = trusted
                }
                if trusted {
                    self.inputMonitor.restartEventTapIfNeeded()
                }
            }
        }
    }

    func requestAccessibilityPermission() {
        _ = InputMonitorService.isAccessibilityTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshTrackpads() {
        multitouchManager.refreshDevices()
        hapticService.updateDevices(deviceIDs: multitouchManager.deviceIDs)
    }

    func previewHaptic() {
        hapticService.trigger(enabled: config.hapticsEnabled, intensity: config.hapticIntensity, force: true)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    func resetToDefaults() {
        config = TouchPadConfiguration()
        statusText = "Reset to recommended defaults"
    }

    private func saveConfiguration() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    private static func loadConfiguration(key: String) -> TouchPadConfiguration {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(TouchPadConfiguration.self, from: data) {
            return decoded
        }
        // Migrate v1 user assignments cleanly while applying improved v2 defaults
        if let v1Data = UserDefaults.standard.data(forKey: "com.touchpad.configuration.v1"),
           var migrated = try? JSONDecoder().decode(TouchPadConfiguration.self, from: v1Data) {
            migrated.trackSliderMode = .seekTimeline
            migrated.palmSizeThreshold = 1.85
            migrated.palmAxisThreshold = 14.5
            return migrated
        }
        return TouchPadConfiguration()
    }
}
