import CloveCore
import CloveImaging
import Foundation
import SwiftUI
import Testing
import UIKit

@testable import Clove

@Suite(.serialized)
@MainActor
struct DetailDisplayPresentationTests {
    @Test func markingSwipeSessionTransitionsProduceMatchingDisplayChipStages() throws {
        let threeStars = try #require(Rating(rawValue: 3))
        var session = MarkingSwipeSession(
            startingRating: threeStars, containerHeight: 650)

        let startingStage = VerticalStarBarDisplay.chipStage(
            for: session.rating, isReject: session.rating == .rejected)
        #expect(startingStage.symbolName == "flag.slash")
        #expect(startingStage.token == .secondaryText)

        session.update(travel: 30)
        let fourStarStage = VerticalStarBarDisplay.chipStage(
            for: session.rating, isReject: session.rating == .rejected)
        #expect(session.rating.rawValue == 4)
        #expect(fourStarStage.symbolName == "flag.slash")
        #expect(fourStarStage.token == .secondaryText)

        session.update(travel: -36)
        let clearStage = VerticalStarBarDisplay.chipStage(
            for: session.rating, isReject: session.rating == .rejected)
        #expect(session.rating == .unrated)
        #expect(clearStage.symbolName == "star.slash")
        #expect(clearStage.token == .secondaryText)

        session.update(travel: -120)
        let rejectStage = VerticalStarBarDisplay.chipStage(
            for: session.rating, isReject: session.rating == .rejected)
        #expect(session.rating == .rejected)
        #expect(rejectStage.symbolName == "flag.slash.fill")
        #expect(rejectStage.token == .reject)
    }

