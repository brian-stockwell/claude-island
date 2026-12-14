import Foundation

public enum DeepLink {
    /// Link that makes the Claude desktop app show a local Code session, or nil if the id is not one
    /// the app accepts (same rule as the app: `^local_[A-Za-z0-9-]{1,64}$`).
    public static func desktopSession(_ hostSessionId: String?) -> URL? {
        guard let id = hostSessionId, id.hasPrefix("local_") else { return nil }
        let rest = id.dropFirst(6)
        guard (1...64).contains(rest.count),
              rest.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return nil }
        return URL(string: "claude://code/continue?session=\(id)&source=claude_island")
    }

    /// Task Autopilot names its rows `taskautopilot-<run id>` (it writes them into the spool itself).
    public static let taskAutopilotPrefix = "taskautopilot-"

    /// Link that asks Task Autopilot to bring that run's card forward, or nil unless the session id is the prefix
    /// plus a lowercase UUID (the only run ids Task Autopilot writes). The id comes from spool data, so nothing
    /// else is ever put into a URL.
    public static func taskAutopilotRun(_ sessionId: String) -> URL? {
        guard sessionId.hasPrefix(taskAutopilotPrefix) else { return nil }
        let id = String(sessionId.dropFirst(taskAutopilotPrefix.count))
        guard id.count == 36, id.allSatisfy({ "0123456789abcdef-".contains($0) }),
              UUID(uuidString: id) != nil else { return nil }
        return URL(string: "taskautopilot://show?run=\(id)")
    }
}
