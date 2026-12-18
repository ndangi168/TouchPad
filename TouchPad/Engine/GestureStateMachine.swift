import Foundation
import CoreGraphics

enum TouchPhase: Equatable {
    case began
    case moved
    case stationary
    case ended
    case cancelled
}

struct TouchSample: Equatable {
    let fingerID: Int32
    let x: Double
    let y: Double
    let size: Double
    let majorAxis: Double
    let minorAxis: Double
    let phase: TouchPhase

    var point: CGPoint {
        CGPoint(x: x, y: y)
    }
}

struct GestureFrameInput {
    let touches: [TouchSample]
    let timestamp: TimeInterval
    let modifiersActive: Bool
    let lastKeyDownTimestamp: TimeInterval
    let isMouseButtonDown: Bool
}

enum GestureEvent: Equatable {
    case slideBegan(edge: EdgeRegion, action: EdgeAction)
    case slideDelta(edge: EdgeRegion, action: EdgeAction, delta: Double)
    case slideEnded(edge: EdgeRegion, action: EdgeAction)
    case cornerDoubleTapped(corner: CornerRegion, action: CornerAction)
    case palmRejected
    case typingIgnored
}

enum TouchVisualClassification: String, Equatable {
    case pending
    case sliding
    case passThrough
    case palm
    case ignored
}

struct VisualTouchSnapshot: Identifiable, Equatable {
    let id: Int32
    let point: CGPoint
    let classification: TouchVisualClassification
}

final class GestureStateMachine {
    private enum TouchRole: Equatable {
        case pendingEdge(EdgeRegion, EdgeAction)
        case pendingCornerOrEdge(
            corner: CornerRegion,
            cornerAction: CornerAction,
            horizontalEdge: EdgeRegion?,
            horizontalAction: EdgeAction?,
            verticalEdge: EdgeRegion?,
            verticalAction: EdgeAction?
        )
        case sliding(EdgeRegion, EdgeAction)
        case passThrough
        case palm
        case ignored
    }

    private struct TrackedTouch {
        let fingerID: Int32
        let initialPoint: CGPoint
        var previousPoint: CGPoint
        var currentPoint: CGPoint
        let startTime: TimeInterval
        var role: TouchRole
        var hadMultiFinger: Bool
        var hadButtonDown: Bool
    }

    private struct CornerTapRecord {
        let corner: CornerRegion
        let endTime: TimeInterval
        let point: CGPoint
    }

    private var trackedTouches: [Int32: TrackedTouch] = [:]
    private(set) var activeSlideFingerID: Int32?
    private var lastCornerTap: CornerTapRecord?

    // Tuned thresholds in normalized [0, 1] trackpad coordinates
    private let slideLockThreshold: Double = 0.011
    private let cornerTapMaxDuration: TimeInterval = 0.25
    private let cornerTapMaxMovement: Double = 0.030
    private let cornerDoubleTapMinGap: TimeInterval = 0.030
    private let cornerDoubleTapMaxInterval: TimeInterval = 0.38
    private let cornerDoubleTapMaxDistance: Double = 0.10

    var isActivelySliding: Bool {
        activeSlideFingerID != nil
    }

    func reset() {
        trackedTouches.removeAll()
        activeSlideFingerID = nil
        lastCornerTap = nil
    }