    @Test func productionPlaceholderReadsTheGridCacheWithoutRequestingGridWork() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let pixels = try testPixels(gray: 0.4)
        let file = directory.appendingPathComponent("photo.JPG")
        let data = try #require(UIImage(cgImage: pixels).jpegData(compressionQuality: 0.9))
        try data.write(to: file)
        let set = try PhotoSet(
            folderID: FolderIdentity(rawValue: "placeholder"), relativeFolderPath: "", jpegURL: file
        )
        let cache = try ThumbnailCache(directory: directory.appendingPathComponent("cache"))
        let request = ThumbnailRequest(
            source: file, revision: try ThumbnailRevision.read(from: file),
            locationIdentity: set.id.folderID.rawValue)
        try cache.store(.available(Thumbnail(image: pixels, route: .always)), for: request)
        let grid = RefusedPlaceholderThumbnails()
        let pipeline = DetailPipeline()
        let source = PipelineDetailImages(pipeline: pipeline, thumbnails: cache, set: { _ in set })
        let placeholder = await source.placeholder(for: set.id, gridThumbnails: grid)
        #expect(placeholder === pixels)
        #expect(grid.requests == 0)
        await pipeline.close()
    }

    @Test func zoomBeginningCancelsAnInProgressNavigationPan() throws {
        let preview = DetailZoomContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 650))
        preview.hasNext = true
        preview.layoutIfNeeded()
        let scroll = try #require(preview.subviews.first as? UIScrollView)
        let pan = try #require(
            preview.gestureRecognizers?.compactMap { $0 as? UIPanGestureRecognizer }.first)
        var navigations = 0
        preview.onStep = { _ in navigations += 1 }
        // No physical touches exist here: feed travel separately, but cancel the real recognizer.
        pan.delegate = nil
        pan.setValue(UIGestureRecognizer.State.began.rawValue, forKey: "state")
        try #require(pan.state == .began)
        pan.delegate = preview
        let sample = DetailTestPan()
        sample.travel = CGPoint(x: -15, y: 0)
        try #require(preview.gestureRecognizerShouldBegin(sample))
        preview.handleMarkingPan(sample)
        sample.travel = CGPoint(x: -180, y: 0)
        sample.sampleState = .changed
        preview.handleMarkingPan(sample)
        #expect(scroll.transform == .identity)
        #expect(scroll.frame == preview.bounds)
        preview.scrollViewWillBeginZooming(scroll, with: scroll.subviews.first)
        #expect(pan.state == .cancelled || pan.state == .failed)
        // Without physical touches UIKit does not dispatch the terminal action; deliver it here.
        preview.handleMarkingPan(pan)
        #expect(scroll.transform == .identity)
        #expect(pan.isEnabled)
        #expect(navigations == 0)
    }

    /// At fit, horizontal drags keep the photo stationary and step only on release (#244).
    @Test func fitNavigationKeepsThePhotoStationaryDuringDragAndStillNavigates() throws {
        let preview = DetailZoomContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 650))
        preview.hasPrevious = true
        preview.hasNext = true
        let old = try testPixels(gray: 0)
        let replacement = try testPixels(gray: 1)
        preview.setImage(old)
        preview.layoutIfNeeded()
        let scroll = try #require(preview.subviews.first as? UIScrollView)
        let image = try #require(scroll.subviews.first as? UIImageView)
        var steps: [Int] = []
        preview.onStep = { steps.append($0) }
        #expect(preview.clipsToBounds)

        for (travelX, expected) in [(-180.0, 1), (180.0, -1)] {
            let pan = DetailTestPan()
            pan.travel = CGPoint(x: travelX < 0 ? -15 : 15, y: 0)
            try #require(preview.gestureRecognizerShouldBegin(pan))
            preview.handleMarkingPan(pan)
            #expect(scroll.transform == .identity)
            #expect(image.frame == preview.bounds)
            pan.sampleState = .changed
            pan.travel = CGPoint(x: travelX, y: 0)
            preview.handleMarkingPan(pan)
            #expect(scroll.transform == .identity)
            #expect(scroll.frame == preview.bounds)
            #expect(image.frame == preview.bounds)
            let countBeforeRelease = steps.count
            pan.sampleState = .ended
            preview.handleMarkingPan(pan)
            #expect(steps.count == countBeforeRelease + 1)
            #expect(steps.last == expected)
            #expect(scroll.transform == .identity)
        }

        // Below-threshold release keeps the photo stationary and does not navigate.
        let shortPan = DetailTestPan()
        shortPan.travel = CGPoint(x: -15, y: 0)
        try #require(preview.gestureRecognizerShouldBegin(shortPan))
        preview.handleMarkingPan(shortPan)
        shortPan.sampleState = .changed
        shortPan.travel = CGPoint(x: -40, y: 0)
        preview.handleMarkingPan(shortPan)
        #expect(scroll.transform == .identity)
        shortPan.sampleState = .ended
        preview.handleMarkingPan(shortPan)
        #expect(steps == [1, -1])
        #expect(scroll.transform == .identity)

        preview.setImage(replacement)
        #expect(scroll.transform == .identity)
        #expect(image.image?.cgImage === replacement)
    }

    /// A single tap toggles chrome at both fit and zoomed scales, waiting on double-tap first
    /// so returning to fit never toggles chrome (#273).
    @Test func chromeTapIsLiveAtFitAndZoomed() throws {
        let preview = DetailZoomContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 650))
        preview.setImage(try testPixels(gray: 0))
        preview.setNeedsLayout()
        preview.layoutIfNeeded()
        var chromeToggles = 0
        preview.onChromeToggle = { chromeToggles += 1 }
        #expect(preview.chromeTapIsEnabled)
        preview.apply(DetailZoomCommand(id: 1, kind: .scale(2, anchor: .center)))
        #expect(preview.chromeTapIsEnabled)
        let toggleAction = try #require(
            preview.subviews.compactMap { $0.accessibilityCustomActions }.flatMap { $0 }.first)
        #expect(toggleAction.name == "Show or hide controls")
        #expect((preview as NSObject).perform(toggleAction.selector) != nil)
        #expect(chromeToggles == 1)
        preview.apply(DetailZoomCommand(id: 2, kind: .fit))
        #expect(preview.chromeTapIsEnabled)
    }

    @Test func tapsAreUniformAcrossEdgesAndZoomedHorizontalSwipesSwitchPhotos() throws {
        let preview = DetailZoomContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 650))
        preview.hasPrevious = true
        preview.hasNext = true
        preview.setImage(try testPixels(gray: 0))
        preview.layoutIfNeeded()
        let scroll = try #require(preview.subviews.first as? UIScrollView)
        let taps = (scroll.gestureRecognizers ?? []).compactMap { $0 as? UITapGestureRecognizer }
        #expect(taps.count == 2)
        #expect(taps.map(\.numberOfTapsRequired).sorted() == [1, 2])
        for tap in taps {
            #expect(preview.gestureRecognizerShouldBegin(tap))
        }

        // A zoomed one-finger horizontal drag keeps the fit navigation in the default mode.
        var steps = 0
        preview.onStep = { _ in steps += 1 }
        preview.apply(DetailZoomCommand(id: 1, kind: .scale(2, anchor: .center)))
        let zoomedPan = DetailTestPan()
        zoomedPan.travel = CGPoint(x: -180, y: 0)
        try #require(preview.gestureRecognizerShouldBegin(zoomedPan))
        preview.handleMarkingPan(zoomedPan)
        zoomedPan.sampleState = .ended
        preview.handleMarkingPan(zoomedPan)
        #expect(steps == 1)
    }

    @Test func zoomedGestureAvailabilityFollowsModeZoomAndGesturesEnabled() throws {
        let preview = DetailZoomContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 650))
        preview.setImage(try testPixels(gray: 0))
        preview.setNeedsLayout()
        preview.layoutIfNeeded()
        let scroll = try #require(preview.subviews.first as? UIScrollView)

        func applySettings(mode: ZoomedGestures, gesturesEnabled: Bool) {
            var settings = AppSettings()
            settings.zoomedGestures = mode
            settings.gesturesEnabled = gesturesEnabled
            preview.rules = MarkingInputRules(settings: settings)
        }

        // At fit: 1-finger pan enabled (navigation still lives there), 2-finger zoomed swipe off,
        // chrome tap on, and the scroll view pans with one finger in every zoomed mode.
        for mode in ZoomedGestures.allCases {
            for gesturesEnabled in [true, false] {
                applySettings(mode: mode, gesturesEnabled: gesturesEnabled)
                #expect(!preview.isZoomed)
                #expect(preview.chromeTapIsEnabled)
                #expect(preview.markingPanIsEnabled)
                #expect(!preview.twoFingerMarkingSwipeIsEnabled)
                #expect(scroll.panGestureRecognizer.minimumNumberOfTouches == 1)
            }
        }

        // While zoomed: recognizers follow `zoomedGestures` and `gesturesEnabled`, while chrome tap
        // stays on.
        preview.apply(DetailZoomCommand(id: 1, kind: .scale(2, anchor: .center)))
        #expect(preview.isZoomed)
        #expect(preview.chromeTapIsEnabled)

        applySettings(mode: .rateAndSwitch, gesturesEnabled: true)
        #expect(preview.markingPanIsEnabled)
        #expect(!preview.twoFingerMarkingSwipeIsEnabled)
        // Two-finger drags pan and pinch, so a single-finger drag keeps its culling actions.
        #expect(scroll.panGestureRecognizer.minimumNumberOfTouches == 2)
        #expect(
            !preview.gestureRecognizer(
                preview.twoFingerSwipeRecognizer,
                shouldBeRequiredToFailBy: scroll.panGestureRecognizer))

        applySettings(mode: .pan, gesturesEnabled: true)
        #expect(!preview.markingPanIsEnabled)
        #expect(preview.twoFingerMarkingSwipeIsEnabled)
        #expect(scroll.panGestureRecognizer.minimumNumberOfTouches == 1)
        #expect(
            preview.gestureRecognizer(
                preview.twoFingerSwipeRecognizer,
                shouldBeRequiredToFailBy: scroll.panGestureRecognizer))

        // Marking gestures off stops vertical input; horizontal switching stays live in
        // `.rateAndSwitch`, exactly as it does at fit.
        applySettings(mode: .rateAndSwitch, gesturesEnabled: false)
        #expect(preview.markingPanIsEnabled)
        #expect(!preview.twoFingerMarkingSwipeIsEnabled)
        let verticalOff = DetailTestPan()
        verticalOff.travel = CGPoint(x: 0, y: -40)
        #expect(!preview.gestureRecognizerShouldBegin(verticalOff))
        let horizontal = DetailTestPan()
        horizontal.travel = CGPoint(x: -60, y: 2)
        #expect(preview.gestureRecognizerShouldBegin(horizontal))

        applySettings(mode: .rateAndSwitch, gesturesEnabled: true)
        let verticalOn = DetailTestPan()
        verticalOn.travel = CGPoint(x: 0, y: -40)
        #expect(preview.gestureRecognizerShouldBegin(verticalOn))
        #expect(preview.gestureRecognizerShouldBegin(horizontal))

        // `.pan` leaves one-finger drags to the scroll view, with or without marking gestures.
        for gesturesEnabled in [true, false] {
            applySettings(mode: .pan, gesturesEnabled: gesturesEnabled)
            #expect(!preview.markingPanIsEnabled)
            #expect(preview.twoFingerMarkingSwipeIsEnabled == gesturesEnabled)
            #expect(
                preview.gestureRecognizerShouldBegin(preview.twoFingerSwipeRecognizer)
                    == gesturesEnabled)
            let vertical = DetailTestPan()
            vertical.travel = CGPoint(x: 0, y: -40)
            #expect(!preview.gestureRecognizerShouldBegin(vertical))
        }

        // Returning to fit restores fit availability.
        applySettings(mode: .pan, gesturesEnabled: true)
        preview.apply(DetailZoomCommand(id: 2, kind: .fit))
        #expect(!preview.isZoomed)
        #expect(preview.chromeTapIsEnabled)
        #expect(preview.markingPanIsEnabled)
        #expect(!preview.twoFingerMarkingSwipeIsEnabled)
        #expect(scroll.panGestureRecognizer.minimumNumberOfTouches == 1)
    }

    @Test func zoomedPanTwoFingerSwipeRatesWithoutPinchAndPinchNeverRates() throws {
        func makeZoomedPreview() throws -> (
            preview: DetailZoomContainerView,
            feedback: DetailSwipeFeedback,
            twoFingerCommits: () -> [Rating],
            singleFingerCommits: () -> [Rating]
        ) {
            let preview = DetailZoomContainerView(
                frame: CGRect(x: 0, y: 0, width: 390, height: 650))
            preview.setImage(try testPixels(gray: 0))
            var settings = AppSettings()
            settings.zoomedGestures = .pan
            preview.rules = MarkingInputRules(settings: settings)
            let region = DetailFocusRegion(
                id: "clove.detail.region.af.0",
                evidence: RegionSharpnessEvidence(
                    kind: .cameraAutofocus, groupIndex: nil,
                    region: NormalizedRegion(x: 0.4, y: 0.4, width: 0.2, height: 0.2),
                    score: RegionSharpnessScore(
                        tenengradMeanSquare: 1, sampledPixels: 64, sampledWidth: 8, sampledHeight: 8
                    ),
                    unavailableBecause: nil))
            preview.setFocusRegions([region])
            preview.setNeedsLayout()
            preview.layoutIfNeeded()
            preview.apply(DetailZoomCommand(id: 1, kind: .scale(2, anchor: .center)))
            let feedback = DetailSwipeFeedback()
            preview.feedback = feedback
            preview.currentRating = .unrated
            var twoFinger: [Rating] = []
            var singleFinger: [Rating] = []
            preview.onTwoFingerMarkingSwipe = { twoFinger.append($0) }
            preview.onMarkingSwipe = { singleFinger.append($0) }
            return (preview, feedback, { twoFinger }, { singleFinger })
        }

        // Parallel two-finger upward swipe recognizes, previews, and commits on first finger lift.
        do {
            let context = try makeZoomedPreview()
            let preview = context.preview
            let feedback = context.feedback
            let scroll = try #require(preview.subviews.first as? UIScrollView)
            let scrollPan = scroll.panGestureRecognizer
            let scrollPinch = try #require(scroll.pinchGestureRecognizer)
            let twoFingerSwipe = preview.twoFingerSwipeRecognizer
            #expect(twoFingerSwipe.isEnabled)

            // While zoomed in `.pan`, two-finger marking requires priority over scroll pinch/pan
            // and never runs simultaneously with them.
            #expect(
                preview.gestureRecognizer(twoFingerSwipe, shouldBeRequiredToFailBy: scrollPinch))
            #expect(preview.gestureRecognizer(twoFingerSwipe, shouldBeRequiredToFailBy: scrollPan))
            #expect(
                !preview.gestureRecognizer(
                    twoFingerSwipe, shouldRecognizeSimultaneouslyWith: scrollPinch))
            #expect(
                !preview.gestureRecognizer(
                    twoFingerSwipe, shouldRecognizeSimultaneouslyWith: scrollPan))

            // Focus region controls allow the zoomed two-finger swipe to start over them.
            if let control = findFocusControl(in: preview) {
                let regionTouch = DetailMutableTouch(view: control, location: control.center)
                #expect(preview.gestureRecognizer(twoFingerSwipe, shouldReceive: regionTouch))
            }

            let touch1 = DetailMutableTouch(view: preview, location: CGPoint(x: 150, y: 400))
            let touch2 = DetailMutableTouch(view: preview, location: CGPoint(x: 230, y: 400))
            let event = UIEvent()
            twoFingerSwipe.touchesBegan([touch1, touch2], with: event)
            #expect(twoFingerSwipe.state == .possible)

            touch1.locationPoint = CGPoint(x: 150, y: 380)
            touch2.locationPoint = CGPoint(x: 230, y: 380)
            twoFingerSwipe.touchesMoved([touch1, touch2], with: event)
            #expect(twoFingerSwipe.state == .began)
            #expect(preview.gestureRecognizerShouldBegin(twoFingerSwipe))
            preview.handleTwoFingerMarkingSwipe(twoFingerSwipe)
            #expect(feedback.isShowing)

            touch1.locationPoint = CGPoint(x: 150, y: 200)
            touch2.locationPoint = CGPoint(x: 230, y: 200)
            twoFingerSwipe.touchesMoved([touch1, touch2], with: event)
            #expect(twoFingerSwipe.state == .changed)
            preview.handleTwoFingerMarkingSwipe(twoFingerSwipe)

            // First finger lift immediately finishes the gesture without waiting for the second.
            twoFingerSwipe.touchesEnded([touch1], with: event)
            #expect(twoFingerSwipe.state == .ended)
            preview.handleTwoFingerMarkingSwipe(twoFingerSwipe)
            #expect(context.twoFingerCommits().count == 1)
            #expect(context.twoFingerCommits().first != .unrated)
            #expect(context.singleFingerCommits().isEmpty)
            #expect(!feedback.isShowing)
        }

        // Pinch (opposite / diverging touches) immediately fails and never rates.
        do {
            let context = try makeZoomedPreview()
            let twoFingerSwipe = context.preview.twoFingerSwipeRecognizer
            let pinch1 = DetailMutableTouch(
                view: context.preview, location: CGPoint(x: 160, y: 300))
            let pinch2 = DetailMutableTouch(
                view: context.preview, location: CGPoint(x: 220, y: 300))
            let event = UIEvent()
            twoFingerSwipe.touchesBegan([pinch1, pinch2], with: event)
            pinch1.locationPoint = CGPoint(x: 140, y: 315)
            pinch2.locationPoint = CGPoint(x: 240, y: 285)
            twoFingerSwipe.touchesMoved([pinch1, pinch2], with: event)
            #expect(twoFingerSwipe.didFailInCurrentSequence)
            #expect(twoFingerSwipe.state == .failed || twoFingerSwipe.state == .possible)
            context.preview.handleTwoFingerMarkingSwipe(twoFingerSwipe)
            #expect(context.twoFingerCommits().isEmpty)
            #expect(!context.feedback.isShowing)
        }

        // Two-finger horizontal pan fails and never rates.
        do {
            let context = try makeZoomedPreview()
            let twoFingerSwipe = context.preview.twoFingerSwipeRecognizer
            let pan1 = DetailMutableTouch(view: context.preview, location: CGPoint(x: 160, y: 300))
            let pan2 = DetailMutableTouch(view: context.preview, location: CGPoint(x: 220, y: 300))
            let event = UIEvent()
            twoFingerSwipe.touchesBegan([pan1, pan2], with: event)
            pan1.locationPoint = CGPoint(x: 190, y: 302)
            pan2.locationPoint = CGPoint(x: 250, y: 302)
            twoFingerSwipe.touchesMoved([pan1, pan2], with: event)
            #expect(twoFingerSwipe.didFailInCurrentSequence)
            #expect(twoFingerSwipe.state == .failed || twoFingerSwipe.state == .possible)
            #expect(context.twoFingerCommits().isEmpty)
        }

        // Single-finger vertical drag while zoomed in `.pan` fails two-finger swipe so scroll pan runs.
        do {
            let context = try makeZoomedPreview()
            let twoFingerSwipe = context.preview.twoFingerSwipeRecognizer
            let single = DetailMutableTouch(
                view: context.preview, location: CGPoint(x: 190, y: 300))
            let event = UIEvent()
            twoFingerSwipe.touchesBegan([single], with: event)
            single.locationPoint = CGPoint(x: 190, y: 280)
            twoFingerSwipe.touchesMoved([single], with: event)
            #expect(twoFingerSwipe.didFailInCurrentSequence)
            #expect(twoFingerSwipe.state == .failed || twoFingerSwipe.state == .possible)
            #expect(context.twoFingerCommits().isEmpty)
        }
    }

    @Test func anchorSymmetricSwipeWorksConsistentlyAtFitAndZoomedTwoFinger() throws {
        // Fit single-finger drag: immediate preview from first movement at H = 650 (rejectTravel = 65pt).
        do {
            let preview = DetailZoomContainerView(
                frame: CGRect(x: 0, y: 0, width: 390, height: 650))
            preview.setImage(try testPixels(gray: 0))
            preview.setNeedsLayout()
            preview.layoutIfNeeded()
            let feedback = DetailSwipeFeedback()
            preview.feedback = feedback
            preview.currentRating = .unrated
            var commits: [Rating] = []
            preview.onMarkingSwipe = { commits.append($0) }

            let pan = try #require(
                preview.gestureRecognizers?.compactMap { $0 as? UIPanGestureRecognizer }.first)
            let start = CGPoint(x: 195, y: 400)
            _ = preview.gestureRecognizer(
                pan, shouldReceive: DetailMutableTouch(view: preview, location: start))
            let testPan = DetailTestPan()
            testPan.locationPoint = CGPoint(x: 195, y: 470)
            testPan.travel = CGPoint(x: 0, y: 70)
            try #require(preview.gestureRecognizerShouldBegin(testPan))
            preview.handleMarkingPan(testPan)
            #expect(feedback.rating == .rejected)
            testPan.sampleState = .ended
            preview.handleMarkingPan(testPan)
            #expect(commits == [.rejected])
        }

        // Zoomed two-finger drag in `.pan` from 3★ at H = 650 (clear = 32.5pt, reject = 65pt, two-step = 97.5pt, upEntry = 19.5pt).
        do {
            let three = try #require(Rating(rawValue: 3))
            let preview = DetailZoomContainerView(
                frame: CGRect(x: 0, y: 0, width: 390, height: 650))
            preview.setImage(try testPixels(gray: 0))
            var settings = AppSettings()
            settings.zoomedGestures = .pan
            preview.rules = MarkingInputRules(settings: settings)
            preview.setNeedsLayout()
            preview.layoutIfNeeded()
            preview.apply(DetailZoomCommand(id: 1, kind: .scale(2, anchor: .center)))
            let feedback = DetailSwipeFeedback()
            preview.feedback = feedback
            preview.currentRating = three
            var commits: [Rating] = []
            preview.onTwoFingerMarkingSwipe = { commits.append($0) }

            let twoFinger = preview.twoFingerSwipeRecognizer
            let t1 = DetailMutableTouch(view: preview, location: CGPoint(x: 150, y: 400))
            let t2 = DetailMutableTouch(view: preview, location: CGPoint(x: 230, y: 400))
            let event = UIEvent()
            twoFinger.touchesBegan([t1, t2], with: event)

            t1.locationPoint = CGPoint(x: 150, y: 436)
            t2.locationPoint = CGPoint(x: 230, y: 436)
            twoFinger.touchesMoved([t1, t2], with: event)
            #expect(twoFinger.state == .began)
            preview.handleTwoFingerMarkingSwipe(twoFinger)
            #expect(feedback.rating == .unrated)

            t1.locationPoint = CGPoint(x: 150, y: 525)
            t2.locationPoint = CGPoint(x: 230, y: 525)
            twoFinger.touchesMoved([t1, t2], with: event)
            preview.handleTwoFingerMarkingSwipe(twoFinger)
            #expect(feedback.rating == .rejected)

            t1.locationPoint = CGPoint(x: 150, y: 370)
            t2.locationPoint = CGPoint(x: 230, y: 370)
            twoFinger.touchesMoved([t1, t2], with: event)
            preview.handleTwoFingerMarkingSwipe(twoFinger)
            #expect(feedback.rating?.rawValue == 4)

            t1.locationPoint = CGPoint(x: 150, y: 400)
            t2.locationPoint = CGPoint(x: 230, y: 400)
            twoFinger.touchesMoved([t1, t2], with: event)
            preview.handleTwoFingerMarkingSwipe(twoFinger)
            #expect(feedback.rating == three)

            twoFinger.touchesEnded([t1], with: event)
            preview.handleTwoFingerMarkingSwipe(twoFinger)
            #expect(commits == [three])
        }
    }

    @Test func zoomedRateAndSwitchVerticalRatesAndHorizontalSwitchesWithoutPanning() throws {
        let preview = DetailZoomContainerView(frame: CGRect(x: 0, y: 0, width: 390, height: 650))
        preview.setImage(try testPixels(gray: 0))
        preview.hasPrevious = true
        preview.hasNext = true
        preview.setNeedsLayout()
        preview.layoutIfNeeded()
        // The launch default keeps the fit split while zoomed.
        preview.rules = MarkingInputRules(settings: AppSettings())
        preview.apply(DetailZoomCommand(id: 1, kind: .scale(2, anchor: .center)))

        var commits: [Rating] = []
        var steps = 0
        preview.onMarkingSwipe = { commits.append($0) }
        preview.onStep = { steps += $0 }

        let scroll = try #require(preview.subviews.first as? UIScrollView)
        let scrollPan = scroll.panGestureRecognizer
        let pan = try #require(
            preview.gestureRecognizers?.compactMap { $0 as? DetailSingleFingerPanGestureRecognizer }
                .first)
        #expect(pan.isEnabled)
        #expect(!preview.twoFingerSwipeRecognizer.isEnabled)
        // The scroll view's own pan waits for a second finger, so a one-finger drag never pans; the
        // marking pan is not made to wait for it either.
        #expect(scrollPan.minimumNumberOfTouches == 2)
        #expect(!preview.gestureRecognizer(pan, shouldBeRequiredToFailBy: scrollPan))
        #expect(!preview.gestureRecognizer(pan, shouldRecognizeSimultaneouslyWith: scrollPan))

        // Two touches immediately fail DetailSingleFingerPanGestureRecognizer so two-finger pan and
        // pinch do not stall, and they never rate or switch.
        let t1 = DetailMutableTouch(view: preview, location: CGPoint(x: 150, y: 300))
        let t2 = DetailMutableTouch(view: preview, location: CGPoint(x: 230, y: 300))
        pan.touchesBegan([t1, t2], with: UIEvent())
        #expect(pan.didFailForMultiTouch)
        #expect(pan.state == .failed || pan.state == .possible)

        // Vertical single-finger start begins marking and commits rating on release.
        let verticalStart = CGPoint(x: 195, y: 380)
        let vertical = DetailTestPan()
        vertical.locationPoint = verticalStart
        _ = preview.gestureRecognizer(
            pan, shouldReceive: DetailMutableTouch(view: preview, location: verticalStart))
        vertical.travel = CGPoint(x: 2, y: -20)
        #expect(preview.gestureRecognizerShouldBegin(vertical))
        preview.handleMarkingPan(vertical)
        vertical.sampleState = .changed
        vertical.locationPoint = CGPoint(x: 195, y: 240)
        vertical.travel = CGPoint(x: 2, y: -140)
        preview.handleMarkingPan(vertical)
        vertical.sampleState = .ended
        preview.handleMarkingPan(vertical)
        #expect(commits.count == 1)
        #expect(commits.first != .unrated)
        #expect(steps == 0)

        // Horizontal single-finger start switches photos on release instead of panning the photo.
        let horizontalStart = CGPoint(x: 300, y: 325)
        let horizontal = DetailTestPan()
        horizontal.locationPoint = horizontalStart
        _ = preview.gestureRecognizer(
            pan, shouldReceive: DetailMutableTouch(view: preview, location: horizontalStart))
        horizontal.travel = CGPoint(x: -20, y: 2)
        try #require(preview.gestureRecognizerShouldBegin(horizontal))
        preview.handleMarkingPan(horizontal)
        horizontal.sampleState = .changed
        horizontal.travel = CGPoint(x: -200, y: 4)
        horizontal.locationPoint = CGPoint(x: 100, y: 325)
        preview.handleMarkingPan(horizontal)
        horizontal.sampleState = .ended
        preview.handleMarkingPan(horizontal)
        #expect(steps == 1)
        #expect(commits.count == 1)
    }

    @Test func programmaticZoomDefersDuringScrollAndLayoutPassesAndCoalescesToLatestTarget()
        async throws
    {
        let preview = DetailZoomContainerView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        let pixels = CGContext(
            data: nil, width: 3000, height: 2000, bitsPerComponent: 8, bytesPerRow: 3000 * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ).flatMap { $0.makeImage() }
        preview.setImage(pixels, fullResolutionPixels: CGSize(width: 3000, height: 2000))
        preview.setNeedsLayout()
        preview.layoutIfNeeded()
        let scroll = try #require(preview.subviews.first as? UIScrollView)

        // 1. Triggering programmatic zooms during an active scrollViewDidZoom callback must not
        // call setZoomScale synchronously inside the callback, and must coalesce to the newest target.
        var queuedDuringCallback = false
        preview.onZoomChange = { _ in
            guard !queuedDuringCallback else { return }
            queuedDuringCallback = true
            preview.apply(
                DetailZoomCommand(id: 1, kind: .scale(2.0, anchor: UnitPoint(x: 0.2, y: 0.2))))
            preview.apply(
                DetailZoomCommand(id: 2, kind: .scale(3.0, anchor: UnitPoint(x: 0.72, y: 0.64))))
        }
        preview.scrollViewDidZoom(scroll)
        #expect(queuedDuringCallback)
        #expect(!preview.isZoomed)
        #expect(scroll.zoomScale == 1)

        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(abs(scroll.zoomScale - 3.0) < 0.001)
        let afterCallback = try #require(preview.zoomSnapshot)
        #expect(abs(afterCallback.anchor.x - 0.72) < 0.02)
        #expect(abs(afterCallback.anchor.y - 0.64) < 0.02)

        // 2. Resizing bounds while zoomed defers the #272 retarget off layoutSubviews, and a newer
        // command before the runloop tick supersedes the deferred layout retarget with its own anchor.
        preview.frame = CGRect(x: 0, y: 0, width: 550, height: 480)
        preview.setNeedsLayout()
        preview.layoutIfNeeded()
        // Bounds resized synchronously without re-entering setZoomScale inside layoutSubviews;
        // explicit command issued before flush supersedes the pending layout retarget.
        preview.apply(
            DetailZoomCommand(id: 3, kind: .scale(2.4, anchor: UnitPoint(x: 0.30, y: 0.35))))
        #expect(abs(scroll.zoomScale - 3.0) < 0.001)

        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(abs(scroll.zoomScale - 2.4) < 0.001)
        let afterResize = try #require(preview.zoomSnapshot)
        #expect(abs(afterResize.anchor.x - 0.30) < 0.02)
        #expect(abs(afterResize.anchor.y - 0.35) < 0.02)

        // 3. Pending layout (bounds != laidOutSize) defers and coalesces multiple commands cleanly.
        preview.frame = CGRect(x: 0, y: 0, width: 420, height: 640)
        preview.apply(
            DetailZoomCommand(id: 4, kind: .scale(1.9, anchor: UnitPoint(x: 0.25, y: 0.25))))
        preview.apply(DetailZoomCommand(id: 5, kind: .fit))
        #expect(abs(scroll.zoomScale - 2.4) < 0.001)

        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        #expect(!preview.isZoomed)
        #expect(scroll.zoomScale == 1)
    }

    private func testPixels(gray: CGFloat) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(gray: gray, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        return try #require(context.makeImage())
    }

    @Test func timelineNavigationAvailabilitySupportsNonRepresentativePhoto() throws {
        let browsing = BrowsingModel(library: TestLibrary.sample())
        browsing.openFolder()
        let timeline = DetailTimeline(
            photos: browsing.photos, groups: browsing.groups, groupsEnabled: true)
        let group = try #require(
            timeline.slots.compactMap { slot -> ActiveBrowsingGroup? in
                if case .group(let active) = slot { return active }
                return nil
            }.last)
        let nonRepresentative = try #require(
            group.visibleMembers.first { $0.id != group.representative.id })
        let detail = DetailMarkingView(
            browsing: browsing, photo: nonRepresentative,
            settings: AppSettings(),
            images: browsing.detailImages,
            timeline: timeline, expandedGroup: nil,
            order: timeline.stagePhotos,
            actions: DetailMarkingActions(
                apply: { _, _ in },
                marked: { _, _, _ in },
                step: { _ in },
                markingSwipeBegan: {}))
        let availability = detail.navigationAvailability
        #expect(availability.previous)
        #expect(availability.next)
    }

    @Test func fastNavigationFlickUsesTouchStartDistanceWhenPostRecognitionTranslationIsSmall()
        throws
    {
        let preview = DetailZoomContainerView(
            frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        preview.hasPrevious = true
        preview.hasNext = true
        var steps: [Int] = []
        preview.onStep = { steps.append($0) }

        // Real UIKit fast flicks eat pre-recognition displacement before `.began` (leaving tiny
        // `translation.x`) and report `numberOfTouches == 0` on `.ended`.
        let start = CGPoint(x: 240, y: 350)
        let markingPan = try #require(
            preview.gestureRecognizers?.compactMap { $0 as? DetailSingleFingerPanGestureRecognizer }
                .first)
        let pan = DetailTrackedTouchPan()
        _ = preview.gestureRecognizer(
            markingPan, shouldReceive: DetailMutableTouch(view: preview, location: start))
        pan.trackedNumberOfTouches = 1
        pan.travel = CGPoint(x: -5, y: 0)
        pan.velocityPoint = CGPoint(x: -750, y: 0)
        pan.locationPoint = CGPoint(x: 230, y: 350)
        try #require(preview.gestureRecognizerShouldBegin(pan))
        preview.handleMarkingPan(pan)

        pan.sampleState = .ended
        pan.trackedNumberOfTouches = 0
        pan.travel = CGPoint(x: -6, y: 0)
        pan.locationPoint = CGPoint(x: 222, y: 350)
        preview.handleMarkingPan(pan)

        #expect(steps == [1])
    }

    @Test func detailHeaderFileNamePartsSplitsExtensionWithoutBreakingEdgeCases() {
        let standard = DetailHeaderFileNameParts("MMQ02680.ARW")
        #expect(standard.stem == "MMQ02680")
        #expect(standard.extensionSuffix == ".ARW")

        let dottedStem = DetailHeaderFileNameParts("2026-11-20.Kyoto.Autumn.Session_042.CR3")
        #expect(dottedStem.stem == "2026-11-20.Kyoto.Autumn.Session_042")
        #expect(dottedStem.extensionSuffix == ".CR3")

        let heif = DetailHeaderFileNameParts("DSC00123.HIF")
        #expect(heif.stem == "DSC00123")
        #expect(heif.extensionSuffix == ".HIF")

        let noExtension = DetailHeaderFileNameParts("UntitledShot")
        #expect(noExtension.stem == "UntitledShot")
        #expect(noExtension.extensionSuffix == "")

        let hiddenFile = DetailHeaderFileNameParts(".hidden")
        #expect(hiddenFile.stem == ".hidden")
        #expect(hiddenFile.extensionSuffix == "")

        let trailingDot = DetailHeaderFileNameParts("photo.")
        #expect(trailingDot.stem == "photo.")
        #expect(trailingDot.extensionSuffix == "")
    }

    private func findFocusControl(in view: UIView) -> DetailFocusRegionControl? {
        if let control = view as? DetailFocusRegionControl { return control }
        for child in view.subviews {
            if let control = findFocusControl(in: child) { return control }
        }
        return nil
    }
}

