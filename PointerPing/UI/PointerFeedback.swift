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
        case .focusRing: "柔光收拢"
        case .corners: "四角聚焦"
        case .classic: "经典光圈"
        }
    }
}

enum HighlightIntent: Sendable {
    case landing, locate
}

enum LocateTiming {
    static let holdThreshold: Duration = .milliseconds(300)
    static let releaseFade: Duration = .milliseconds(100)
    static let limitSeconds = 10
    static let limit = Duration.seconds(limitSeconds)
}

// Raw values are the three durations saved by previous versions.
enum HighlightPace: Double, CaseIterable {
    case short = 0.4, standard = 0.6, long = 1.2

    var title: String {
        switch self {
        case .short: "短"
        case .standard: "标准"
        case .long: "长"
        }
    }

    func duration(for intent: HighlightIntent) -> TimeInterval {
        switch self {
        case .short: intent == .landing ? 0.3 : 0.7
        case .standard: intent == .landing ? 0.4 : 1.0
        case .long: intent == .landing ? 0.6 : 1.2
        }
    }
}

struct HighlightTiming {
    let intent: HighlightIntent
    let duration: TimeInterval

    var directionDuration: TimeInterval { intent == .locate ? duration * 0.50 : 0 }
    var contractionDuration: TimeInterval { duration * (intent == .locate ? 0.33 : 0.50) }
    var fadeStart: Double { intent == .locate ? 0.74 : 0.55 }
}

struct HighlightPreferences: Equatable, Codable {
    static let durations = HighlightPace.allCases.map(\.rawValue)

    var automatic = true
    var color: HighlightColor = .blue
    var duration: TimeInterval = HighlightPace.standard.rawValue
    var style: HighlightStyle = .focusRing

    func shouldHighlight(_ action: PointerAction) -> Bool {
        automatic || action == .locate
    }

    func timing(for intent: HighlightIntent) -> HighlightTiming {
        let pace = HighlightPace(rawValue: duration) ?? .standard
        return HighlightTiming(intent: intent, duration: pace.duration(for: intent))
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
    case highlight(center: CGPoint, preferences: HighlightPreferences, intent: HighlightIntent = .locate)
    case notice(String)

    init(action: PointerAction, result: PointerResult, coordinates: DisplayCoordinates,
         preferences: HighlightPreferences) {
        if result.failure != nil {
            self = .notice(action.message(for: result))
        } else if let point = result.point, preferences.shouldHighlight(action) {
            self = .highlight(center: coordinates.appKitPoint(fromQuartz: point), preferences: preferences,
                              intent: action == .locate ? .locate : .landing)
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
