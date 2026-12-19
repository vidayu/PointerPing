import Foundation

enum JumpDestination: String, Codable, CaseIterable, Sendable {
    case center, lastPosition
}

// Display bindings keep their existing store. Login state is owned by macOS.
struct Preferences: Codable, Equatable {
    var shortcuts: [PointerAction: KeyCombo] = Dictionary(
        uniqueKeysWithValues: PointerAction.defaults.compactMap { action in
            action.defaultCombo.map { (action, $0) }
        }
    )
    var highlights = HighlightPreferences()
    var jumpDestination: JumpDestination = .center

    static var legacy: Preferences {
        var settings = Preferences()
        settings.shortcuts[.locate] = .legacyLocate
        return settings
    }

    var isValid: Bool {
        Set(PointerAction.defaults).isSubset(of: shortcuts.keys) &&
        shortcuts.keys.allSatisfy { action in
            if case .jump(let number) = action { return number > 0 }
            return true
        } &&
        Set(shortcuts.values).count == shortcuts.count &&
        shortcuts.values.allSatisfy(\.isValid) &&
        HighlightPreferences.durations.contains(highlights.duration)
    }
}

extension Preferences {
    private enum CodingKeys: String, CodingKey {
        case shortcuts, additionalShortcuts, highlights, jumpDestination
    }

    // Older releases require exactly five entries in "shortcuts". Keep their
    // settings readable when switching back from a development build.
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        let base = shortcuts.filter { PointerAction.defaults.contains($0.key) }
        let extra = shortcuts.filter { !PointerAction.defaults.contains($0.key) }
        try values.encode(base, forKey: .shortcuts)
        if !extra.isEmpty { try values.encode(extra, forKey: .additionalShortcuts) }
        try values.encode(highlights, forKey: .highlights)
        try values.encode(jumpDestination, forKey: .jumpDestination)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        shortcuts = try values.decode([PointerAction: KeyCombo].self, forKey: .shortcuts)
        if let extra = try values.decodeIfPresent([PointerAction: KeyCombo].self, forKey: .additionalShortcuts) {
            for (action, combo) in extra {
                guard !PointerAction.defaults.contains(action), shortcuts[action] == nil else {
                    throw DecodingError.dataCorruptedError(forKey: .additionalShortcuts, in: values,
                                                           debugDescription: "Duplicate shortcut action")
                }
                shortcuts[action] = combo
            }
        }
        highlights = try values.decode(HighlightPreferences.self, forKey: .highlights)
        // Beta 1 had no destination setting. Keep the other preferences if this option is unknown.
        jumpDestination = (try? values.decode(JumpDestination.self, forKey: .jumpDestination)) ?? .center
    }
}

struct PreferenceStore {
    let defaults: UserDefaults
    private let key = "PointerPing.preferences.v1"

    func load(persistInitial: Bool = false) throws -> Preferences {
        guard let value = defaults.object(forKey: key) else {
            // v0.2.0 wrote display bindings on launch, but preferences only after an edit.
            // The same fallback must apply when rechecking a pending change.
            let displays = DisplayBindingStore(defaults: defaults)
            if displays.hasRecord { return .legacy }
            let initial = Preferences()
            if persistInitial {
                // Save the new default before the first display refresh can look like an upgrade.
                try save(initial) {
                    guard defaults.object(forKey: key) == nil, !displays.hasRecord else {
                        throw CocoaError(.fileWriteFileExists)
                    }
                }
                guard defaults.data(forKey: key) != nil else { throw CocoaError(.fileWriteUnknown) }
            }
            return initial
        }
        guard let data = value as? Data else { throw CocoaError(.coderReadCorrupt) }
        let preferences = try JSONDecoder().decode(Preferences.self, from: data)
        guard preferences.isValid else { throw CocoaError(.coderReadCorrupt) }
        return preferences
    }

    // Encode before touching a live shortcut. A rejected combination leaves the old data intact.
    func save(_ preferences: Preferences, after validate: () throws -> Void = {}) throws {
        guard preferences.isValid else { throw CocoaError(.coderInvalidValue) }
        let data = try JSONEncoder().encode(preferences)
        try validate()
        defaults.set(data, forKey: key)
    }
}
