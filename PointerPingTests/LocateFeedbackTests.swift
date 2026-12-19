import AppKit
import XCTest

// Run the real layers with an explicit clock. Keep cancelled callbacks so a test
// can deliver them out of order, just as a busy main thread might.
@MainActor
private final class LocateHarness {
    typealias Instant = ContinuousClock.Instant
    var time = Instant.now
    var events: [(time: Instant, fire: @MainActor () -> Void)] = []
    var panels: [OffscreenPanel] = []
    let point = CGPoint(x: 2520, y: 180)
    lazy var presenter = FeedbackPresenter(displayID: { $0.x < 0 ? 1 : 2 }, makePanel: { [unowned self] center in
        let panel = OffscreenPanel(center: center)
        panels.append(panel)
        return panel
    }, now: { [unowned self] in time }, schedule: { [unowned self] instant, fire in
        events.append((instant, fire))
        return Task {}
    })

    func press(_ preferences: HighlightPreferences = .init()) throws {
        let hint = try XCTUnwrap(DirectionHint(direction: .right,
                                               visibleFrame: CGRect(x: 0, y: 0, width: 1400, height: 900),
                                               target: point))
        presenter.present(.highlight(center: point, preferences: preferences),
                          directions: [hint], locatePressedAt: time)
    }

    func fireNextDeadline() throws {
        let event = try XCTUnwrap(events.last)
        time = event.time
        event.fire()
    }
}

final class LocateFeedbackTests: XCTestCase {
    private let suite = "PointerPingTests.\(UUID().uuidString)"

