import Foundation

/// Locally stored step durations, keyed by tool (+ first word of a Bash command).
/// The estimate is the median of the last `keep` samples; it is only offered once there are
/// `minSamples`, and it is always presented as a guess.
public struct EstimateHistory: Codable, Equatable, Sendable {
    public static let keep = 20
    public static let minSamples = 3

    public private(set) var samples: [String: [Double]] = [:]

    public init(samples: [String: [Double]] = [:]) { self.samples = samples }

    public mutating func record(key: String, seconds: Double) {
        guard seconds.isFinite, seconds >= 0, seconds < 6 * 3600 else { return }
        var list = samples[key] ?? []
        list.append(seconds)
        if list.count > Self.keep { list.removeFirst(list.count - Self.keep) }
        samples[key] = list
    }

    public func median(key: String) -> Double? {
        guard let list = samples[key], list.count >= Self.minSamples else { return nil }
        return Self.median(list)
    }

    public static func median(_ xs: [Double]) -> Double {
        let s = xs.sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// "~2m left (guess)" / "~40s left (guess)" / "running long (guess)"; nil when there is no
    /// history for this kind of step or the typical step is too short to be worth a label.
    public func estimateText(key: String?, elapsed: TimeInterval) -> String? {
        guard let key, let m = median(key: key), m >= 5 else { return nil }
        let left = m - elapsed
        if left <= 0 { return "running long (guess)" }
        return "~\(Self.short(left)) left (guess)"
    }

    public static func short(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        if s < 60 { return "\(max(s, 1))s" }
        if s < 3600 { return "\(Int((Double(s) / 60).rounded()))m" }
        return "\(s / 3600)h\(String(format: "%02d", (s % 3600) / 60))"
    }

    /// Step timer text: "0:42", "12:05", "1:02:09".
    public static func clock(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