    static func overlappingRegions(
        point: CGPoint,
        edgeSize: Double,
        cornerSize: Double
    ) -> (corner: CornerRegion?, horizontalEdge: EdgeRegion?, verticalEdge: EdgeRegion?) {
        let x = point.x
        let y = point.y
        let c = max(0.05, min(0.40, cornerSize))
        let e = max(0.04, min(0.40, edgeSize))

        let corner: CornerRegion?
        if x <= c && y >= 1.0 - c {
            corner = .topLeft
        } else if x >= 1.0 - c && y >= 1.0 - c {
            corner = .topRight
        } else if x <= c && y <= c {
            corner = .bottomLeft
        } else if x >= 1.0 - c && y <= c {
            corner = .bottomRight
        } else {
            corner = nil
        }

        // Complete edges span 0...1 along their full side
        let horizontalEdge: EdgeRegion?
        if y >= 1.0 - e {
            horizontalEdge = .top
        } else if y <= e {
            horizontalEdge = .bottom
        } else {
            horizontalEdge = nil
        }

        let verticalEdge: EdgeRegion?
        if x <= e {
            verticalEdge = .left
        } else if x >= 1.0 - e {
            verticalEdge = .right
        } else {
            verticalEdge = nil
        }

        return (corner, horizontalEdge, verticalEdge)
    }

    static func hitTest(point: CGPoint, edgeSize: Double, cornerSize: Double) -> HitRegion {
        let regions = overlappingRegions(point: point, edgeSize: edgeSize, cornerSize: cornerSize)
        if let corner = regions.corner { return .corner(corner) }
        if let vEdge = regions.verticalEdge { return .edge(vEdge) }
        if let hEdge = regions.horizontalEdge { return .edge(hEdge) }
        return .center
    }

