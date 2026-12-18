import XCTest
@testable import TouchPad

final class GestureStateMachineTests: XCTestCase {
    private var config: TouchPadConfiguration!
    private var sm: GestureStateMachine!

    override func setUp() {
        super.setUp()
        config = TouchPadConfiguration()
        config.edgeSize = 0.14
        config.cornerSize = 0.18
        config.sensitivity = 1.0
        config.typingCooldownSeconds = 0.4
        sm = GestureStateMachine()
    }

    private func touch(
        id: Int32 = 1,
        x: Double,
        y: Double,
        size: Double = 1.0,
        majorAxis: Double = 8.0,
        phase: TouchPhase = .moved
    ) -> TouchSample {
        TouchSample(
            fingerID: id,
            x: x,
            y: y,
            size: size,
            majorAxis: majorAxis,
            minorAxis: 6.0,
            phase: phase
        )
    }

    private func frame(
        touches: [TouchSample],
        t: TimeInterval,
        mods: Bool = false,
        lastKey: TimeInterval = 0,
        buttonDown: Bool = false
    ) -> GestureFrameInput {
        GestureFrameInput(
            touches: touches,
            timestamp: t,
            modifiersActive: mods,
            lastKeyDownTimestamp: lastKey,
            isMouseButtonDown: buttonDown
        )
    }

    func testHitTestingEdgesCornersAndCenter() {
        XCTAssertEqual(GestureStateMachine.hitTest(point: CGPoint(x: 0.05, y: 0.90), edgeSize: 0.14, cornerSize: 0.18), .corner(.topLeft))
        XCTAssertEqual(GestureStateMachine.hitTest(point: CGPoint(x: 0.95, y: 0.90), edgeSize: 0.14, cornerSize: 0.18), .corner(.topRight))
        XCTAssertEqual(GestureStateMachine.hitTest(point: CGPoint(x: 0.05, y: 0.10), edgeSize: 0.14, cornerSize: 0.18), .corner(.bottomLeft))
        XCTAssertEqual(GestureStateMachine.hitTest(point: CGPoint(x: 0.95, y: 0.10), edgeSize: 0.14, cornerSize: 0.18), .corner(.bottomRight))

        XCTAssertEqual(GestureStateMachine.hitTest(point: CGPoint(x: 0.06, y: 0.50), edgeSize: 0.14, cornerSize: 0.18), .edge(.left))
        XCTAssertEqual(GestureStateMachine.hitTest(point: CGPoint(x: 0.94, y: 0.50), edgeSize: 0.14, cornerSize: 0.18), .edge(.right))
        XCTAssertEqual(GestureStateMachine.hitTest(point: CGPoint(x: 0.50, y: 0.94), edgeSize: 0.14, cornerSize: 0.18), .edge(.top))
        XCTAssertEqual(GestureStateMachine.hitTest(point: CGPoint(x: 0.50, y: 0.06), edgeSize: 0.14, cornerSize: 0.18), .edge(.bottom))

        XCTAssertEqual(GestureStateMachine.hitTest(point: CGPoint(x: 0.50, y: 0.50), edgeSize: 0.14, cornerSize: 0.18), .center)
    }

