import AppKit

// Keep each highlight window on its own display, but show only the latest feedback.
@MainActor
final class FeedbackPresenter {
    typealias Instant = ContinuousClock.Instant
    typealias Schedule = @MainActor (Instant, @escaping @MainActor () -> Void) -> Task<Void, Never>

    private struct Locate {
        let start: Instant
        let tapDuration: Duration
        var limit: Instant { start + LocateTiming.limit }
    }

    private let now: @MainActor () -> Instant
    private let schedule: Schedule
    private var press: Locate?
    private var sequence = FeedbackSequence()
    private var deadline: Task<Void, Never>?
    private let displayID: @MainActor (CGPoint) -> CGDirectDisplayID?
    private let makePanel: @MainActor (CGPoint?) -> FeedbackPanel
    private var panels: [CGDirectDisplayID: FeedbackPanel] = [:]
    private var active: FeedbackPanel?

    init(displayID: @escaping @MainActor (CGPoint) -> CGDirectDisplayID? = FeedbackPresenter.displayID(at:),
         makePanel: @escaping @MainActor (CGPoint?) -> FeedbackPanel = { FeedbackPanel(center: $0) },
         now: @escaping @MainActor () -> Instant = { .now },
         schedule: @escaping Schedule = FeedbackPresenter.scheduleDeadline) {
        self.displayID = displayID
        self.makePanel = makePanel
        self.now = now
        self.schedule = schedule
    }

    private static func scheduleDeadline(_ time: Instant, fire: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task {
            do { try await Task.sleep(until: time, clock: .continuous) } catch { return }
            fire()
        }
    }

    private static func displayID(at point: CGPoint) -> CGDirectDisplayID? {
        // Use the actual AppKit landing point, even when locating during a layout refresh.
        let matches = NSScreen.screens.filter { NSMouseInRect(point, $0.frame, false) }
        guard matches.count == 1,
              let number = matches.first?.deviceDescription[.init("NSScreenNumber")] as? NSNumber
        else { return nil }
        return number.uint32Value
    }

    func present(_ feedback: PointerFeedback, pointer: CGPoint? = nil, directions: [DirectionHint] = [],
                 locatePressedAt: Instant? = nil) {
        invalidateDeadline()
        press = nil
        let center: CGPoint?
        switch feedback {
        case .none:
            active?.dismiss()
            active = nil
            return
        case .highlight(let point, let preferences, let intent):
            center = point
            if intent == .locate, let start = locatePressedAt {
                press = Locate(start: start, tapDuration: .seconds(preferences.timing(for: intent).duration))
            }
        case .notice:
            center = nil
        }

        // Notices and points without an unambiguous owner never move a display's window.
        let key = center.flatMap { displayID($0) } ?? kCGNullDirectDisplay
        let panel = panels[key] ?? makePanel(center)
        if active !== panel {
            active?.dismiss()
            active = panel
        }
        panels[key] = panel
        panel.present(feedback, pointer: pointer, directions: directions, pendingHold: press != nil)
        if let press {
            setDeadline(press.start + LocateTiming.holdThreshold) { $0.beginHold() }
        }
    }

    private func beginHold() {
        guard let press else { return }
        let current = now()
        guard current < press.limit else { return cancelLocate() }
        active?.hold(elapsed: (current - press.start) / .seconds(1))
        setDeadline(press.limit) { $0.cancelLocate() }
    }

    func releaseLocate() {
        guard let press else { return }
        self.press = nil
        let current = now()
        let elapsed = current - press.start
        guard current < press.limit else { return cancelLocate() }
        // The release may be processed before an already due threshold callback.
        // Classify it by time, and never flash a held pose just to fade it out.
        let end: Instant
        if elapsed < LocateTiming.holdThreshold {
            active?.finishTap(elapsed: elapsed / .seconds(1))
            end = press.start + press.tapDuration
        } else {
            end = min(current + LocateTiming.releaseFade, press.limit)
            active?.fadeOut(duration: (end - current) / .seconds(1))
        }
        setDeadline(end) { $0.cancelLocate() }
    }

    func cancelLocate() {
        if active?.isLocating == true { present(.none) }
    }

    // One deadline for the whole group. A queued callback cannot act on a newer
    // phase, even when both presentations reuse the same window or display ID.
    private func setDeadline(_ time: Instant, perform: @escaping @MainActor (FeedbackPresenter) -> Void) {
        let token = invalidateDeadline()
        deadline = schedule(time) { [weak self] in
            guard let self, sequence.isCurrent(token) else { return }
            perform(self)
        }
    }

    @discardableResult
    private func invalidateDeadline() -> UInt64 {
        let token = sequence.advance()
        deadline?.cancel()
        deadline = nil
        return token
    }

    func reset() {
        present(.none)
        panels.removeAll()
    }
}