    func process(frame: GestureFrameInput, config: TouchPadConfiguration) -> [GestureEvent] {
        guard config.isEnabled else {
            if let slidingID = activeSlideFingerID,
               let tracked = trackedTouches[slidingID],
               case .sliding(let edge, let action) = tracked.role {
                reset()
                return [.slideEnded(edge: edge, action: action)]
            }
            reset()
            return []
        }

        var events: [GestureEvent] = []
        let activeSamples = frame.touches.filter { $0.phase != .ended && $0.phase != .cancelled }
        let endedSamples = frame.touches.filter { $0.phase == .ended || $0.phase == .cancelled }
        let incomingIDs = Set(frame.touches.map { $0.fingerID })

        // Count non-palm touches in this frame (for two-finger scroll detection)
        let nonPalmIncomingCount = activeSamples.filter { !isPalmSample($0, config: config) }.count

        // Handle newly arrived fingers first
        for sample in activeSamples where trackedTouches[sample.fingerID] == nil {
            let tracked = makeInitialTrackedTouch(
                sample: sample,
                frame: frame,
                nonPalmCount: nonPalmIncomingCount,
                config: config,
                events: &events
            )
            trackedTouches[sample.fingerID] = tracked
        }

        // If 2+ non-palm fingers are present and no slide is locked yet, downgrade pending gestures
        if activeSlideFingerID == nil && nonPalmIncomingCount >= 2 {
            for id in trackedTouches.keys {
                guard var tracked = trackedTouches[id] else { continue }
                switch tracked.role {
                case .pendingEdge, .pendingCornerOrEdge:
                    tracked.role = .passThrough
                    tracked.hadMultiFinger = true
                    trackedTouches[id] = tracked
                case .sliding, .passThrough, .palm, .ignored:
                    break
                }
            }
        }

        // Process updates for active touches already tracked
        for sample in activeSamples {
            guard var tracked = trackedTouches[sample.fingerID] else { continue }

            let newPoint = sample.point
            if nonPalmIncomingCount >= 2 {
                tracked.hadMultiFinger = true
            }
            if frame.isMouseButtonDown {
                tracked.hadButtonDown = true
            }

            switch tracked.role {
            case .sliding(let edge, let action):
                // If user immediately starts typing right after an accidental edge brush, abort it cleanly
                if (frame.timestamp - tracked.startTime) < 0.25 && (frame.timestamp - frame.lastKeyDownTimestamp) < 0.15 {
                    tracked.role = .ignored
                    if activeSlideFingerID == sample.fingerID {
                        activeSlideFingerID = nil
                    }
                    tracked.previousPoint = newPoint
                    tracked.currentPoint = newPoint
                    trackedTouches[sample.fingerID] = tracked
                    events.append(.slideEnded(edge: edge, action: action))
                    events.append(.typingIgnored)
                    continue
                }
                // Follow this finger until it lifts, even if it drifts out or another finger lands.
                let rawDelta: Double
                if edge.isVertical {
                    rawDelta = newPoint.y - tracked.previousPoint.y
                } else {
                    rawDelta = newPoint.x - tracked.previousPoint.x
                }
                let signedDelta = config.isInverted(edge) ? -rawDelta : rawDelta
                let scaledDelta = signedDelta * config.sensitivity
                if abs(scaledDelta) > 0.00001 {
                    events.append(.slideDelta(edge: edge, action: action, delta: scaledDelta))
                }
                tracked.previousPoint = newPoint
                tracked.currentPoint = newPoint
                trackedTouches[sample.fingerID] = tracked

            case .pendingEdge(let edge, let action):
                if isPalmSample(sample, config: config) {
                    tracked.role = .palm
                    tracked.previousPoint = newPoint
                    tracked.currentPoint = newPoint
                    trackedTouches[sample.fingerID] = tracked
                    events.append(.palmRejected)
                    continue
                }
                if (frame.timestamp - frame.lastKeyDownTimestamp) < config.typingCooldownSeconds {
                    tracked.role = .ignored
                    tracked.previousPoint = newPoint
                    tracked.currentPoint = newPoint
                    trackedTouches[sample.fingerID] = tracked
                    events.append(.typingIgnored)
                    continue
                }
                if frame.isMouseButtonDown || tracked.hadButtonDown || nonPalmIncomingCount >= 2 || frame.modifiersActive {
                    tracked.role = .passThrough
                    tracked.previousPoint = newPoint
                    tracked.currentPoint = newPoint
                    trackedTouches[sample.fingerID] = tracked
                    continue
                }

                let dx = newPoint.x - tracked.initialPoint.x
                let dy = newPoint.y - tracked.initialPoint.y
                let along = edge.isVertical ? abs(dy) : abs(dx)
                let sideways = edge.isVertical ? abs(dx) : abs(dy)

                // If user landed in edge and moved sideways (into screen), treat as normal cursor move
                if sideways > slideLockThreshold && sideways >= along * 0.85 {
                    tracked.role = .passThrough
                } else if along > slideLockThreshold && along > sideways * 1.35 && activeSlideFingerID == nil {
                    // Lock into slide mode; reset previousPoint to current so level starts from current without jumping
                    tracked.role = .sliding(edge, action)
                    activeSlideFingerID = sample.fingerID
                    lastCornerTap = nil
                    events.append(.slideBegan(edge: edge, action: action))
                }

                tracked.previousPoint = newPoint
                tracked.currentPoint = newPoint
                trackedTouches[sample.fingerID] = tracked

            case .pendingCornerOrEdge(let corner, let cornerAction, let hEdge, let hAction, let vEdge, let vAction):
                if isPalmSample(sample, config: config) {
                    tracked.role = .palm
                    tracked.previousPoint = newPoint
                    tracked.currentPoint = newPoint
                    trackedTouches[sample.fingerID] = tracked
                    events.append(.palmRejected)
                    continue
                }
                if (frame.timestamp - frame.lastKeyDownTimestamp) < config.typingCooldownSeconds {
                    tracked.role = .ignored
                    tracked.previousPoint = newPoint
                    tracked.currentPoint = newPoint
                    trackedTouches[sample.fingerID] = tracked
                    events.append(.typingIgnored)
                    continue
                }
                if frame.isMouseButtonDown || tracked.hadButtonDown || nonPalmIncomingCount >= 2 || frame.modifiersActive {
                    tracked.role = .passThrough
                    tracked.previousPoint = newPoint
                    tracked.currentPoint = newPoint
                    trackedTouches[sample.fingerID] = tracked
                    continue
                }

                let dx = newPoint.x - tracked.initialPoint.x
                let dy = newPoint.y - tracked.initialPoint.y
                let absDx = abs(dx)
                let absDy = abs(dy)
                let travel = hypot(dx, dy)

                // Check if finger is sliding along one of the complete edges overlapping this corner
                if activeSlideFingerID == nil && absDx > slideLockThreshold && absDx > absDy * 1.35 {
                    if let hEdge, let hAction, hAction != .none {
                        tracked.role = .sliding(hEdge, hAction)
                        activeSlideFingerID = sample.fingerID
                        lastCornerTap = nil
                        events.append(.slideBegan(edge: hEdge, action: hAction))
                    } else {
                        tracked.role = .passThrough
                    }
                } else if activeSlideFingerID == nil && absDy > slideLockThreshold && absDy > absDx * 1.35 {
                    if let vEdge, let vAction, vAction != .none {
                        tracked.role = .sliding(vEdge, vAction)
                        activeSlideFingerID = sample.fingerID
                        lastCornerTap = nil
                        events.append(.slideBegan(edge: vEdge, action: vAction))
                    } else {
                        tracked.role = .passThrough
                    }
                } else if travel > cornerTapMaxMovement {
                    // Moved inward or diagonally away from edges -> normal cursor move
                    tracked.role = .passThrough
                }

                tracked.previousPoint = newPoint
                tracked.currentPoint = newPoint
                trackedTouches[sample.fingerID] = tracked
                let _ = (corner, cornerAction) // keep role values bound cleanly

            case .passThrough, .palm, .ignored:
                tracked.previousPoint = newPoint
                tracked.currentPoint = newPoint
                trackedTouches[sample.fingerID] = tracked
            }
        }

        // Process explicit ended/cancelled samples
        for sample in endedSamples {
            handleTouchUp(fingerID: sample.fingerID, finalPoint: sample.point, frame: frame, config: config, events: &events)
        }

        // Also treat disappeared finger IDs as lifted
        let missingIDs = trackedTouches.keys.filter { !incomingIDs.contains($0) }
        for id in missingIDs {
            if let tracked = trackedTouches[id] {
                handleTouchUp(fingerID: id, finalPoint: tracked.currentPoint, frame: frame, config: config, events: &events)
            }
        }

        return events
    }

