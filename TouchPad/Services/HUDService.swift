import Foundation
import AppKit
import SwiftUI
import ObjectiveC

struct HUDAppItem: Identifiable, Equatable {
    let id: pid_t
    let name: String
    let icon: NSImage
}

@MainActor
final class HUDService {
    // OSDImage codes from Apple's private OSD.framework
    private enum OSDImageCode: Int64 {
        case brightness = 1
        case volume = 3
        case mute = 4
        case keyboardBrightness = 11
        case keyboardBrightnessOff = 12
    }

    private typealias FnShowChiclets = @convention(c) (
        AnyObject,
        Selector,
        Int64,
        UInt32,
        UInt32,
        UInt32,
        UInt32,
        UInt32,
        Bool
    ) -> Void

    private var osdManager: NSObject?
    private var fnShowChiclets: FnShowChiclets?

    private var panel: NSPanel?
    private var hideTimer: Timer?
    private let appSwitcherModel = AppSwitcherHUDModel()
    private var isShowingAppSwitcher = false
    private let trackHUDModel = TrackHUDModel()
    private var isShowingTrackHUD = false
    private var lastOSDTime: TimeInterval = 0
    private var lastOSDKey: String = ""

    init() {
        loadOSDManager()
    }

    private func loadOSDManager() {
        dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_LAZY)
        guard let cls = NSClassFromString("OSDManager") as? NSObject.Type else { return }
        let sharedSel = NSSelectorFromString("sharedManager")
        guard let mgr = cls.perform(sharedSel)?.takeUnretainedValue() as? NSObject else { return }
        osdManager = mgr

        let sel = NSSelectorFromString("showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")
        if let method = class_getInstanceMethod(cls, sel) {
            let imp = method_getImplementation(method)
            fnShowChiclets = unsafeBitCast(imp, to: FnShowChiclets.self)
        }
    }

    // MARK: - System MacBook HUD (via OSD.framework)

    func showScreenBrightness(level: Float, enabled: Bool) {
        guard enabled else { return }
        showSystemChiclets(image: .brightness, level: level)
    }

    func showKeyboardBrightness(level: Float, enabled: Bool) {
        guard enabled else { return }
        let img: OSDImageCode = level <= 0.001 ? .keyboardBrightnessOff : .keyboardBrightness
        showSystemChiclets(image: img, level: level)
    }

    func showVolume(level: Float, isMuted: Bool, enabled: Bool) {
        guard enabled else { return }
        if isMuted || level <= 0.001 {
            showSystemChiclets(image: .mute, level: 0)
        } else {
            showSystemChiclets(image: .volume, level: level)
        }
    }

    private func showSystemChiclets(image: OSDImageCode, level: Float) {
        let clamped = max(0, min(1, level))
        let totalChiclets: UInt32 = 16
        let filledChiclets = UInt32((clamped * Float(totalChiclets)).rounded())
        let now = ProcessInfo.processInfo.systemUptime
        let osdKey = "\(image.rawValue)-\(filledChiclets)"
        if osdKey == lastOSDKey && (now - lastOSDTime) < 0.045 {
            return
        }
        lastOSDKey = osdKey
        lastOSDTime = now

        if let osdManager, let fnShowChiclets {
            let sel = NSSelectorFromString("showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")
            fnShowChiclets(
                osdManager,
                sel,
                image.rawValue,
                CGMainDisplayID(),
                0x1F4,
                1000,
                filledChiclets,
                totalChiclets,
                false
            )
            return
        }

        // Fallback native MacBook-style bezel HUD if OSD.framework is unavailable
        let symbol: String
        switch image {
        case .brightness: symbol = "sun.max.fill"
        case .volume: symbol = "speaker.wave.2.fill"
        case .mute: symbol = "speaker.slash.fill"
        case .keyboardBrightness: symbol = "light.max"
        case .keyboardBrightnessOff: symbol = "light.min"
        }
        showChicletFallbackPanel(symbol: symbol, level: Double(clamped))
    }

    // MARK: - App Switcher HUD (Apple Cmd+Tab Style)

    func showAppSwitcher(apps: [HUDAppItem], selectedIndex: Int, enabled: Bool) {
        guard enabled, !apps.isEmpty else { return }
        appSwitcherModel.apps = apps
        appSwitcherModel.selectedIndex = selectedIndex

        if isShowingAppSwitcher, let panel, panel.isVisible {
            return
        }

        isShowingAppSwitcher = true
        let content = AppSwitcherHUDView(model: appSwitcherModel)
        let width = min(max(CGFloat(apps.count) * 84 + 32, 220), 760)
        showCustomHUD(view: content, size: CGSize(width: width, height: 124), autoHideDelay: nil)
    }

    func hideAppSwitcher() {
        isShowingAppSwitcher = false
        hideTimer?.invalidate()
        hideTimer = nil
        panel?.orderOut(nil)
    }

    // MARK: - Track & Action HUD

    func showTrackHUD(title: String, subtitle: String?, progress: Double?, symbol: String, enabled: Bool) {
        guard enabled else { return }
        trackHUDModel.title = title
        trackHUDModel.subtitle = subtitle
        trackHUDModel.progress = progress
        trackHUDModel.symbol = symbol

        if isShowingTrackHUD, let panel, panel.isVisible {
            scheduleAutoHide(delay: 1.1)
            return
        }

        isShowingTrackHUD = true
        let content = TrackHUDView(model: trackHUDModel)
        showCustomHUD(view: content, size: CGSize(width: 280, height: 84), autoHideDelay: 1.1)
    }

    func showActionBadge(title: String, symbol: String, enabled: Bool) {
        guard enabled else { return }
        isShowingTrackHUD = false
        let content = ActionBadgeHUDView(title: title, symbol: symbol)
        showCustomHUD(view: content, size: CGSize(width: 196, height: 64), autoHideDelay: 0.95)
    }

    private func showChicletFallbackPanel(symbol: String, level: Double) {
        isShowingTrackHUD = false
        let content = ChicletHUDView(symbol: symbol, level: level)
        showCustomHUD(view: content, size: CGSize(width: 200, height: 200), autoHideDelay: 1.0)
    }

    private func showCustomHUD<Content: View>(view: Content, size: CGSize, autoHideDelay: TimeInterval?) {
        hideTimer?.invalidate()
        hideTimer = nil
        if autoHideDelay != nil {
            isShowingAppSwitcher = false
        } else {
            isShowingTrackHUD = false
        }

        let hudPanel = ensurePanel(size: size)
        let visualEffect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 18
        visualEffect.layer?.masksToBounds = true

        let hosting = NSHostingView(rootView: view)
        hosting.frame = visualEffect.bounds
        hosting.autoresizingMask = [.width, .height]
        visualEffect.addSubview(hosting)

        hudPanel.contentView = visualEffect
        hudPanel.setContentSize(size)
        positionBottomCenter(hudPanel)
        hudPanel.alphaValue = 1.0
        hudPanel.orderFrontRegardless()

        if let delay = autoHideDelay {
            scheduleAutoHide(delay: delay)
        }
    }

    private func scheduleAutoHide(delay: TimeInterval) {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.isShowingTrackHUD = false
                self?.fadeOutPanel()
            }
        }
    }

    private func ensurePanel(size: CGSize) -> NSPanel {
        if let panel {
            return panel
        }
        let newPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isFloatingPanel = true
        newPanel.level = .screenSaver
        newPanel.backgroundColor = .clear
        newPanel.isOpaque = false
        newPanel.hasShadow = true
        newPanel.ignoresMouseEvents = true
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel = newPanel
        return newPanel
    }

    private func positionBottomCenter(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.visibleFrame
        let x = frame.midX - panel.frame.width / 2
        let y = frame.minY + max(110, frame.height * 0.14)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func fadeOutPanel() {
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                if self?.panel?.alphaValue == 0.0 {
                    self?.panel?.orderOut(nil)
                }
            }
        })
    }
}