extension HostedPresentationTests {

    @Test func steppingWithinAGroupPreservesZoomAndLeavingReturnsToFit() async throws {
        let browsing = BrowsingModel(library: TestLibrary.sample())
        browsing.openFolder()
        try await waitFor { !browsing.isFolderOpening }
        let group = try #require(browsing.groups.first { $0.members.count >= 2 })
        let outside = try #require(browsing.photos.first { !group.members.contains($0.id) })
        let source = ObservedDetailImages()
        browsing.openGroup(group.id, on: group.members[0])
        try await withWindow { window in
            window.rootViewController = UIHostingController(
                rootView: DetailScreen(browsing: browsing, images: source)
                    .environment(SettingsStore.sample))
            window.makeKeyAndVisible()
            try await waitFor {
                guard let expected = source.deliveredImages[group.members[0]] else { return false }
                return self.firstSubview(DetailZoomContainerView.self, in: window)?.displayedImage
                    === expected
            }
            let preview = try #require(firstSubview(DetailZoomContainerView.self, in: window))
            preview.onDoubleTap?(.center)
            try await waitFor { preview.isZoomed }
            browsing.selectGroupPhoto(group.members[1])
            try await waitFor {
                guard let expected = source.deliveredImages[group.members[1]] else { return false }
                return preview.displayedImage === expected
            }
            #expect(preview.isZoomed)
            browsing.openPhoto(outside.id)
            try await waitFor {
                guard let expected = source.deliveredImages[outside.id] else { return false }
                return !preview.isZoomed && preview.displayedImage === expected
            }
        }
    }

