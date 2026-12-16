import AppKit
import ColorSync

@MainActor
struct SystemDisplays {
    let screens: [DisplaySnapshot]
    let primaryHeight: CGFloat

    // Never save a partial inventory if the two frameworks are mid-reconfiguration.
    static func read() -> Self? {
        let current = NSScreen.screens
        guard let primary = current.first, primary.frame.origin == .zero,
              primary.frame.height > 0 else { return nil }

        var screens: [DisplaySnapshot] = []
        for screen in current {
            guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber
            else { return nil }
            let id = number.uint32Value
            guard id != kCGNullDirectDisplay, CGDisplayIsActive(id) != 0,
                  !screens.contains(where: { $0.id == id }) else { return nil }

            let bounds = CGDisplayBounds(id)
            let frame = screen.frame
            guard !bounds.isEmpty, frame.size == bounds.size, frame.minX == bounds.minX,
                  primary.frame.height - frame.maxY == bounds.minY else { return nil }
            screens.append(DisplaySnapshot(
                id: id, uuid: identity(for: id), name: screen.localizedName,
                bounds: bounds, scale: screen.backingScaleFactor, isBuiltIn: CGDisplayIsBuiltin(id) != 0
            ))
        }
        return Self(screens: screens, primaryHeight: primary.frame.height)
    }

    private static func identity(for id: CGDirectDisplayID) -> UUID? {
        guard let value = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
        else { return nil }
        return UUID(uuidString: CFUUIDCreateString(nil, value) as String)
    }
}
