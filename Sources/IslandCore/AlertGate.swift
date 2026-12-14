import Foundation

/// What to do with a bulge+chime alert right now.
public enum AlertDecision: Equatable, Sendable {
    case show   // bulge + chime now
    case hold   // queue it, show a pending dot, replay when the quiet condition ends
    case skip   // drop it (the user is already looking at Claude); island still updates silently
}

public struct AlertContext: Equatable, Sendable {
    public var claudeFrontmost: Bool
    public var focusOn: Bool
    public var fullScreen: Bool
    public var suppressWhenClaudeFrontmost: Bool

    public init(claudeFrontmost: Bool, focusOn: Bool, fullScreen: Bool, suppressWhenClaudeFrontmost: Bool = true) {
        self.claudeFrontmost = claudeFrontmost
        self.focusOn = focusOn
        self.fullScreen = fullScreen
        self.suppressWhenClaudeFrontmost = suppressWhenClaudeFrontmost
    }
}

public enum AlertGate {
    /// Claude desktop frontmost wins over Focus/full-screen: the user is looking at Claude
    /// (often full screen), so nothing is replayed later either.
    public static func decide(_ c: AlertContext) -> AlertDecision {
        if c.suppressWhenClaudeFrontmost && c.claudeFrontmost { return .skip }
        if c.focusOn || c.fullScreen { return .hold }
        return .show
    }
}