    @Test func uncachedPhotoShowsItsGridThumbnailWhileDetailIsPending() async throws {
        try await withWindow { window in
            let sample = TestLibrary.sample()
            let first = sample.photos[2]
            let next = sample.photos[3]
            let coldThumbnails = ColdSwitchThumbnailSource(inner: sample.thumbnails)
            coldThumbnails.coldMissPhotos.insert(next.id)
            let library = ColdDetailSwitchLibrary(base: sample, thumbnails: coldThumbnails)
            let browsing = BrowsingModel(library: library)
            browsing.openFolder()
            let source = ObservedDetailImages(heldPhoto: next.id)
            defer {
                source.placeholderGate.continuation.finish()
                source.imageGate.continuation.finish()
            }
            browsing.openPhoto(first.id)
            window.rootViewController = UIHostingController(
                rootView: DetailScreen(browsing: browsing, images: source)
                    .environment(SettingsStore.sample))
            window.makeKeyAndVisible()
            try await waitFor {
                guard let expectedScreen = source.deliveredImages[first.id] else { return false }
                return self.firstSubview(DetailZoomContainerView.self, in: window)?.displayedImage
                    === expectedScreen
            }
            let preview = try #require(firstSubview(DetailZoomContainerView.self, in: window))
            let firstImage = try #require(preview.displayedImage)
            var showedBlankImage = false
            preview.onDisplayedImageChange = { image in
                if image == nil { showedBlankImage = true }
            }
            defer { preview.onDisplayedImageChange = nil }
            browsing.openPhoto(next.id)
            try await waitFor { source.requestedPlaceholder }
            #expect(preview.displayedImage === firstImage)
            source.placeholderGate.continuation.finish()
            try await waitFor { source.requestedImage }
            let thumbnail = try #require(coldThumbnails.deliveredByPhoto[next.id])
            try await waitFor { preview.displayedImage === thumbnail }
            #expect(!showedBlankImage)
            #expect(!(preview.accessibilityValue ?? "").localizedCaseInsensitiveContains("loading"))
            @MainActor func hasLoadingCue(_ view: UIView) -> Bool {
                if view is UIActivityIndicatorView { return true }
                if (view.accessibilityValue ?? "").localizedCaseInsensitiveContains("loading") {
                    return true
                }
                if let text = (view as? UILabel)?.text,
                    text.localizedCaseInsensitiveContains("loading")
                {
                    return true
                }
                return view.subviews.contains(where: hasLoadingCue)
            }
            #expect(!hasLoadingCue(window))
        }
    }

}

