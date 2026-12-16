import AppKit

enum HighlightColor: String, CaseIterable, Codable {
    case blue = "蓝色", orange = "橙色", green = "绿色", purple = "紫色"

    var nsColor: NSColor {
        switch self {
        case .blue: .systemBlue
        case .orange: .systemOrange
        case .green: .systemGreen
        case .purple: .systemPurple
        }
    }
}

enum HighlightStyle: String, Codable, CaseIterable {
    case focusRing, corners, classic

    var title: String {
        switch self {
        case .focusRing: "细环收拢"
        case .corners: "四角聚焦"
        case .classic: "经典光圈"
        }
    }
}

struct HighlightPreferences: Equatable, Codable {
    static let durations: [TimeInterval] = [0.4, 0.6, 1.2]

    var automatic = true
    var color: HighlightColor = .blue
    var duration: TimeInterval = 0.6
    var style: HighlightStyle = .focusRing

    func shouldHighlight(_ action: PointerAction) -> Bool {
        automatic || action == .locate
    }
}

extension HighlightPreferences {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        automatic = try values.decode(Bool.self, forKey: .automatic)
        color = try values.decode(HighlightColor.self, forKey: .color)
        duration = try values.decode(TimeInterval.self, forKey: .duration)
        // Older saves have no style. Unknown styles should also leave other preferences intact.
        if let name = try values.decodeIfPresent(String.self, forKey: .style),
           let knownStyle = HighlightStyle(rawValue: name) {
            style = knownStyle
        }
    }
}

enum PointerFeedback: Equatable {
    case none
    case highlight(center: CGPoint, preferences: HighlightPreferences)
    case notice(String)

    init(action: PointerAction, result: PointerResult, coordinates: DisplayCoordinates,
         preferences: HighlightPreferences) {
        if result.failure != nil {
            self = .notice(action.message(for: result))
        } else if let point = result.point, preferences.shouldHighlight(action) {
            self = .highlight(center: coordinates.appKitPoint(fromQuartz: point), preferences: preferences)
        } else {
            self = .none
        }
    }
}

// Even a silent action supersedes any pending dismissal.
struct FeedbackSequence {
    private var latest: UInt64 = 0

    mutating func advance() -> UInt64 {
        latest &+= 1
        return latest
    }

    func isCurrent(_ token: UInt64) -> Bool { token == latest }
}
