import AppKit
import Carbon.HIToolbox
import SwiftUI

// A local monitor sees key equivalents before the settings window's menus do.
// Global combinations already registered by this app arrive through Carbon instead.
struct ShortcutCapture: NSViewRepresentable {
    @ObservedObject var state: PointerModel

    func makeNSView(context: Context) -> CaptureView { CaptureView() }

    func updateNSView(_ view: CaptureView, context: Context) {
        view.observe(state.recording == nil ? nil : state)
    }

    static func dismantleNSView(_ view: CaptureView, coordinator: ()) {
        view.observe(nil)
    }

    final class CaptureView: NSView {
        private var monitor: Any?
        private weak var state: PointerModel?

        func observe(_ model: PointerModel?) {
            state = model
            if model == nil {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            } else if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let window = self?.window, window.isKeyWindow, window === event.window,
                          let state = self?.state, state.recording != nil else { return event }
                    if !event.isARepeat { state.captureKey(event.keyCode, flags: event.modifierFlags) }
                    return nil
                }
            }
        }
    }
}

extension PointerModel {
    func captureKey(_ keyCode: UInt16, flags: NSEvent.ModifierFlags) {
        if keyCode == kVK_Escape {
            cancelRecording()
        } else {
            capture(KeyCombo(keyCode: keyCode, flags: flags))
        }
    }
}
