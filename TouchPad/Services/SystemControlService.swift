import Foundation
import AppKit
import CoreAudio
import AudioToolbox
import ObjectiveC
import os

final class SystemControlService {
    private let hardwareQueue = DispatchQueue(label: "com.touchpad.hardwareWrite", qos: .userInteractive)
    private let pendingLock = OSAllocatedUnfairLock()
    private var pendingScreenBrightness: Float?
    private var pendingKeyboardBrightness: Float?
    private var pendingVolume: Float?
    private var pendingTrackElapsed: Double?
    private var workerScheduled = false
    // MARK: - DisplayServices (Screen Brightness)
    private typealias FnGetDisplayBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias FnSetDisplayBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private var fnGetDisplayBrightness: FnGetDisplayBrightness?
    private var fnSetDisplayBrightness: FnSetDisplayBrightness?

    // MARK: - CoreBrightness (Keyboard Brightness)
    private typealias FnKbdGetBrightness = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias FnKbdSetBrightness = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private var keyboardClient: NSObject?
    private var fnKbdGetBrightness: FnKbdGetBrightness?
    private var fnKbdSetBrightness: FnKbdSetBrightness?
    private var keyboardID: UInt64 = 1

    // MARK: - MediaRemote
    private typealias FnMRSendCommand = @convention(c) (UInt32, CFDictionary?) -> Bool
    private typealias FnMRSetElapsedTime = @convention(c) (Double) -> Void
    private typealias FnMRGetNowPlayingInfo = @convention(c) (DispatchQueue, @escaping (CFDictionary?) -> Void) -> Void

    private var fnMRSendCommand: FnMRSendCommand?
    private var fnMRSetElapsedTime: FnMRSetElapsedTime?
    private var fnMRGetNowPlayingInfo: FnMRGetNowPlayingInfo?

    // MARK: - MRU App Tracking
    private var mruAppPIDs: [pid_t] = []
    private var appActivationObserver: NSObjectProtocol?

    init() {
        loadDisplayServices()
        loadKeyboardBrightness()
        loadMediaRemote()
        startObservingAppActivations()
    }

    deinit {
        if let observer = appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    private func startObservingAppActivations() {
        if let front = NSWorkspace.shared.frontmostApplication {
            mruAppPIDs = [front.processIdentifier]
        }
        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular else { return }
            let pid = app.processIdentifier
            self.mruAppPIDs.removeAll { $0 == pid }
            self.mruAppPIDs.insert(pid, at: 0)
        }
    }

    private func loadDisplayServices() {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let handle = dlopen(path, RTLD_LAZY) else { return }
        if let sym = dlsym(handle, "DisplayServicesGetBrightness") {
            fnGetDisplayBrightness = unsafeBitCast(sym, to: FnGetDisplayBrightness.self)
        }
        if let sym = dlsym(handle, "DisplayServicesSetBrightness") {
            fnSetDisplayBrightness = unsafeBitCast(sym, to: FnSetDisplayBrightness.self)
        }
    }

    private func loadKeyboardBrightness() {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        guard let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return }
        let client = cls.init()
        keyboardClient = client

        let getSel = NSSelectorFromString("brightnessForKeyboard:")
        let setSel = NSSelectorFromString("setBrightness:forKeyboard:")
        if let m = class_getInstanceMethod(cls, getSel) {
            fnKbdGetBrightness = unsafeBitCast(method_getImplementation(m), to: FnKbdGetBrightness.self)
        }
        if let m = class_getInstanceMethod(cls, setSel) {
            fnKbdSetBrightness = unsafeBitCast(method_getImplementation(m), to: FnKbdSetBrightness.self)
        }

