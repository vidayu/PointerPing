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

    var isValid: Bool {
        Set(shortcuts.keys) == Set(PointerAction.defaults) &&
        Set(shortcuts.values).count == shortcuts.count &&
        shortcuts.values.allSatisfy(\.isValid) &&
        HighlightPreferences.durations.contains(highlights.duration)
    }
}

extension Preferences {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        shortcuts = try values.decode([PointerAction: KeyCombo].self, forKey: .shortcuts)
        highlights = try values.decode(HighlightPreferences.self, forKey: .highlights)
        // Beta 1 had no destination setting. Keep the other preferences if this option is unknown.
        jumpDestination = (try? values.decode(JumpDestination.self, forKey: .jumpDestination)) ?? .center
    }
}

struct PreferenceStore {
    let defaults: UserDefaults
    private let key = "PointerPing.preferences.v1"

    func load() throws -> Preferences {
        guard let value = defaults.object(forKey: key) else { return Preferences() }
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
