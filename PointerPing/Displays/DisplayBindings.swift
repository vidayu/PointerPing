import Foundation

extension UUID {
    var isDisplayIdentity: Bool {
        self != UUID(uuidString: "00000000-0000-0000-0000-000000000000")
    }
}

struct DisplayBindings: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let number: Int
        let uuid: UUID
        let name: String
    }

    private(set) var entries: [Entry] = []

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let saved = try container.decode([Entry].self, forKey: .entries)
        guard saved.allSatisfy({ $0.number > 0 && $0.uuid.isDisplayIdentity }),
              Set(saved.map(\.number)).count == saved.count,
              Set(saved.map(\.uuid)).count == saved.count else {
            throw DecodingError.dataCorruptedError(
                forKey: .entries, in: container, debugDescription: "Invalid display bindings"
            )
        }
        entries = saved.sorted { $0.number < $1.number }
    }

    // Only the display identities move. Each shortcut stays with its number.
    @discardableResult
    mutating func swapNumbers(_ first: Int, _ second: Int) -> Bool {
        guard first != second,
              let firstIndex = entries.firstIndex(where: { $0.number == first }),
              let secondIndex = entries.firstIndex(where: { $0.number == second }) else { return false }
        let a = entries[firstIndex]
        let b = entries[secondIndex]
        entries[firstIndex] = Entry(number: first, uuid: b.uuid, name: b.name)
        entries[secondIndex] = Entry(number: second, uuid: a.uuid, name: a.name)
        return true
    }

    mutating func remove(_ entry: Entry) {
        entries.removeAll { $0 == entry }
    }

    // A missing or duplicate identity can both shift new numbers and make an
    // attached display look offline. Neither operation is safe on a partial snapshot.
    static func identities(in displays: [DisplaySnapshot]) -> Set<UUID>? {
        let identities = Set(displays.compactMap(\.uuid).filter(\.isDisplayIdentity))
        guard !displays.isEmpty, identities.count == displays.count,
              displays.allSatisfy(\.hasValidBounds) else { return nil }
        return identities
    }

    @discardableResult
    mutating func reconcile(with displays: [DisplaySnapshot]) -> Bool {
        guard Self.identities(in: displays) != nil else { return false }
        let ordered = displays.sorted {
            if $0.bounds.minX != $1.bounds.minX { return $0.bounds.minX < $1.bounds.minX }
            return $0.bounds.minY < $1.bounds.minY
        }
        // Reserve all existing numbers, including displays that are currently offline.
        var reserved = Set(entries.map(\.number))
        var next = 1
        for display in ordered {
            guard let uuid = display.uuid else { continue }
            if let index = entries.firstIndex(where: { $0.uuid == uuid }) {
                entries[index] = Entry(number: entries[index].number, uuid: uuid, name: display.name)
            } else {
                while reserved.contains(next) { next += 1 }
                entries.append(Entry(number: next, uuid: uuid, name: display.name))
                reserved.insert(next)
            }
        }
        entries.sort { $0.number < $1.number }
        return true
    }
}

struct DisplayBindingStore {
    let defaults: UserDefaults
    private let key = "PointerPing.displayBindings.v1"

    var hasRecord: Bool { defaults.object(forKey: key) != nil }

    func load() throws -> DisplayBindings {
        guard let saved = defaults.object(forKey: key) else { return DisplayBindings() }
        guard let data = saved as? Data else { throw CocoaError(.coderReadCorrupt) }
        return try JSONDecoder().decode(DisplayBindings.self, from: data)
    }

    func save(_ bindings: DisplayBindings, after validate: () throws -> Void = {}) throws {
        let data = try JSONEncoder().encode(bindings)
        try validate()
        defaults.set(data, forKey: key)
    }
}