@MainActor
private final class ObservedDetailImages: DetailImageSource {
    let placeholderGate = AsyncStream<Void>.makeStream()
    let imageGate = AsyncStream<Void>.makeStream()
    private(set) var requestedPlaceholder = false
    private(set) var requestedImage = false
    private(set) var deliveredImages: [PhotoIdentity: CGImage] = [:]
    private let sample = SampleDetailImages()
    private let heldPhoto: PhotoIdentity?

    init(heldPhoto: PhotoIdentity? = nil) { self.heldPhoto = heldPhoto }

    func placeholder(for photo: PhotoIdentity, gridThumbnails: any GridThumbnailSource) async
        -> CGImage?
    {
        if photo == heldPhoto {
            requestedPlaceholder = true
            for await _ in placeholderGate.stream {}
        }
        guard
            case .image(let pixels) = await gridThumbnails.thumbnail(for: photo, priority: .visible)
        else { return nil }
        return pixels
    }

    func image(for photo: PhotoIdentity, request: DetailPixelRequest) async -> DetailImageOutcome {
        if photo == heldPhoto {
            requestedImage = true
            for await _ in imageGate.stream {}
        }
        let outcome = await sample.image(for: photo, request: request)
        if request.need != .preview, case .image(let image) = outcome {
            deliveredImages[photo] = image.image
        }
        return outcome
    }
}

