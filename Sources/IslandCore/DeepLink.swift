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
}
