import Foundation

/// The global quick key (`QuickKey` + `HotKey` in the app's IslandWindow.swift): jump to the session that has waited
/// longest for you; pressed again within `window` seconds, the next one (cycling). Nil: nothing
/// needs you (the app then toggles the island).
public struct QuickCycle: Sendable {
    public static let window: TimeInterval = 3
    public private(set) var lastId: String?
    public private(set) var lastAt: Date?

    public init() {}

    public mutating func next(_ sessions: [Session], now: Date) -> String? {
        let waiting = sessions.filter { $0.state == .needsYou }
            .sorted { ($0.stateSince, $0.id) < ($1.stateSince, $1.id) }   // longest waiting first
        guard !waiting.isEmpty else { lastId = nil; lastAt = nil; return nil }
        var pick = waiting[0]
        if let l = lastId, let at = lastAt, now.timeIntervalSince(at) < Self.window,
           let i = waiting.firstIndex(where: { $0.id == l }) {
            pick = waiting[(i + 1) % waiting.count]
        }
        lastId = pick.id
        lastAt = now
        return pick.id
    }
}