    func visualSnapshots() -> [VisualTouchSnapshot] {
        trackedTouches.values
            .sorted { $0.fingerID < $1.fingerID }
            .map { tracked in
                let classification: TouchVisualClassification
                switch tracked.role {
                case .pendingEdge, .pendingCornerOrEdge:
                    classification = .pending
                case .sliding:
                    classification = .sliding
                case .passThrough:
                    classification = .passThrough
                case .palm:
                    classification = .palm
                case .ignored:
                    classification = .ignored
                }
                return VisualTouchSnapshot(
                    id: tracked.fingerID,
                    point: tracked.currentPoint,
                    classification: classification
                )
            }
    }

    private func makeInitialTrackedTouch(
        sample: TouchSample,
        frame: GestureFrameInput,
        nonPalmCount: Int,
        config: TouchPadConfiguration,
        events: inout [GestureEvent]
    ) -> TrackedTouch {
        let point = sample.point
        let role: TouchRole

        if isPalmSample(sample, config: config) {
            role = .palm
            events.append(.palmRejected)
        } else if frame.modifiersActive {
            role = .ignored
        } else if (frame.timestamp - frame.lastKeyDownTimestamp) < config.typingCooldownSeconds {
            role = .ignored
            events.append(.typingIgnored)
        } else if frame.isMouseButtonDown || activeSlideFingerID != nil || nonPalmCount >= 2 {
            // Either clicking/dragging, another slide is already locked, or 2+ fingers down
            role = .passThrough
        } else {
            let regions = Self.overlappingRegions(point: point, edgeSize: config.edgeSize, cornerSize: config.cornerSize)
            if let corner = regions.corner {
                let cAction = config.action(for: corner)
                let hEdge = regions.horizontalEdge
                let hAction = hEdge.map { config.action(for: $0) }
                let vEdge = regions.verticalEdge
                let vAction = vEdge.map { config.action(for: $0) }

                let hasCornerAction = cAction != .none
                let hasHEdgeAction = (hAction ?? .none) != .none
                let hasVEdgeAction = (vAction ?? .none) != .none

                if hasCornerAction || hasHEdgeAction || hasVEdgeAction {
                    role = .pendingCornerOrEdge(
                        corner: corner,
                        cornerAction: cAction,
                        horizontalEdge: hasHEdgeAction ? hEdge : nil,
                        horizontalAction: hasHEdgeAction ? hAction : nil,
                        verticalEdge: hasVEdgeAction ? vEdge : nil,
                        verticalAction: hasVEdgeAction ? vAction : nil
                    )
                } else {
                    role = .passThrough
                }
            } else if let vEdge = regions.verticalEdge {
                let action = config.action(for: vEdge)
                role = (action == .none) ? .passThrough : .pendingEdge(vEdge, action)
            } else if let hEdge = regions.horizontalEdge {
                let action = config.action(for: hEdge)
                role = (action == .none) ? .passThrough : .pendingEdge(hEdge, action)
            } else {
                role = .passThrough
            }
        }

        return TrackedTouch(
            fingerID: sample.fingerID,
            initialPoint: point,
            previousPoint: point,
            currentPoint: point,
            startTime: frame.timestamp,
            role: role,
            hadMultiFinger: nonPalmCount >= 2,
            hadButtonDown: frame.isMouseButtonDown
        )
    }

