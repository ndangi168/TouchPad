import Foundation
import AppKit

@MainActor
final class ActionCoordinator {
    private let system: SystemControlService
    private let haptics: HapticService
    private let hud: HUDService

    // Active slide tracking state (always initialized from current system value on slideBegan -> zero jump)
    private var currentBrightness: Float = 0.5
    private var currentKeyboardBrightness: Float = 0.5
    private var currentVolume: Float = 0.5
    private var currentVolumeIsMuted: Bool = false
    private var lastHapticStep: Int = -1

    // Track slider state
    private var trackAccumulator: Double = 0
    private var pendingTrackDelta: Double = 0
    private var nowPlayingLoaded: Bool = false
    private var lastTrackSeekTime: TimeInterval = 0
    private var nowPlayingTitle: String = "Media Track"
    private var nowPlayingArtist: String?
    private var nowPlayingDuration: Double = 0
    private var nowPlayingElapsed: Double = 0

    // App slider state
    private var appList: [(app: NSRunningApplication, hudItem: HUDAppItem)] = []
    private var selectedAppIndex: Int = 0
    private var appAccumulator: Double = 0

    var onStatusMessage: ((String) -> Void)?

    init(system: SystemControlService, haptics: HapticService, hud: HUDService) {
        self.system = system
        self.haptics = haptics
        self.hud = hud
    }

    func handle(events: [GestureEvent], config: TouchPadConfiguration) {
        for event in events {
            switch event {
            case .slideBegan(let edge, let action):
                handleSlideBegan(edge: edge, action: action, config: config)
            case .slideDelta(let edge, let action, let delta):
                handleSlideDelta(edge: edge, action: action, delta: delta, config: config)
            case .slideEnded(_, let action):
                handleSlideEnded(action: action, config: config)
            case .cornerDoubleTapped(let corner, let action):
                handleCornerDoubleTap(corner: corner, action: action, config: config)
            case .palmRejected:
                onStatusMessage?("Palm resting — ignored")
            case .typingIgnored:
                onStatusMessage?("Typing cooldown (0.4s) — ignored")
            }
        }
    }

    private func handleSlideBegan(edge: EdgeRegion, action: EdgeAction, config: TouchPadConfiguration) {
        onStatusMessage?("\(edge.displayName): \(action.displayName)")
        haptics.trigger(enabled: config.hapticsEnabled, intensity: config.hapticIntensity, force: true)
        lastHapticStep = -1

        switch action {
        case .none:
            break
        case .screenBrightness:
            currentBrightness = system.getScreenBrightness()
            lastHapticStep = Int((currentBrightness * 16).rounded())
        case .keyboardBrightness:
            currentKeyboardBrightness = system.getKeyboardBrightness()
            lastHapticStep = Int((currentKeyboardBrightness * 16).rounded())
        case .volume:
            currentVolume = system.getVolume()
            currentVolumeIsMuted = system.isMuted()
            lastHapticStep = Int((currentVolume * 16).rounded())
        case .trackSlider:
            trackAccumulator = 0
            pendingTrackDelta = 0
            nowPlayingLoaded = false
            lastTrackSeekTime = 0
            nowPlayingDuration = 0
            nowPlayingElapsed = 0
            nowPlayingTitle = "Media Track"
            nowPlayingArtist = nil
            system.fetchNowPlaying { [weak self] snapshot in
                guard let self else { return }
                self.nowPlayingLoaded = true
                if let snapshot {
                    self.nowPlayingTitle = snapshot.title
                    self.nowPlayingArtist = snapshot.artist
                    self.nowPlayingDuration = snapshot.duration
                    self.nowPlayingElapsed = snapshot.elapsed
                    if abs(self.pendingTrackDelta) > 0.0001 {
                        let buffered = self.pendingTrackDelta
                        self.pendingTrackDelta = 0
                        self.applyTrackScrubDelta(buffered, config: config, forceSeek: true)
                    }
                }
            }
        case .appSlider:
            appAccumulator = 0
            appList = system.runningSwitchableApps()
            selectedAppIndex = appList.count > 1 ? 0 : 0
            if !appList.isEmpty {
                hud.showAppSwitcher(
                    apps: appList.map(\.hudItem),
                    selectedIndex: selectedAppIndex,
                    enabled: config.showHUD
                )
            }
        }
    }