    func testLeftEdgeSlideEmitsRelativeDeltasWithNoInitialJump() {
        let e1 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.40, phase: .began)], t: 10.0), config: config)
        XCTAssertTrue(e1.isEmpty)
        XCTAssertFalse(sm.isActivelySliding)

        // Move vertically past lock threshold -> slideBegan with zero jump
        let e2 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.45, phase: .moved)], t: 10.02), config: config)
        XCTAssertEqual(e2, [.slideBegan(edge: .left, action: .screenBrightness)])
        XCTAssertTrue(sm.isActivelySliding)

        // Subsequent vertical move produces relative delta
        let e3 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.55, phase: .moved)], t: 10.04), config: config)
        XCTAssertEqual(e3.count, 1)
        if case .slideDelta(let edge, let action, let delta) = e3[0] {
            XCTAssertEqual(edge, .left)
            XCTAssertEqual(action, .screenBrightness)
            XCTAssertEqual(delta, 0.10, accuracy: 0.0001)
        } else {
            XCTFail("Expected slideDelta")
        }

        // Lift emits slideEnded
        let e4 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.55, phase: .ended)], t: 10.06), config: config)
        XCTAssertEqual(e4, [.slideEnded(edge: .left, action: .screenBrightness)])
        XCTAssertFalse(sm.isActivelySliding)
    }

    func testTapInRegionIsNormalClick() {
        let e1 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.50, phase: .began)], t: 10.0), config: config)
        let e2 = sm.process(frame: frame(touches: [touch(x: 0.052, y: 0.502, phase: .ended)], t: 10.08), config: config)
        XCTAssertTrue(e1.isEmpty)
        XCTAssertTrue(e2.isEmpty)
    }

    func testPressAndDragInRegionIsNormalDrag() {
        let e1 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.40, phase: .began)], t: 10.0, buttonDown: true), config: config)
        let e2 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.60, phase: .moved)], t: 10.05, buttonDown: true), config: config)
        let e3 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.60, phase: .ended)], t: 10.10, buttonDown: false), config: config)
        XCTAssertTrue(e1.isEmpty)
        XCTAssertTrue(e2.isEmpty)
        XCTAssertTrue(e3.isEmpty)
    }

    func testLandInRegionAndMoveSidewaysIsNormalCursorMove() {
        _ = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.50, phase: .began)], t: 10.0), config: config)
        // Move sideways inward (dx = 0.06)
        let e2 = sm.process(frame: frame(touches: [touch(x: 0.11, y: 0.505, phase: .moved)], t: 10.02), config: config)
        // Even if later moving vertically, stays passThrough
        let e3 = sm.process(frame: frame(touches: [touch(x: 0.11, y: 0.70, phase: .moved)], t: 10.05), config: config)
        XCTAssertTrue(e2.isEmpty)
        XCTAssertTrue(e3.isEmpty)
        XCTAssertFalse(sm.isActivelySliding)
    }

    func testLandOutsideRegionAndMoveIntoItIsNormalCursorMove() {
        _ = sm.process(frame: frame(touches: [touch(x: 0.40, y: 0.50, phase: .began)], t: 10.0), config: config)
        let e2 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.50, phase: .moved)], t: 10.03), config: config)
        let e3 = sm.process(frame: frame(touches: [touch(x: 0.05, y: 0.75, phase: .moved)], t: 10.06), config: config)
        XCTAssertTrue(e2.isEmpty)
        XCTAssertTrue(e3.isEmpty)
        XCTAssertFalse(sm.isActivelySliding)
    }

    func testTwoFingerScrollInsideRegionIsNormalScroll() {
        let f1 = touch(id: 1, x: 0.05, y: 0.40, phase: .began)
        let f2 = touch(id: 2, x: 0.09, y: 0.42, phase: .began)
        let e1 = sm.process(frame: frame(touches: [f1, f2], t: 10.0), config: config)
        let e2 = sm.process(frame: frame(touches: [
            touch(id: 1, x: 0.05, y: 0.65, phase: .moved),
            touch(id: 2, x: 0.09, y: 0.67, phase: .moved)
        ], t: 10.05), config: config)
        XCTAssertTrue(e1.isEmpty)
        XCTAssertTrue(e2.isEmpty)
        XCTAssertFalse(sm.isActivelySliding)
    }

    func testPalmModifierAndTypingCooldownAreIgnored() {
        // Palm
        let palmEvents = sm.process(frame: frame(touches: [touch(id: 1, x: 0.05, y: 0.50, size: 3.5, phase: .began)], t: 10.0), config: config)
        XCTAssertEqual(palmEvents, [.palmRejected])
        _ = sm.process(frame: frame(touches: [touch(id: 1, x: 0.05, y: 0.70, size: 3.5, phase: .moved)], t: 10.03), config: config)
        XCTAssertFalse(sm.isActivelySliding)
        _ = sm.process(frame: frame(touches: [], t: 10.05), config: config)

        // Modifier held
        _ = sm.process(frame: frame(touches: [touch(id: 2, x: 0.05, y: 0.40, phase: .began)], t: 11.0, mods: true), config: config)
        let modMove = sm.process(frame: frame(touches: [touch(id: 2, x: 0.05, y: 0.60, phase: .moved)], t: 11.04, mods: true), config: config)
        XCTAssertTrue(modMove.isEmpty)
        XCTAssertFalse(sm.isActivelySliding)
        _ = sm.process(frame: frame(touches: [], t: 11.06), config: config)

        // Within 0.4s of typing
        let typeEvents = sm.process(frame: frame(touches: [touch(id: 3, x: 0.05, y: 0.40, phase: .began)], t: 12.25, lastKey: 12.0), config: config)
        XCTAssertEqual(typeEvents, [.typingIgnored])
        let typeMove = sm.process(frame: frame(touches: [touch(id: 3, x: 0.05, y: 0.65, phase: .moved)], t: 12.28, lastKey: 12.0), config: config)
        XCTAssertTrue(typeMove.isEmpty)
        XCTAssertFalse(sm.isActivelySliding)
    }

    func testActiveSlideFollowsFingerOutsideRegionAndWithSecondFinger() {
        _ = sm.process(frame: frame(touches: [touch(id: 1, x: 0.05, y: 0.40, phase: .began)], t: 10.0), config: config)
        let began = sm.process(frame: frame(touches: [touch(id: 1, x: 0.05, y: 0.45, phase: .moved)], t: 10.02), config: config)
        XCTAssertEqual(began, [.slideBegan(edge: .left, action: .screenBrightness)])

        // Finger 1 drifts into center (x = 0.40) AND Finger 2 lands!
        let driftWithSecond = sm.process(frame: frame(touches: [
            touch(id: 1, x: 0.40, y: 0.55, phase: .moved),
            touch(id: 2, x: 0.80, y: 0.50, phase: .began)
        ], t: 10.05), config: config)

        XCTAssertEqual(driftWithSecond.count, 1)
        if case .slideDelta(_, _, let delta) = driftWithSecond[0] {
            XCTAssertEqual(delta, 0.10, accuracy: 0.0001)
        } else {
            XCTFail("Expected slideDelta to continue following finger 1")
        }

        // Finger 2 lifts first -> slide MUST continue!
        let f2Lift = sm.process(frame: frame(touches: [
            touch(id: 1, x: 0.40, y: 0.60, phase: .moved),
            touch(id: 2, x: 0.80, y: 0.50, phase: .ended)
        ], t: 10.08), config: config)
        XCTAssertTrue(sm.isActivelySliding)
        XCTAssertEqual(f2Lift.count, 1)

        // Finger 1 lifts -> slideEnded
        let f1Lift = sm.process(frame: frame(touches: [
            touch(id: 1, x: 0.40, y: 0.60, phase: .ended)
        ], t: 10.10), config: config)
        XCTAssertEqual(f1Lift, [.slideEnded(edge: .left, action: .screenBrightness)])
        XCTAssertFalse(sm.isActivelySliding)
    }

    func testCornerDoubleTapTriggersConfiguredAction() {
        // First tap in Top-Right corner (Play/Pause)
        _ = sm.process(frame: frame(touches: [touch(id: 1, x: 0.92, y: 0.92, phase: .began)], t: 20.00), config: config)
        let firstUp = sm.process(frame: frame(touches: [touch(id: 1, x: 0.92, y: 0.92, phase: .ended)], t: 20.06), config: config)
        XCTAssertTrue(firstUp.isEmpty)

        // Second tap within 0.36s
        _ = sm.process(frame: frame(touches: [touch(id: 2, x: 0.93, y: 0.91, phase: .began)], t: 20.16), config: config)
        let secondUp = sm.process(frame: frame(touches: [touch(id: 2, x: 0.93, y: 0.91, phase: .ended)], t: 20.22), config: config)
        XCTAssertEqual(secondUp, [.cornerDoubleTapped(corner: .topRight, action: .playPause)])
    }

    func testCompleteEdgesSlideEvenWhenStartingInsideCorners() {
        // Horizontal slide starting inside Top-Left corner triggers Top Edge (.trackSlider)
        _ = sm.process(frame: frame(touches: [touch(id: 1, x: 0.05, y: 0.93, phase: .began)], t: 30.00), config: config)
        let topBegan = sm.process(frame: frame(touches: [touch(id: 1, x: 0.12, y: 0.93, phase: .moved)], t: 30.03), config: config)
        XCTAssertEqual(topBegan, [.slideBegan(edge: .top, action: .trackSlider)])
        _ = sm.process(frame: frame(touches: [touch(id: 1, x: 0.12, y: 0.93, phase: .ended)], t: 30.06), config: config)

        // Vertical slide starting inside Top-Left corner triggers Left Edge (.screenBrightness)
        _ = sm.process(frame: frame(touches: [touch(id: 2, x: 0.05, y: 0.93, phase: .began)], t: 31.00), config: config)
        let leftBegan = sm.process(frame: frame(touches: [touch(id: 2, x: 0.05, y: 0.86, phase: .moved)], t: 31.03), config: config)
        XCTAssertEqual(leftBegan, [.slideBegan(edge: .left, action: .screenBrightness)])
        _ = sm.process(frame: frame(touches: [touch(id: 2, x: 0.05, y: 0.86, phase: .ended)], t: 31.06), config: config)

        // Diagonal inward move from Top-Left corner is normal cursor move (neither corner nor edge)
        _ = sm.process(frame: frame(touches: [touch(id: 3, x: 0.05, y: 0.93, phase: .began)], t: 32.00), config: config)
        let diagMove = sm.process(frame: frame(touches: [touch(id: 3, x: 0.15, y: 0.83, phase: .moved)], t: 32.03), config: config)
        let diagEnd = sm.process(frame: frame(touches: [touch(id: 3, x: 0.15, y: 0.83, phase: .ended)], t: 32.06), config: config)
        XCTAssertTrue(diagMove.isEmpty)
        XCTAssertTrue(diagEnd.isEmpty)
        XCTAssertFalse(sm.isActivelySliding)
    }

    func testSingleTapAndBounceNeverTriggerCornerDoubleTap() {
        // Single tap
        _ = sm.process(frame: frame(touches: [touch(id: 1, x: 0.92, y: 0.92, phase: .began)], t: 40.00), config: config)
        let up1 = sm.process(frame: frame(touches: [touch(id: 1, x: 0.92, y: 0.92, phase: .ended)], t: 40.06), config: config)
        XCTAssertTrue(up1.isEmpty)

        // Contact bounce < 30ms later should NOT double-trigger
        _ = sm.process(frame: frame(touches: [touch(id: 2, x: 0.92, y: 0.92, phase: .began)], t: 40.075), config: config)
        let bounceUp = sm.process(frame: frame(touches: [touch(id: 2, x: 0.92, y: 0.92, phase: .ended)], t: 40.11), config: config)
        XCTAssertTrue(bounceUp.isEmpty)
    }

    func testTypingDuringPendingCornerOrSlideIsIgnored() {
        // Tap 1 lands before typing
        _ = sm.process(frame: frame(touches: [touch(id: 1, x: 0.92, y: 0.92, phase: .began)], t: 50.00, lastKey: 40.0), config: config)
        _ = sm.process(frame: frame(touches: [touch(id: 1, x: 0.92, y: 0.92, phase: .ended)], t: 50.05, lastKey: 40.0), config: config)

        // Tap 2 lands, then user presses a key mid-tap
        _ = sm.process(frame: frame(touches: [touch(id: 2, x: 0.92, y: 0.92, phase: .began)], t: 50.14, lastKey: 40.0), config: config)
        let upWhileTyping = sm.process(frame: frame(touches: [touch(id: 2, x: 0.92, y: 0.92, phase: .ended)], t: 50.19, lastKey: 50.16), config: config)
        XCTAssertEqual(upWhileTyping, [.typingIgnored])
    }

    func testEarlyBrushSlideAbortedWhenTypingStartsImmediately() {
        _ = sm.process(frame: frame(touches: [touch(id: 1, x: 0.05, y: 0.40, phase: .began)], t: 60.00, lastKey: 50.0), config: config)
        let began = sm.process(frame: frame(touches: [touch(id: 1, x: 0.05, y: 0.43, phase: .moved)], t: 60.03, lastKey: 50.0), config: config)
        XCTAssertEqual(began, [.slideBegan(edge: .left, action: .screenBrightness)])
        XCTAssertTrue(sm.isActivelySliding)

        // User presses a key 50ms later while typing -> abort accidental slide
        let aborted = sm.process(frame: frame(touches: [touch(id: 1, x: 0.05, y: 0.45, phase: .moved)], t: 60.08, lastKey: 60.07), config: config)
        XCTAssertEqual(aborted, [.slideEnded(edge: .left, action: .screenBrightness), .typingIgnored])
        XCTAssertFalse(sm.isActivelySliding)
    }

    func testUpdateVersionComparison() {
        XCTAssertTrue(UpdateService.isVersion("1.0.1", newerThan: "1.0.0"))
        XCTAssertTrue(UpdateService.isVersion("1.1.0", newerThan: "1.0.9"))
        XCTAssertTrue(UpdateService.isVersion("2.0", newerThan: "1.9.9"))
        XCTAssertFalse(UpdateService.isVersion("1.0.0", newerThan: "1.0.0"))
        XCTAssertFalse(UpdateService.isVersion("0.9.9", newerThan: "1.0.0"))
    }
}