    override func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    @MainActor
    func testShortcutReadsOnceAndCannotDismissAReplacementOrARecording() async throws {
        let backend = FakeHotKeyBackend()
        let model = PointerModel(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)),
                                 hotKeys: GlobalHotKeys(backend: backend))
        let harness = LocateHarness()
        let presenter = harness.presenter
        var reads = 0
        var releases = 0
        var point = harness.point
        model.start { [unowned model] action, source in
            let result = model.perform(action, from: source, read: {
                reads += 1
                return point
            }, move: { _ in XCTFail("Locate must not move the pointer"); return false })
            if let center = result.point {
                presenter.present(.highlight(center: center, preferences: model.highlights),
                                  locatePressedAt: source.showsDirections(for: action) ? harness.time : nil)
            } else {
                presenter.present(.notice(action.message(for: result)))
            }
        } onLocateRelease: {
            releases += 1
            presenter.releaseLocate()
        } onLocateCancel: {
            presenter.cancelLocate()
        }
        defer { model.stop(); presenter.reset() }
        let id = try XCTUnwrap(backend.active[try XCTUnwrap(model.shortcutCombo(for: .locate))])
        backend.receive?(id, true)
        let panel = try XCTUnwrap(harness.panels.first)
        XCTAssertEqual(panel.frame.midX, point.x)
        point.x += 100
        backend.receive?(id, true)
        try harness.fireNextDeadline()
        XCTAssertEqual(panel.frame.midX, harness.point.x)
        XCTAssertEqual(reads, 1)
        model.trigger(.locate)
        backend.receive?(id, false)
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(releases, 0)
        XCTAssertNotNil(panel.activePulse)
        XCTAssertEqual(panel.frame.midX, point.x)
        XCTAssertFalse(model.hasReturnPoint)
        backend.receive?(id, true)
        model.record(.jump(1))
        XCTAssertFalse(panel.isLocating)
        backend.receive?(id, false)
        backend.receive?(id, true)
        XCTAssertNil(model.recording)
        XCTAssertNotNil(model.shortcutError)
        backend.receive?(id, false)
        XCTAssertEqual(reads, 3)
        XCTAssertEqual(releases, 0)
        backend.receive?(id, true)
        let back = try XCTUnwrap(backend.active[try XCTUnwrap(model.shortcutCombo(for: .goBack))])
        backend.receive?(back, true)
        backend.receive?(id, false)
        backend.receive?(back, false)
        XCTAssertEqual(releases, 0)
        XCTAssertFalse(panel.isLocating)
        backend.receive?(id, true)
        backend.receive?(id, false)
        XCTAssertEqual(reads, 5)
        XCTAssertEqual(releases, 1)
    }

    @MainActor
    func testLostReleaseTimeoutPauseWakeAndFailedRebind() async throws {
        let backend = FakeHotKeyBackend()
        let model = PointerModel(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)),
                                 hotKeys: GlobalHotKeys(backend: backend))
        let harness = LocateHarness()
        let presenter = harness.presenter
        var presses = 0
        model.start { _, _ in
            presses += 1
            presenter.present(.highlight(center: harness.point, preferences: .init()), locatePressedAt: harness.time)
        } onLocateRelease: {
            presenter.releaseLocate()
        } onLocateCancel: {
            presenter.cancelLocate()
        }
        defer { model.stop(); presenter.reset() }
        let combo = try XCTUnwrap(model.shortcutCombo(for: .locate))
        let old = try XCTUnwrap(backend.active[combo])
        backend.receive?(old, true)
        try harness.fireNextDeadline()
        try harness.fireNextDeadline()
        let panel = try XCTUnwrap(harness.panels.first)
        XCTAssertFalse(panel.isLocating)
        backend.receive?(old, true)
        XCTAssertEqual(presses, 1)
        backend.receive?(old, false)
        backend.receive?(old, true)
        XCTAssertEqual(presses, 2)
        try harness.fireNextDeadline()
        try harness.fireNextDeadline()
        model.togglePause()
        model.togglePause()
        let current = try XCTUnwrap(backend.active[combo])
        XCTAssertNotEqual(old, current)
        backend.receive?(current, true)
        backend.receive?(old, false)
        XCTAssertTrue(panel.isLocating)
        model.resetInput()
        XCTAssertFalse(panel.isLocating)
        backend.receive?(current, true)
        XCTAssertEqual(presses, 4)
        model.record(.locate)
        backend.unavailable.insert(.legacyLocate)
        model.capture(.legacyLocate)
        XCTAssertNotNil(model.shortcutError)
        backend.receive?(current, true)
        XCTAssertFalse(panel.isLocating)
        backend.receive?(current, false)
        backend.receive?(current, true)
        XCTAssertEqual(presses, 5)
        model.togglePause()
        XCTAssertFalse(panel.isLocating)
        XCTAssertTrue(backend.active.isEmpty)
    }

    @MainActor
    func testReleaseBeforeAtAndAfterThresholdUsesElapsedTimeEvenIfCallbackIsLate() async throws {
        for milliseconds in [299, 300, 301, 2000] {
            let harness = LocateHarness()
            let start = harness.time
            try harness.press()
            let window = try XCTUnwrap(harness.panels.first)
            let pulse = try XCTUnwrap(window.activePulse)
            let originalArrow = try XCTUnwrap(window.directionPanels.first)
            let threshold = try XCTUnwrap(harness.events.first)
            XCTAssertEqual(threshold.time, start + .milliseconds(300))
            harness.time += .milliseconds(milliseconds)
            harness.presenter.releaseLocate()
            let dismissal = try XCTUnwrap(harness.events.last)
            if milliseconds == 299 {
                XCTAssertEqual(dismissal.time, start + .seconds(1))
                XCTAssertEqual(pulse.opacity, 0)
                XCTAssertNil(window.contentView?.layer?.animation(forKey: "release"))
            } else {
                XCTAssertEqual(dismissal.time, harness.time + .milliseconds(100))
                XCTAssertEqual(window.contentView?.layer?.animation(forKey: "release")?.duration, 0.1)
            }
            XCTAssertTrue(originalArrow === window.directionPanels.first)
            threshold.fire()
            harness.presenter.releaseLocate()
            XCTAssertEqual(harness.events.count, 2)
            XCTAssertTrue(window.isLocating)
            try harness.fireNextDeadline()
            XCTAssertFalse(window.isLocating)
            XCTAssertNil(window.contentView?.layer?.animation(forKey: "release"))
            XCTAssertEqual(pulse.opacity, 0)
            XCTAssertTrue(window.directionPanels.isEmpty)
        }
    }

    @MainActor
    func testEachStyleAndPaceHoldAtTheSameHotspotAndReleaseAsAGroup() async throws {
        let harness = LocateHarness()
        for style in HighlightStyle.allCases {
            for pace in HighlightPace.allCases {
                let start = harness.time
                try harness.press(.init(duration: pace.rawValue, style: style))
                let window = try XCTUnwrap(harness.panels.first)
                let pulse = try XCTUnwrap(window.activePulse)
                let arrow = try XCTUnwrap(window.directionPanels.first)
                let group = try XCTUnwrap(arrow.contentView?.layer?.sublayers?.first)
                let frame = window.frame
                try harness.fireNextDeadline()
                XCTAssertEqual(harness.events.last?.time, start + .seconds(10))
                harness.time = start + .seconds(2)
                XCTAssertEqual(pulse.opacity, 1)
                XCTAssertNil(pulse.animation(forKey: "ping"))
                XCTAssertTrue(arrow === window.directionPanels.first)
                XCTAssertEqual(group.opacity, 1)
                XCTAssertEqual(window.frame, frame)
                harness.presenter.releaseLocate()
                XCTAssertEqual(harness.events.last?.time, harness.time + .milliseconds(100))
                XCTAssertEqual(group.animation(forKey: "direction")?.duration, 0.1)
                XCTAssertEqual(window.contentView?.layer?.animation(forKey: "release")?.duration, 0.1)
                try harness.fireNextDeadline()
                XCTAssertFalse(window.isLocating)
                XCTAssertTrue(window.directionPanels.isEmpty)
                XCTAssertTrue(pulse.animationKeys()?.isEmpty ?? true)
                XCTAssertEqual(pulse.opacity, 0)
                XCTAssertEqual(group.opacity, 0)
                XCTAssertTrue(group.animationKeys()?.isEmpty ?? true)
            }
        }
        XCTAssertEqual(harness.panels.count, 1)
    }

    @MainActor
    func testSafetyLimitClipsTheFadeAndAlsoCoversMissingReleaseOrLateThreshold() async throws {
        for elapsed in [9990, 10000, 10400] {
            let harness = LocateHarness()
            let start = harness.time
            try harness.press()
            let panel = try XCTUnwrap(harness.panels.first)
            if elapsed < 10400 { try harness.fireNextDeadline() }
            harness.time = start + .milliseconds(elapsed)
            if elapsed == 9990 {
                harness.presenter.releaseLocate()
                XCTAssertEqual(harness.events.last?.time, start + .seconds(10))
                XCTAssertEqual(panel.contentView?.layer?.animation(forKey: "release")?.duration, 0.01)
                try harness.fireNextDeadline()
            } else {
                try XCTUnwrap(harness.events.last).fire()
            }
            XCTAssertFalse(panel.isLocating)
            XCTAssertTrue(panel.directionPanels.isEmpty)
            harness.presenter.releaseLocate()
            XCTAssertEqual(panel.dismissals, 1)
        }
    }

    @MainActor
    func testMixedRoundTripsIgnoreRetiredCallbacksAndOldReleases() async throws {
        let harness = LocateHarness()
        for index in 0..<100 {
            try harness.press()
            try harness.fireNextDeadline()
            let old = try XCTUnwrap(harness.events.last)
            let locate = try XCTUnwrap(harness.panels.first)
            if index.isMultiple(of: 2) {
                harness.presenter.releaseLocate()
                let fade = try XCTUnwrap(harness.events.last)
                try harness.press()
                fade.fire()
                XCTAssertNil(locate.contentView?.layer?.animation(forKey: "release"))
                XCTAssertEqual(locate.directionPanels.count, 1)
            }
            let landing = CGPoint(x: -500, y: index)
            harness.presenter.present(.highlight(center: landing, preferences: .init(), intent: .landing))
            old.fire()
            harness.presenter.releaseLocate()
            XCTAssertFalse(locate.isLocating)
            XCTAssertTrue(locate.directionPanels.isEmpty)
            XCTAssertNotNil(harness.panels.last?.activePulse)
        }
        XCTAssertEqual(harness.panels.count, 2)
        harness.presenter.reset()
    }

    @MainActor
    func testSilentActionNoticeAndLayoutResetRetirePendingFeedback() async throws {
        let harness = LocateHarness()
        for next: PointerFeedback in [.none, .notice("原屏未连接")] {
            try harness.press()
            let panel = try XCTUnwrap(harness.panels.first)
            let old = try XCTUnwrap(harness.events.last)
            harness.presenter.present(next, locatePressedAt: harness.time)
            harness.presenter.releaseLocate()
            old.fire()
            XCTAssertFalse(panel.isLocating)
            XCTAssertTrue(panel.directionPanels.isEmpty)
            XCTAssertEqual(harness.events.last?.time, old.time)
            if case .notice = next, !NSScreen.screens.isEmpty {
                XCTAssertTrue(harness.panels.last?.contentView?.subviews.contains(where: { !$0.isHidden }) == true)
            }
        }
        try harness.press()
        try harness.fireNextDeadline()
        let limit = try XCTUnwrap(harness.events.last)
        let original = try XCTUnwrap(harness.panels.first)
        harness.presenter.reset()
        try harness.press()
        limit.fire()
        XCTAssertFalse(original.isLocating)
        XCTAssertFalse(original === harness.panels.last)
        XCTAssertTrue(harness.panels.last?.isLocating == true)
        harness.presenter.reset()
    }
}
