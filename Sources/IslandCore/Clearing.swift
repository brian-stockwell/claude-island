import Foundation

/// Sessions the user removed from the island (Notification Center style). Removing never touches
/// the Claude session itself; it only hides the row. A cleared session comes back as soon as it has
/// an event newer than the clear time. Persisted (bounded, expiring) so a relaunch keeps it hidden.
public struct ClearedSessions: Codable, Equatable, Sendable {
    public static let maxEntries = 200
    public static let keepFor: TimeInterval = 7 * 24 * 3600

    public private(set) var clearedAt: [String: Date] = [:]
    public init() {}

    /// Only idle / done sessions are swept by the header "Clear" (never working or needs-you).
    public static func sweepable(_ s: SessionState) -> Bool { s == .idle || s == .done }

    /// ✕ on a row: hide this session now.
    public mutating func clear(_ id: String, at now: Date) {
        clearedAt[id] = now
        prune(now)
    }

    /// Header "Clear": hides every idle/done session. Returns the ids that were cleared.
    @discardableResult
    public mutating func clearAll(_ sessions: [(id: String, state: SessionState)], at now: Date) -> [String] {
        let ids = sessions.filter { Self.sweepable($0.state) }.map(\.id)
        for id in ids { clearedAt[id] = now }
        prune(now)
        return ids
    }

    /// Hidden while nothing happened after the clear. A newer event un-hides it (and forgets the clear).
    public mutating func isHidden(_ id: String, lastEventAt: Date) -> Bool {
        guard let at = clearedAt[id] else { return false }
        if lastEventAt > at { clearedAt[id] = nil; return false }
        return true
    }

    /// Drops entries older than `keepFor` and keeps only the newest `maxEntries`.
    public mutating func prune(_ now: Date) {
        clearedAt = clearedAt.filter { now.timeIntervalSince($0.value) <= Self.keepFor }
        if clearedAt.count > Self.maxEntries {
            let keep = clearedAt.sorted { $0.value > $1.value }.prefix(Self.maxEntries)
            clearedAt = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }
}