    private func handleSlideDelta(edge: EdgeRegion, action: EdgeAction, delta: Double, config: TouchPadConfiguration) {
        // Responsive gain so full edge sweep feels immediate without lag
        let normalizedGain: Float = Float(delta * 1.35)

        switch action {
        case .none:
            break

        case .screenBrightness:
            currentBrightness = system.setScreenBrightnessCoalesced(currentBrightness + normalizedGain)
            triggerChicletHapticIfStepped(level: currentBrightness, config: config)
            hud.showScreenBrightness(level: currentBrightness, enabled: config.showHUD)

        case .keyboardBrightness:
            currentKeyboardBrightness = system.setKeyboardBrightnessCoalesced(currentKeyboardBrightness + normalizedGain)
            triggerChicletHapticIfStepped(level: currentKeyboardBrightness, config: config)
            hud.showKeyboardBrightness(level: currentKeyboardBrightness, enabled: config.showHUD)

        case .volume:
            currentVolume = system.setVolumeCoalesced(currentVolume + normalizedGain)
            if currentVolume > 0.01 { currentVolumeIsMuted = false }
            triggerChicletHapticIfStepped(level: currentVolume, config: config)
            hud.showVolume(level: currentVolume, isMuted: currentVolumeIsMuted, enabled: config.showHUD)

        case .trackSlider:
            if config.trackSliderMode == .seekTimeline {
                if !nowPlayingLoaded {
                    pendingTrackDelta += delta
                    return
                }
                if nowPlayingDuration > 1 {
                    applyTrackScrubDelta(delta, config: config, forceSeek: false)
                    return
                }
            }
            // Skip Tracks mode (or fallback if active media player reports no duration)
            trackAccumulator += delta
            let stepThreshold = 0.14
            if trackAccumulator >= stepThreshold {
                trackAccumulator = 0
                system.nextTrack()
                haptics.trigger(enabled: config.hapticsEnabled, intensity: config.hapticIntensity, force: true)
                hud.showTrackHUD(
                    title: "Next Track",
                    subtitle: nowPlayingTitle,
                    progress: nil,
                    symbol: "forward.end.fill",
                    enabled: config.showHUD
                )
                refreshNowPlayingSoon()
            } else if trackAccumulator <= -stepThreshold {
                trackAccumulator = 0
                system.previousTrack()
                haptics.trigger(enabled: config.hapticsEnabled, intensity: config.hapticIntensity, force: true)
                hud.showTrackHUD(
                    title: "Previous Track",
                    subtitle: nowPlayingTitle,
                    progress: nil,
                    symbol: "backward.end.fill",
                    enabled: config.showHUD
                )
                refreshNowPlayingSoon()
            }

        case .appSlider:
            guard !appList.isEmpty else { return }
            appAccumulator += delta
            let stepThreshold = 0.045
            var moved = false
            while appAccumulator >= stepThreshold {
                appAccumulator -= stepThreshold
                selectedAppIndex = (selectedAppIndex + 1) % appList.count
                moved = true
            }
            while appAccumulator <= -stepThreshold {
                appAccumulator += stepThreshold
                selectedAppIndex = (selectedAppIndex - 1 + appList.count) % appList.count
                moved = true
            }
            if moved {
                haptics.trigger(enabled: config.hapticsEnabled, intensity: config.hapticIntensity, force: true)
                hud.showAppSwitcher(
                    apps: appList.map(\.hudItem),
                    selectedIndex: selectedAppIndex,
                    enabled: config.showHUD
                )
                onStatusMessage?("App Switcher: \(appList[selectedAppIndex].hudItem.name)")
            }
        }
    }