        let idsSel = NSSelectorFromString("copyKeyboardBacklightIDs")
        if client.responds(to: idsSel),
           let ids = client.perform(idsSel)?.takeRetainedValue() as? [NSNumber],
           let first = ids.first {
            keyboardID = first.uint64Value
        }
    }

    private func loadMediaRemote() {
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        guard let handle = dlopen(path, RTLD_LAZY) else { return }
        if let sym = dlsym(handle, "MRMediaRemoteSendCommand") {
            fnMRSendCommand = unsafeBitCast(sym, to: FnMRSendCommand.self)
        }
        if let sym = dlsym(handle, "MRMediaRemoteSetElapsedTime") {
            fnMRSetElapsedTime = unsafeBitCast(sym, to: FnMRSetElapsedTime.self)
        }
        if let sym = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") {
            fnMRGetNowPlayingInfo = unsafeBitCast(sym, to: FnMRGetNowPlayingInfo.self)
        }
    }

    // MARK: - Screen Brightness

    func getScreenBrightness() -> Float {
        guard let fnGetDisplayBrightness else { return 0.5 }
        var level: Float = 0.5
        if fnGetDisplayBrightness(CGMainDisplayID(), &level) == 0 {
            return max(0, min(1, level))
        }
        return 0.5
    }

    @discardableResult
    func setScreenBrightness(_ level: Float) -> Float {
        let clamped = max(0, min(1, level))
        _ = fnSetDisplayBrightness?(CGMainDisplayID(), clamped)
        return clamped
    }

    @discardableResult
    func setScreenBrightnessCoalesced(_ level: Float) -> Float {
        let clamped = max(0, min(1, level))
        pendingLock.withLock { pendingScreenBrightness = clamped }
        scheduleHardwareFlush()
        return clamped
    }

    // MARK: - Keyboard Brightness

    func getKeyboardBrightness() -> Float {
        guard let client = keyboardClient, let fnKbdGetBrightness else { return 0.5 }
        let sel = NSSelectorFromString("brightnessForKeyboard:")
        let level = fnKbdGetBrightness(client, sel, keyboardID)
        return max(0, min(1, level))
    }

    @discardableResult
    func setKeyboardBrightness(_ level: Float) -> Float {
        let clamped = max(0, min(1, level))
        if let client = keyboardClient, let fnKbdSetBrightness {
            let sel = NSSelectorFromString("setBrightness:forKeyboard:")
            _ = fnKbdSetBrightness(client, sel, clamped, keyboardID)
        }
        return clamped
    }

    @discardableResult
    func setKeyboardBrightnessCoalesced(_ level: Float) -> Float {
        let clamped = max(0, min(1, level))
        pendingLock.withLock { pendingKeyboardBrightness = clamped }
        scheduleHardwareFlush()
        return clamped
    }

    // MARK: - CoreAudio Volume & Mute

    private func defaultOutputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != kAudioDeviceUnknown else { return nil }
        return deviceID
    }

    func getVolume() -> Float {
        guard let deviceID = defaultOutputDeviceID() else { return 0.5 }
        var volume: Float32 = 0.5
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) {
            let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume)
            if status == noErr {
                return max(0, min(1, volume))
            }
        }
        // Fallback to channel 1 scalar
        address.mSelector = kAudioDevicePropertyVolumeScalar
        address.mElement = 1
        if AudioObjectHasProperty(deviceID, &address) {
            let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &volume)
            if status == noErr {
                return max(0, min(1, volume))
            }
        }
        return 0.5
    }

    @discardableResult
    func setVolumeCoalesced(_ level: Float) -> Float {
        let clamped = max(0, min(1, level))
        pendingLock.withLock { pendingVolume = clamped }
        scheduleHardwareFlush()
        return clamped
    }

    @discardableResult
    func setVolume(_ level: Float) -> Float {
        let clamped = max(0, min(1, level))
        guard let deviceID = defaultOutputDeviceID() else { return clamped }

        // Unmute automatically if user slides volume above 0
        if clamped > 0.01 && isMuted() {
            setMuted(false)
        }

        var value = Float32(clamped)
        let size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) {
            AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value)
            return clamped
        }

        for channel: UInt32 in [1, 2] {
            var chAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            if AudioObjectHasProperty(deviceID, &chAddr) {
                AudioObjectSetPropertyData(deviceID, &chAddr, 0, nil, size, &value)
            }
        }
        return clamped
    }

    func isMuted() -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted)
        return status == noErr && muted != 0
    }

    @discardableResult
    func setMuted(_ mute: Bool) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        var value: UInt32 = mute ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        let status = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value)
        return status == noErr
    }

    @discardableResult
    func toggleMute() -> Bool {
        let target = !isMuted()
        _ = setMuted(target)
        return target
    }

    // MARK: - Media & Track Control

    func togglePlayPause() {
        // kMRTogglePlayPause = 2
        if let fnMRSendCommand, fnMRSendCommand(2, nil) {
            return
        }
        postSystemMediaKey(16) // NX_KEYTYPE_PLAY
    }

    func nextTrack() {
        // kMRNextTrack = 4
        if let fnMRSendCommand, fnMRSendCommand(4, nil) {
            return
        }
        postSystemMediaKey(17) // NX_KEYTYPE_NEXT
    }

    func previousTrack() {
        // kMRPreviousTrack = 5
        if let fnMRSendCommand, fnMRSendCommand(5, nil) {
            return
        }
        postSystemMediaKey(18) // NX_KEYTYPE_PREVIOUS
    }

    struct NowPlayingSnapshot {
        let title: String
        let artist: String?
        let duration: Double
        let elapsed: Double
    }

    func fetchNowPlaying(completion: @escaping (NowPlayingSnapshot?) -> Void) {
        guard let fnMRGetNowPlayingInfo else {
            completion(nil)
            return
        }
        fnMRGetNowPlayingInfo(.main) { dictRef in
            guard let dict = dictRef as? [String: Any] else {
                completion(nil)
                return
            }
            let title = (dict["kMRMediaRemoteNowPlayingInfoTitle"] as? String) ?? "Now Playing"
            let artist = dict["kMRMediaRemoteNowPlayingInfoArtist"] as? String
            let duration = (dict["kMRMediaRemoteNowPlayingInfoDuration"] as? NSNumber)?.doubleValue ?? 0
            let baseElapsed = (dict["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? NSNumber)?.doubleValue ?? 0
            let rate = (dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue ?? 0
            let infoDate = dict["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date
            let deltaSinceInfo = infoDate.map { max(0, Date().timeIntervalSince($0)) } ?? 0
            let liveElapsed = min(max(0, baseElapsed + deltaSinceInfo * rate), duration > 0 ? duration : Double.greatestFiniteMagnitude)
            completion(NowPlayingSnapshot(title: title, artist: artist, duration: duration, elapsed: liveElapsed))
        }
    }

    func setTrackElapsedTime(_ seconds: Double) {
        let clamped = max(0, seconds)
        let options = ["kMRMediaRemoteOptionPlaybackPosition": NSNumber(value: clamped)] as CFDictionary
        // kMRSeekToPlaybackPosition = 24
        if let fnMRSendCommand, fnMRSendCommand(24, options) {
            return
        }
        fnMRSetElapsedTime?(clamped)
    }

    func setTrackElapsedTimeCoalesced(_ seconds: Double) {
        let clamped = max(0, seconds)
        pendingLock.withLock { pendingTrackElapsed = clamped }
        scheduleHardwareFlush()
    }

    private func scheduleHardwareFlush() {
        let shouldSchedule = pendingLock.withLock { () -> Bool in
            if workerScheduled { return false }
            workerScheduled = true
            return true
        }
        guard shouldSchedule else { return }

        hardwareQueue.async { [weak self] in
            self?.flushHardwareWrites()
        }
    }

    private func flushHardwareWrites() {
        while true {
            let batch = pendingLock.withLock { () -> (Float?, Float?, Float?, Double?)? in
                let b = pendingScreenBrightness
                let k = pendingKeyboardBrightness
                let v = pendingVolume
                let t = pendingTrackElapsed
                pendingScreenBrightness = nil
                pendingKeyboardBrightness = nil
                pendingVolume = nil
                pendingTrackElapsed = nil
                if b == nil && k == nil && v == nil && t == nil {
                    workerScheduled = false
                    return nil
                }
                return (b, k, v, t)
            }
            guard let (b, k, v, t) = batch else { break }
            if let b { _ = setScreenBrightness(b) }
            if let k { _ = setKeyboardBrightness(k) }
            if let v { _ = setVolume(v) }
            if let t { setTrackElapsedTime(t) }
        }
    }

    private func postSystemMediaKey(_ key: Int32) {
        func send(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = (Int(key) << 16) | (down ? 0xA00 : 0xB00)
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )
            event?.cgEvent?.post(tap: .cgSessionEventTap)
        }
        send(down: true)
        send(down: false)
    }

    // MARK: - Running Apps (App Slider)

    func runningSwitchableApps() -> [(app: NSRunningApplication, hudItem: HUDAppItem)] {
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && !app.isTerminated && app.localizedName != nil
        }

        let sorted = apps.sorted { lhs, rhs in
            let lPid = lhs.processIdentifier
            let rPid = rhs.processIdentifier
            if lPid == frontPID { return true }
            if rPid == frontPID { return false }

            let lMru = mruAppPIDs.firstIndex(of: lPid) ?? Int.max
            let rMru = mruAppPIDs.firstIndex(of: rPid) ?? Int.max
            if lMru != rMru { return lMru < rMru }
            return (lhs.localizedName ?? "") < (rhs.localizedName ?? "")
        }

        return sorted.map { app in
            let icon = app.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
            let item = HUDAppItem(id: app.processIdentifier, name: app.localizedName ?? "App", icon: icon)
            return (app, item)
        }
    }

    func activateApplication(_ target: NSRunningApplication) {
        if target.isHidden {
            target.unhide()
        }

        // Open via NSWorkspace first so macOS WindowServer reliably foregrounds the app even from background
        if let bundleURL = target.bundleURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.hidesOthers = false
            NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, error in
                if error != nil {
                    DispatchQueue.main.async {
                        target.activate(options: [.activateAllWindows])
                    }
                }
            }
        } else {
            target.activate(options: [.activateAllWindows])
        }
    }

    // MARK: - Screenshots, System Actions & Custom Shortcuts

    func triggerScreenshot(mode: ScreenshotMode) {
        switch mode {
        case .selectionToClipboardAndFile:
            let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
            let filename = "Screenshot \(formatter.string(from: Date())).png"
            let outputPath = desktop?.appendingPathComponent(filename).path ?? "/tmp/\(filename)"
            runScreencapture(arguments: ["-i", outputPath])

        case .selectionInteractive:
            runScreencapture(arguments: ["-ic"])

        case .fullScreen:
            let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
            let filename = "Screenshot \(formatter.string(from: Date())).png"
            let outputPath = desktop?.appendingPathComponent(filename).path ?? "/tmp/\(filename)"
            runScreencapture(arguments: [outputPath])

        case .screenshotToolbar:
            // Cmd + Shift + 5 (keyCode 23)
            postKeyCombo(keyCode: 23, flags: [.maskCommand, .maskShift])
        }
    }

    private func runScreencapture(arguments: [String]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = arguments
            try? process.run()
        }
    }

    func openMissionControl() {
        let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        NSWorkspace.shared.open(url)
    }

    func showDesktop() {
        // F11 (keyCode 103) toggles Show Desktop on macOS
        postKeyCombo(keyCode: 103, flags: [])
    }

    func lockScreen() {
        // Ctrl + Cmd + Q (keyCode 12) locks screen on macOS
        postKeyCombo(keyCode: 12, flags: [.maskControl, .maskCommand])
    }

    func triggerCustomShortcut(_ combo: CustomKeyCombo) {
        guard combo.isValid else { return }
        postKeyCombo(keyCode: combo.keyCode, flags: CGEventFlags(rawValue: combo.modifierFlagsRaw))
    }

    func postKeyCombo(keyCode: UInt16, flags: CGEventFlags) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
