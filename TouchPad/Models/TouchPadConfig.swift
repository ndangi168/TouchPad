import Foundation
import CoreGraphics

enum EdgeRegion: String, CaseIterable, Identifiable, Codable, Hashable {
    case left
    case right
    case top
    case bottom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .left: return "Left Edge"
        case .right: return "Right Edge"
        case .top: return "Top Edge"
        case .bottom: return "Bottom Edge"
        }
    }

    var shortName: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .top: return "Top"
        case .bottom: return "Bottom"
        }
    }

    var isVertical: Bool {
        self == .left || self == .right
    }
}

enum CornerRegion: String, CaseIterable, Identifiable, Codable, Hashable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .topLeft: return "Top-Left Corner"
        case .topRight: return "Top-Right Corner"
        case .bottomLeft: return "Bottom-Left Corner"
        case .bottomRight: return "Bottom-Right Corner"
        }
    }

    var shortName: String {
        switch self {
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        }
    }
}

enum TouchPadArea: Hashable, Identifiable {
    case edge(EdgeRegion)
    case corner(CornerRegion)

    var id: String {
        switch self {
        case .edge(let edge): return "edge-\(edge.rawValue)"
        case .corner(let corner): return "corner-\(corner.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .edge(let edge): return edge.displayName
        case .corner(let corner): return corner.displayName
        }
    }

    var subtitle: String {
        switch self {
        case .edge(let edge):
            return edge.isVertical ? "Slide vertically along edge" : "Slide horizontally along edge"
        case .corner:
            return "Double-tap in corner"
        }
    }
}

enum HitRegion: Equatable {
    case edge(EdgeRegion)
    case corner(CornerRegion)
    case center
}

enum EdgeAction: String, CaseIterable, Identifiable, Codable, Hashable {
    case none
    case screenBrightness
    case keyboardBrightness
    case volume
    case trackSlider
    case appSlider

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "Off"
        case .screenBrightness: return "Screen Brightness"
        case .keyboardBrightness: return "Keyboard Brightness"
        case .volume: return "Volume"
        case .trackSlider: return "Track Slider"
        case .appSlider: return "App Slider"
        }
    }

    var shortLabel: String {
        switch self {
        case .none: return "Off"
        case .screenBrightness: return "Brightness"
        case .keyboardBrightness: return "Keyboard"
        case .volume: return "Volume"
        case .trackSlider: return "Track"
        case .appSlider: return "Apps"
        }
    }

    var symbolName: String {
        switch self {
        case .none: return "minus.circle"
        case .screenBrightness: return "sun.max.fill"
        case .keyboardBrightness: return "light.max"
        case .volume: return "speaker.wave.2.fill"
        case .trackSlider: return "music.note.list"
        case .appSlider: return "square.stack.3d.up.fill"
        }
    }
}

enum CornerAction: String, CaseIterable, Identifiable, Codable, Hashable {
    case none
    case playPause
    case mute
    case screenshot
    case customShortcut
    case missionControl
    case showDesktop
    case lockScreen

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "Off"
        case .playPause: return "Play / Pause"
        case .mute: return "Mute Audio"
        case .screenshot: return "Screenshot"
        case .customShortcut: return "Custom Shortcut"
        case .missionControl: return "Mission Control"
        case .showDesktop: return "Show Desktop"
        case .lockScreen: return "Lock Screen"
        }
    }

    var shortLabel: String {
        switch self {
        case .none: return "Off"
        case .playPause: return "Play/Pause"
        case .mute: return "Mute"
        case .screenshot: return "Screenshot"
        case .customShortcut: return "Shortcut"
        case .missionControl: return "Mission Ctrl"
        case .showDesktop: return "Desktop"
        case .lockScreen: return "Lock"
        }
    }

    var symbolName: String {
        switch self {
        case .none: return "minus.circle"
        case .playPause: return "playpause.fill"
        case .mute: return "speaker.slash.fill"
        case .screenshot: return "camera.viewfinder"
        case .customShortcut: return "command"
        case .missionControl: return "rectangle.3.group"
        case .showDesktop: return "menubar.dock.rectangle"
        case .lockScreen: return "lock.fill"
        }
    }
}