@MainActor
private final class RefusedPlaceholderThumbnails: GridThumbnailSource {
    private(set) var requests = 0
    func thumbnail(for photo: PhotoIdentity, priority: GridThumbnailPriority) async
        -> GridThumbnailOutcome
    {
        requests += 1
        return .deferred
    }
    func companions(for photo: PhotoIdentity) -> GridCompanions { GridCompanions() }
}

@MainActor
private final class DetailTestPan: UIPanGestureRecognizer {
    var travel: CGPoint = .zero
    var locationPoint: CGPoint?
    var sampleState: UIGestureRecognizer.State = .began

    override var state: UIGestureRecognizer.State {
        get { sampleState }
        set { sampleState = newValue }
    }

    override func translation(in view: UIView?) -> CGPoint { travel }
    override func location(in view: UIView?) -> CGPoint {
        locationPoint ?? super.location(in: view)
    }
    override func velocity(in view: UIView?) -> CGPoint { .zero }
}

@MainActor
private final class DetailTrackedTouchPan: UIPanGestureRecognizer {
    var trackedNumberOfTouches = 0
    var travel: CGPoint = .zero
    var velocityPoint: CGPoint = .zero
    var locationPoint: CGPoint?
    var sampleState: UIGestureRecognizer.State = .began

    override var state: UIGestureRecognizer.State {
        get { sampleState }
        set { sampleState = newValue }
    }