// MARK: - SwiftUI HUD Subviews

private struct ChicletHUDView: View {
    let symbol: String
    let level: Double

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 64, weight: .regular))
                .foregroundStyle(.primary.opacity(0.9))
            HStack(spacing: 3) {
                ForEach(0..<16, id: \.self) { idx in
                    let filled = Double(idx + 1) / 16.0 <= level + 0.02 && level > 0.001
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(filled ? Color.primary.opacity(0.92) : Color.primary.opacity(0.18))
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
private final class AppSwitcherHUDModel: ObservableObject {
    @Published var apps: [HUDAppItem] = []
    @Published var selectedIndex: Int = 0
}

private struct AppSwitcherHUDView: View {
    @ObservedObject var model: AppSwitcherHUDModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(model.apps.enumerated()), id: \.element.id) { index, app in
                        let isSelected = index == model.selectedIndex
                        VStack(spacing: 6) {
                            Image(nsImage: app.icon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 56, height: 56)
                                .padding(6)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(isSelected ? Color.accentColor.opacity(0.28) : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                                )

                            Text(app.name)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                .lineLimit(1)
                                .frame(width: 70)
                                .foregroundStyle(isSelected ? .primary : .secondary)
                        }
                        .id(index)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .onChange(of: model.selectedIndex) { _, newValue in
                withAnimation(.easeOut(duration: 0.08)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }
}

@MainActor
private final class TrackHUDModel: ObservableObject {
    @Published var title: String = ""
    @Published var subtitle: String?
    @Published var progress: Double?
    @Published var symbol: String = "music.note"
}

private struct TrackHUDView: View {
    @ObservedObject var model: TrackHUDModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: model.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if let subtitle = model.subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }

            if let progress = model.progress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.18))
                        Capsule()
                            .fill(Color.primary.opacity(0.88))
                            .frame(width: max(4, geo.size.width * max(0, min(1, progress))))
                    }
                }
                .frame(height: 5)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ActionBadgeHUDView: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
