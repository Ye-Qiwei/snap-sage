import CoreGraphics

/// What the person should physically do. Directions are as seen on screen by the person holding the phone.
enum SuggestionAction: String {
    case rotateClockwise, rotateCounterclockwise, level
    case aimUp, aimDown
    case panLeft, panRight
    case stepBack, stepForward
    case moveLeft, moveRight, moveSideways
    case lowerCamera, raiseCamera
    case zoomIn, zoomOut
    case switchOrientation
    case subjectTurnLeft, subjectTurnRight, subjectMove, subjectPose
    case arrange
    case meterFace, meterBright, meterDark, meterPoint
    case info

    /// SF Symbol shown in the suggestion banner.
    var symbolName: String {
        switch self {
        case .rotateClockwise: return "arrow.clockwise"
        case .rotateCounterclockwise: return "arrow.counterclockwise"
        case .level: return "level"
        case .aimUp: return "arrow.up"
        case .aimDown: return "arrow.down"
        case .panLeft: return "arrow.left"
        case .panRight: return "arrow.right"
        case .stepBack: return "arrow.up.left.and.arrow.down.right"
        case .stepForward: return "arrow.down.right.and.arrow.up.left"
        case .moveLeft, .moveRight, .moveSideways: return "shoeprints.fill"
        case .lowerCamera: return "arrow.down.to.line"
        case .raiseCamera: return "arrow.up.to.line"
        case .zoomIn: return "plus.magnifyingglass"
        case .zoomOut: return "minus.magnifyingglass"
        case .switchOrientation: return "rotate.right"
        case .subjectTurnLeft: return "person.fill.turn.left"
        case .subjectTurnRight: return "person.fill.turn.right"
        case .subjectMove: return "figure.walk"
        case .subjectPose: return "figure.stand"
        case .arrange: return "hand.point.up.left"
        case .meterFace: return "sun.max"
        case .meterBright: return "sun.max.trianglebadge.exclamationmark"
        case .meterDark: return "moon"
        case .meterPoint: return "scope"
        case .info: return "lightbulb"
        }
    }
}

/// Where a suggestion came from.
enum SuggestionSource: Equatable {
    case device
    case cloud(LLMProviderID)
}

struct Suggestion: Equatable {
    /// Stable id (rule id or card id); the stabilizer and the log key on it.
    var id: String
    var action: SuggestionAction
    /// Higher shows first.
    var priority: Int
    var key: L10nKey
    var args: [String] = []
    /// Text written by the cloud model, shown instead of `key`.
    var rawText: String? = nil
    /// One-line reason (cloud suggestions).
    var detail: String? = nil
    var source: SuggestionSource = .device
    /// Area to highlight (upright, normalized).
    var focusRect: CGRect? = nil
    /// Where to meter when the person taps "Meter" (upright, normalized).
    var meterPoint: CGPoint? = nil
    /// Zoom step the suggestion asks for (0.5, 1 or 2); the banner offers a button for it.
    var zoomTarget: CGFloat? = nil

    var isCloud: Bool {
        if case .cloud = source { return true }
        return false
    }
}