    override var numberOfTouches: Int { trackedNumberOfTouches }
    override func translation(in view: UIView?) -> CGPoint { travel }
    override func location(in view: UIView?) -> CGPoint {
        locationPoint ?? super.location(in: view)
    }
    override func velocity(in view: UIView?) -> CGPoint { velocityPoint }
}

@MainActor
private final class DetailMutableTouch: UITouch {
    private weak var targetView: UIView?
    var locationPoint: CGPoint

    init(view: UIView, location: CGPoint) {
        self.targetView = view
        self.locationPoint = location
        super.init()
    }

    override var view: UIView? { targetView }

    override func location(in view: UIView?) -> CGPoint {
        guard let targetView, let view, view !== targetView else { return locationPoint }
        return targetView.convert(locationPoint, to: view)
    }
}

@MainActor
private final class ColdSwitchThumbnailSource: GridThumbnailSource {
    private let inner: any GridThumbnailSource
    var coldMissPhotos: Set<PhotoIdentity> = []
    private(set) var deliveredByPhoto: [PhotoIdentity: CGImage] = [:]

    init(inner: any GridThumbnailSource = SampleGridThumbnails()) {
        self.inner = inner
    }

    func cachedThumbnail(for photo: PhotoIdentity) -> GridThumbnailOutcome? {
        if coldMissPhotos.contains(photo) {
            return nil
        }
        return inner.cachedThumbnail(for: photo)
    }

    func thumbnail(for photo: PhotoIdentity, priority: GridThumbnailPriority) async
        -> GridThumbnailOutcome
    {
        let outcome = await inner.thumbnail(for: photo, priority: priority)
        if case .image(let pixels) = outcome {
            deliveredByPhoto[photo] = pixels
        }
        return outcome
    }

    func companions(for photo: PhotoIdentity) -> GridCompanions {
        inner.companions(for: photo)
    }
}

@MainActor
private final class ColdDetailSwitchLibrary: FolderLibrary {
    let folder: FolderIdentity
    let photos: [GridPhoto]
    let groups: [BrowsingGroup]
    let thumbnails: any GridThumbnailSource
    let detailImages: any DetailImageSource
    let updates: AsyncStream<FolderLibraryUpdate>

    init(base: TestLibrary, thumbnails: any GridThumbnailSource) {
        self.folder = base.folder
        self.photos = base.photos
        self.groups = base.groups
        self.thumbnails = thumbnails
        self.detailImages = base.detailImages
        self.updates = base.updates
    }

}
