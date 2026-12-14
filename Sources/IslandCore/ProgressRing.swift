import Foundation

/// A session's current-turn task-list progress, as drawn on its status dot.
public struct ProgressRing: Equatable, Sendable {
    public enum Tone: Equatable, Sendable { case working, needsYou, complete }
    public var done: Int
    public var total: Int
    public var tone: Tone

    public var fraction: Double { total > 0 ? min(max(Double(done) / Double(total), 0), 1) : 0 }
    /// How long a finished list shows (green, then fading) before the ring goes away.
    public static let completeShowFor: TimeInterval = 1.9

    /// "2 of 6 steps"
    public var accessibilityLabel: String { "\(min(done, total)) of \(total) steps" }

    /// This turn's progress (see ProgressTracker): nil when the turn touched no task, or it is over
    /// (Stop), except for the green moment right after this turn's tasks all completed.
    public static func ring(for s: Session, now: Date) -> ProgressRing? {
        let p = s.progress
        let done = p.turnDone, total = p.turnTotal
        if let c = p.completedAt, total > 0 {
            return now.timeIntervalSince(c) < completeShowFor ? ProgressRing(done: done, total: total, tone: .complete) : nil
        }
        guard p.hasCurrent else { return nil }
        switch s.state {
        case .needsYou: return ProgressRing(done: done, total: total, tone: .needsYou)
        case .working: return ProgressRing(done: done, total: total, tone: .working)
        case .done, .idle: return nil
        }
    }

    /// When a dot next changes on its own (a green moment ending), for a precise one-shot refresh.
    public static func nextChange(_ sessions: [Session], now: Date) -> Date? {
        sessions.compactMap { $0.progress.completedAt?.addingTimeInterval(completeShowFor) }.filter { $0 > now }.min()
    }
}
