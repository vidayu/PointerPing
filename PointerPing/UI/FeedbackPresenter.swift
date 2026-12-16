import AppKit

// Keep each highlight window on its own display, but show only the latest feedback.
@MainActor
final class FeedbackPresenter {
    private let displayID: @MainActor (CGPoint) -> CGDirectDisplayID?
    private let makePanel: @MainActor (CGPoint?) -> FeedbackPanel
    private var panels: [CGDirectDisplayID: FeedbackPanel] = [:]
    private var active: FeedbackPanel?

    init(displayID: @escaping @MainActor (CGPoint) -> CGDirectDisplayID? = FeedbackPresenter.displayID(at:),
         makePanel: @escaping @MainActor (CGPoint?) -> FeedbackPanel = { FeedbackPanel(center: $0) }) {
        self.displayID = displayID
        self.makePanel = makePanel
    }

    private static func displayID(at point: CGPoint) -> CGDirectDisplayID? {
        // Use the actual AppKit landing point, even when locating during a layout refresh.
        let matches = NSScreen.screens.filter { NSMouseInRect(point, $0.frame, false) }
        guard matches.count == 1,
              let number = matches.first?.deviceDescription[.init("NSScreenNumber")] as? NSNumber
        else { return nil }
        return number.uint32Value
    }

    func present(_ feedback: PointerFeedback, pointer: CGPoint? = nil, directions: [DirectionHint] = []) {
        let center: CGPoint?
        switch feedback {
        case .none:
            active?.dismiss()
            active = nil
            return
        case .highlight(let point, _, _):
            center = point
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
        panel.present(feedback, pointer: pointer, directions: directions)
    }

    func reset() {
        present(.none)
        panels.removeAll()
    }
}