enum TrackSliderMode: String, CaseIterable, Identifiable, Codable, Hashable {
    case seekTimeline
    case skipTracks

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .seekTimeline: return "Scrub Track"
        case .skipTracks: return "Next / Prev Track"
        }
    }
}

enum ScreenshotMode: String, CaseIterable, Identifiable, Codable, Hashable {
    case selectionToClipboardAndFile
    case selectionInteractive
    case fullScreen
    case screenshotToolbar

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .selectionToClipboardAndFile: return "Selection (⌘⇧4)"
        case .selectionInteractive: return "Selection to Clipboard"
        case .fullScreen: return "Full Screen (⌘⇧3)"
        case .screenshotToolbar: return "Screenshot Toolbar (⌘⇧5)"
        }
    }
}

enum HapticIntensity: String, CaseIterable, Identifiable, Codable, Hashable {
    case small
    case medium
    case high

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }
}

struct CustomKeyCombo: Codable, Equatable, Hashable {
    var keyCode: UInt16
    var modifierFlagsRaw: UInt64
    var keyDisplay: String

    static let empty = CustomKeyCombo(keyCode: 0, modifierFlagsRaw: 0, keyDisplay: "")

    var isValid: Bool {
        !keyDisplay.isEmpty
    }

    var formattedString: String {
        guard isValid else { return "Click to Record" }
        var parts: [String] = []
        let flags = CGEventFlags(rawValue: modifierFlagsRaw)
        if flags.contains(.maskControl) { parts.append("⌃") }
        if flags.contains(.maskAlternate) { parts.append("⌥") }
        if flags.contains(.maskShift) { parts.append("⇧") }
        if flags.contains(.maskCommand) { parts.append("⌘") }
        parts.append(keyDisplay)
        return parts.joined()
    }
}

struct TouchPadConfiguration: Codable, Equatable {
    var isEnabled: Bool = true

    var edgeAssignments: [EdgeRegion: EdgeAction] = [
        .left: .screenBrightness,
        .right: .volume,
        .top: .trackSlider,
        .bottom: .appSlider
    ]

    var cornerAssignments: [CornerRegion: CornerAction] = [
        .topLeft: .screenshot,
        .topRight: .playPause,
        .bottomLeft: .mute,
        .bottomRight: .none
    ]

    var cornerCustomShortcuts: [CornerRegion: CustomKeyCombo] = [:]
    var invertedEdges: Set<EdgeRegion> = []

    var edgeSize: Double = 0.14       // 0.06 ... 0.25
    var cornerSize: Double = 0.18     // 0.10 ... 0.28
    var sensitivity: Double = 1.0     // 0.30 ... 2.50

    var hapticsEnabled: Bool = true
    var hapticIntensity: HapticIntensity = .medium
    var showHUD: Bool = true

    var trackSliderMode: TrackSliderMode = .seekTimeline
    var screenshotMode: ScreenshotMode = .selectionToClipboardAndFile

    var typingCooldownSeconds: Double = 0.4
    var palmSizeThreshold: Double = 1.85
    var palmAxisThreshold: Double = 14.5

    func action(for edge: EdgeRegion) -> EdgeAction {
        edgeAssignments[edge] ?? .none
    }

    func action(for corner: CornerRegion) -> CornerAction {
        cornerAssignments[corner] ?? .none
    }

    func customShortcut(for corner: CornerRegion) -> CustomKeyCombo {
        cornerCustomShortcuts[corner] ?? .empty
    }

    func isInverted(_ edge: EdgeRegion) -> Bool {
        invertedEdges.contains(edge)
    }
}