    private func applyTrackScrubDelta(_ delta: Double, config: TouchPadConfiguration, forceSeek: Bool) {
        guard nowPlayingDuration > 1 else { return }
        // Proportional to slide speed & distance across the track length
        let scrubRange = max(nowPlayingDuration * 0.85, 30.0)
        nowPlayingElapsed = max(0, min(nowPlayingDuration, nowPlayingElapsed + delta * scrubRange))

        let now = ProcessInfo.processInfo.systemUptime
        if forceSeek || (now - lastTrackSeekTime) >= 0.04 {
            lastTrackSeekTime = now
            system.setTrackElapsedTimeCoalesced(nowPlayingElapsed)
        }

        let progress = nowPlayingElapsed / nowPlayingDuration
        let step = Int((progress * 24).rounded())
        if step != lastHapticStep {
            lastHapticStep = step
            haptics.trigger(enabled: config.hapticsEnabled, intensity: config.hapticIntensity)
        }

        let timeLabel = "\(formatTime(nowPlayingElapsed)) / \(formatTime(nowPlayingDuration))"
        let subtitle = [nowPlayingArtist, timeLabel].compactMap { $0 }.joined(separator: " · ")
        hud.showTrackHUD(
            title: nowPlayingTitle,
            subtitle: subtitle,
            progress: progress,
            symbol: delta >= 0 ? "goforward" : "gobackward",
            enabled: config.showHUD
        )
    }

    private func handleSlideEnded(action: EdgeAction, config: TouchPadConfiguration) {
        if action == .trackSlider && config.trackSliderMode == .seekTimeline && nowPlayingDuration > 1 {
            system.setTrackElapsedTime(nowPlayingElapsed)
        } else if action == .appSlider {
            hud.hideAppSwitcher()
            if appList.indices.contains(selectedAppIndex) {
                let target = appList[selectedAppIndex].app
                system.activateApplication(target)
                onStatusMessage?("Switched to \(target.localizedName ?? "App")")
            }
            appList.removeAll()
        }
    }

    private func handleCornerDoubleTap(corner: CornerRegion, action: CornerAction, config: TouchPadConfiguration) {
        guard action != .none else { return }
        onStatusMessage?("\(corner.displayName): \(action.displayName)")
        haptics.trigger(enabled: config.hapticsEnabled, intensity: config.hapticIntensity, force: true)

        switch action {
        case .none:
            break
        case .playPause:
            system.togglePlayPause()
            hud.showActionBadge(title: "Play / Pause", symbol: "playpause.fill", enabled: config.showHUD)
        case .mute:
            let muted = system.toggleMute()
            hud.showVolume(level: system.getVolume(), isMuted: muted, enabled: config.showHUD)
        case .screenshot:
            system.triggerScreenshot(mode: config.screenshotMode)
        case .customShortcut:
            let combo = config.customShortcut(for: corner)
            if combo.isValid {
                system.triggerCustomShortcut(combo)
                hud.showActionBadge(title: combo.formattedString, symbol: "command", enabled: config.showHUD)
            }
        case .missionControl:
            system.openMissionControl()
        case .showDesktop:
            system.showDesktop()
        case .lockScreen:
            system.lockScreen()
        }
    }

    private func triggerChicletHapticIfStepped(level: Float, config: TouchPadConfiguration) {
        let step = Int((level * 16).rounded())
        if step != lastHapticStep {
            lastHapticStep = step
            haptics.trigger(enabled: config.hapticsEnabled, intensity: config.hapticIntensity)
        }
    }

    private func refreshNowPlayingSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.system.fetchNowPlaying { snapshot in
                guard let self, let snapshot else { return }
                self.nowPlayingTitle = snapshot.title
                self.nowPlayingArtist = snapshot.artist
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
