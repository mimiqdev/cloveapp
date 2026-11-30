import CloveCore
import SwiftUI
import Testing
import UIKit

@testable import Clove

@MainActor
struct GroupAnchorTests {

    @Test func filmstripVerticalPanGestureGatesAxisAndDirectionBeforeRecognizing() {
        var dragEvents: [Bool] = []
        var triggerCount = 0
        let downGesture = FilmstripVerticalPanGesture(
            direction: .down,
            isEnabled: true,
            onDragChanged: { dragEvents.append($0) },
            onTrigger: { triggerCount += 1 })
        let downCoordinator = FilmstripVerticalPanGesture.Coordinator(downGesture)
        let pan = FilmstripTestPan()
        let hostView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 76))
        hostView.addGestureRecognizer(pan)

        // Horizontal and slightly diagonal horizontal drags fail before recognition begins.
        pan.travel = CGPoint(x: -36, y: 4)
        #expect(!downCoordinator.gestureRecognizerShouldBegin(pan))
        pan.travel = CGPoint(x: 20, y: 12)
        #expect(!downCoordinator.gestureRecognizerShouldBegin(pan))

        // Opposite vertical direction (upward) fails on downward recognizer.
        pan.travel = CGPoint(x: 0, y: -32)
        #expect(!downCoordinator.gestureRecognizerShouldBegin(pan))

        // Zero translation falls back to velocity for axis & direction check.
        pan.travel = .zero
        pan.velocityPoint = CGPoint(x: 180, y: 20)
        #expect(!downCoordinator.gestureRecognizerShouldBegin(pan))
        pan.velocityPoint = CGPoint(x: 0, y: 220)
        #expect(downCoordinator.gestureRecognizerShouldBegin(pan))

        // Disabled state rejects both touch reception and recognition.
        downCoordinator.parent = FilmstripVerticalPanGesture(
            direction: .down,
            isEnabled: false,
            onDragChanged: { dragEvents.append($0) },
            onTrigger: { triggerCount += 1 })
        pan.travel = CGPoint(x: 0, y: 36)
        #expect(
            !downCoordinator.gestureRecognizer(pan, shouldReceive: FilmstripTestTouch(hostView)))
        #expect(!downCoordinator.gestureRecognizerShouldBegin(pan))

        // Re-enable and verify downward vertical drag >= 24 pt tracks and triggers once.
        downCoordinator.parent = downGesture
        #expect(downCoordinator.gestureRecognizerShouldBegin(pan))
        pan.sampleState = .began
        downCoordinator.handle(pan)
        pan.travel = CGPoint(x: 4, y: 28)
        pan.sampleState = .ended
        downCoordinator.handle(pan)
        #expect(dragEvents == [true, false])
        #expect(triggerCount == 1)

        // Sub-threshold downward drag (< 24 pt) clears tracking without firing trigger.
        pan.travel = CGPoint(x: 0, y: 16)
        pan.sampleState = .began
        downCoordinator.handle(pan)
        pan.sampleState = .ended
        downCoordinator.handle(pan)
        #expect(dragEvents == [true, false, true, false])
        #expect(triggerCount == 1)

        // Upward recognizer accepts upward drags, rejects horizontal/downward drags.
        var upTriggers = 0
        let upGesture = FilmstripVerticalPanGesture(
            direction: .up,
            isEnabled: true,
            onDragChanged: { _ in },
            onTrigger: { upTriggers += 1 })
        let upCoordinator = FilmstripVerticalPanGesture.Coordinator(upGesture)
        pan.sampleState = .possible
        pan.travel = CGPoint(x: -40, y: -6)
        #expect(!upCoordinator.gestureRecognizerShouldBegin(pan))
        pan.travel = CGPoint(x: 0, y: 36)
        #expect(!upCoordinator.gestureRecognizerShouldBegin(pan))
        pan.travel = .zero
        pan.velocityPoint = CGPoint(x: 0, y: -200)
        #expect(upCoordinator.gestureRecognizerShouldBegin(pan))
        pan.travel = CGPoint(x: -4, y: -30)
        #expect(upCoordinator.gestureRecognizerShouldBegin(pan))
        pan.sampleState = .began
        upCoordinator.handle(pan)
        pan.sampleState = .ended
        upCoordinator.handle(pan)
        #expect(upTriggers == 1)
    }
}

@MainActor
private final class FilmstripTestPan: UIPanGestureRecognizer {
    var travel: CGPoint = .zero
    var velocityPoint: CGPoint = .zero
    var sampleState: UIGestureRecognizer.State = .possible

    override var state: UIGestureRecognizer.State {
        get { sampleState }
        set { sampleState = newValue }
    }

    override func translation(in view: UIView?) -> CGPoint { travel }
    override func velocity(in view: UIView?) -> CGPoint { velocityPoint }
}

@MainActor
private final class FilmstripTestTouch: UITouch {
    private let target: UIView

    init(_ target: UIView) {
        self.target = target
        super.init()
    }

    override var view: UIView? { target }

    override func location(in view: UIView?) -> CGPoint {
        target.convert(CGPoint(x: 20, y: 20), to: view)
    }
}