    private func handleTouchUp(
        fingerID: Int32,
        finalPoint: CGPoint,
        frame: GestureFrameInput,
        config: TouchPadConfiguration,
        events: inout [GestureEvent]
    ) {
        guard let tracked = trackedTouches.removeValue(forKey: fingerID) else { return }

        switch tracked.role {
        case .sliding(let edge, let action):
            if activeSlideFingerID == fingerID {
                activeSlideFingerID = nil
            }
            events.append(.slideEnded(edge: edge, action: action))

        case .pendingCornerOrEdge(let corner, let action, _, _, _, _):
            guard action != .none else { return }
            guard (frame.timestamp - frame.lastKeyDownTimestamp) >= config.typingCooldownSeconds else {
                lastCornerTap = nil
                events.append(.typingIgnored)
                return
            }
            let duration = frame.timestamp - tracked.startTime
            let travel = hypot(finalPoint.x - tracked.initialPoint.x, finalPoint.y - tracked.initialPoint.y)

            guard duration <= cornerTapMaxDuration,
                  travel <= cornerTapMaxMovement,
                  !tracked.hadMultiFinger,
                  !tracked.hadButtonDown,
                  !frame.isMouseButtonDown,
                  !frame.modifiersActive else {
                lastCornerTap = nil
                return
            }

            if let prev = lastCornerTap,
               prev.corner == corner,
               (tracked.startTime - prev.endTime) >= cornerDoubleTapMinGap,
               (frame.timestamp - prev.endTime) <= cornerDoubleTapMaxInterval,
               hypot(finalPoint.x - prev.point.x, finalPoint.y - prev.point.y) <= cornerDoubleTapMaxDistance {
                lastCornerTap = nil
                events.append(.cornerDoubleTapped(corner: corner, action: action))
            } else {
                lastCornerTap = CornerTapRecord(corner: corner, endTime: frame.timestamp, point: finalPoint)
            }

        case .pendingEdge, .passThrough, .palm, .ignored:
            break
        }
    }

    private func isPalmSample(_ sample: TouchSample, config: TouchPadConfiguration) -> Bool {
        sample.size > config.palmSizeThreshold ||
        sample.majorAxis > config.palmAxisThreshold ||
        sample.minorAxis > 11.5
    }
}
