import Foundation

/// One-shot mascot animations ("acts"): celebrations, rare surprises, reactions. Each is a short
/// keyframe table built on the CLI poses (silhouette unchanged); it plays once and stops.
public struct ActFrame: Equatable, Sendable {
    public var pose = ClawdSprite.Pose()
    /// Offset in sprite pixels (x right, y down), applied as a view offset (never clipped by the canvas).
    public var dx: Double = 0
    public var dy: Double = 0
    public var rotation: Double = 0          // degrees, about the sprite's centre
    /// Accessories forced on for this act (a party hat replaces the hat slot, the trophy is held).
    public var extras: [Accessory] = []
    /// Loose pixels drawn in front (juggling balls, sparkles, sneeze spray), pose coordinates.
    public var props: [ArtPixel] = []
    /// Body hue (0…1) for the ultra-rare rainbow; nil = Claude orange.
    public var hue: Double?
    public init(pose: ClawdSprite.Pose = .init(), dx: Double = 0, dy: Double = 0, rotation: Double = 0,
                extras: [Accessory] = [], props: [ArtPixel] = [], hue: Double? = nil) {
        self.pose = pose; self.dx = dx; self.dy = dy; self.rotation = rotation
        self.extras = extras; self.props = props; self.hue = hue
    }
}

public enum Act: String, CaseIterable, Codable, Sendable {
    // celebrations
    case party, bigParty, fistPump
    // reactions
    case waveHello, attention
    // rare surprises
    case backflip, moonwalk, peek, juggle, yawnStretch, sneeze
    // ultra-rare
    case rainbow

    /// Regular rare moves and their weights (single table; backflip is the user's favourite at 3x,
    /// so 3/8 = 37.5% of regular surprises).
    public static let rareWeights: [(act: Act, weight: Int)] = [
        (.backflip, 3), (.moonwalk, 1), (.peek, 1), (.juggle, 1), (.yawnStretch, 1), (.sneeze, 1),
    ]
    public static let ultraRare: [Act] = [.rainbow]

    public var duration: TimeInterval {
        switch self {
        case .party: 2.5
        case .bigParty: 3.2
        case .fistPump: 1.0
        case .waveHello: 1.6
        case .attention: 0.6
        case .backflip: 1.1
        case .moonwalk: 2.4
        case .peek: 2.8
        case .juggle: 2.4
        case .yawnStretch: 2.2
        case .sneeze: 1.4
        case .rainbow: 3.0
        }
    }

    /// Confetti pieces thrown over the island strip (0 = none).
    public var confetti: Int {
        switch self { case .party: 24; case .bigParty: 44; case .rainbow: 16; default: 0 }
    }

    public var title: String {
        switch self {
        case .party: "Party"
        case .bigParty: "Big day party"
        case .fistPump: "Fist pump"
        case .waveHello: "Hello wave"
        case .attention: "Attention"
        case .backflip: "Backflip"
        case .moonwalk: "Moonwalk"
        case .peek: "Peek"
        case .juggle: "Juggle"
        case .yawnStretch: "Yawn and stretch"
        case .sneeze: "Sneeze"
        case .rainbow: "Rainbow"
        }
    }

    // MARK: frames

    typealias Step = (TimeInterval, ActFrame)

    /// Party bounces, built once (not per frame): arms up, hop a row every 0.38 s, then rest.
    private static func partyBeats(_ extras: [Accessory], duration: TimeInterval) -> [Step] {
        let up = ActFrame(pose: P("open", "up"), dy: -1, extras: extras)
        let down = ActFrame(pose: P("open", "up"), extras: extras)
        let n = Int(duration / 0.38) - 1
        return Array(repeating: [Step(0.16, down), Step(0.22, up)], count: n).flatMap { $0 } + [Step(1, ActFrame(extras: extras))]
    }
    private static let partySteps = partyBeats([.party], duration: Act.party.duration)
    private static let bigPartySteps = partyBeats([.party, .trophy], duration: Act.bigParty.duration)

    static func at(_ t: TimeInterval, _ steps: [Step]) -> ActFrame {
        var acc = 0.0
        for (d, f) in steps {
            acc += d
            if t < acc { return f }
        }
        return steps.last?.1 ?? ActFrame()
    }


    /// The frame at `t` seconds into the act (clamped to its end).
    public func frame(at t: TimeInterval) -> ActFrame {
        // Every act ends exactly at rest (the normal mood takes over after it).
        if t >= duration { return ActFrame() }
        let t = max(t, 0)
        switch self {
        case .party: return Self.at(t, Self.partySteps)
        case .bigParty: return Self.at(t, Self.bigPartySteps)
        case .fistPump:
            return Self.at(t, [(0.12, ActFrame(pose: P("open", "one-up"))),
                               (0.2, ActFrame(pose: P("open", "one-up"), dy: -1)),
                               (0.15, ActFrame(pose: P("open", "one-up"))),
                               (0.2, ActFrame(pose: P("open", "one-up"), dy: -1)),
                               (1, ActFrame())])
        case .waveHello:
            let a = ActFrame(pose: P("open", "up")), b = ActFrame(pose: P("open", "one-up"))
            return Self.at(t, [(0.25, a), (0.25, b), (0.25, a), (0.25, b), (0.25, a), (0.25, b), (1, ActFrame())])
        case .attention:
            return Self.at(t, [(0.2, ActFrame(pose: P("open", "up"), dy: -1)),
                               (0.15, ActFrame(pose: P("open", "up"))), (1, ActFrame())])
        case .backflip:
            if t < 0.15 { return ActFrame(dy: 0.5) }                              // crouch
            if t < 0.8 {                                                          // spin in the air
                let p = (t - 0.15) / 0.65
                return ActFrame(pose: P("closed", "up"), dy: -2.5 * sin(p * .pi), rotation: -360 * p)
            }
            return Self.at(t - 0.8, [(0.15, ActFrame(pose: P("open", "up"))), (1, ActFrame())])
        case .moonwalk:
            // glides backwards (left) with alternating feet, looking back, then hops home
            if t < 1.8 {
                let step = Int(t / 0.2)
                return ActFrame(pose: P("left", "down", step % 2 == 0 ? "left" : "right"), dx: -Double(step) * 0.5)
            }
            let p = (t - 1.8) / 0.6
            return ActFrame(pose: P("open", "up"), dx: -4.5 * (1 - p), dy: -1.2 * sin(p * .pi))
        case .peek:
            // ducks below the island's edge, peeks back up with just the eyes, looks around, returns
            func sink(_ from: Double, _ to: Double, _ p: Double) -> Double { from + (to - from) * min(max(p, 0), 1) }
            if t < 0.3 { return ActFrame(dy: sink(0, 9, t / 0.3)) }
            if t < 0.6 { return ActFrame(dy: 9) }
            if t < 0.9 { return ActFrame(dy: sink(9, 7, (t - 0.6) / 0.3)) }
            if t < 2.2 {
                let eyes = t < 1.3 ? "left" : t < 1.7 ? "right" : "open"
                return ActFrame(pose: P(eyes), dy: 7)
            }
            if t < 2.5 { return ActFrame(dy: sink(7, 9, (t - 2.2) / 0.3)) }
            return ActFrame(dy: sink(9, 0, (t - 2.5) / 0.3))
        case .juggle:
            // three balls (the status-dot colours) arc over the head; hands alternate
            let paints: [Paint] = [.orange, .gold, .green]
            var props: [ArtPixel] = []
            if t < 2.1 {
                for (i, paint) in paints.enumerated() {
                    let p = ((t / 0.7) + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    let x = 3 + 12 * p
                    let y = -1 - 3.4 * sin(p * .pi)
                    props.append(ArtPixel(x: Int(x.rounded()), y: Int(y.rounded()), paint: paint))
                }
            }
            let arms = Int(t / 0.23) % 2 == 0 ? "up" : "one-up"
            return t < 2.1 ? ActFrame(pose: P("open", arms), props: props) : ActFrame()
        case .yawnStretch:
            return Self.at(t, [(0.4, ActFrame(pose: P("closed"))),
                               (0.9, ActFrame(pose: P("closed", "up"), dy: -1)),
                               (0.3, ActFrame(pose: P("closed", "up"))),
                               (1, ActFrame(pose: P("closed")))])
        case .sneeze:
            let spray = [ArtPixel(x: 13, y: -2, paint: .white), ArtPixel(x: 15, y: -1, paint: .white),
                         ArtPixel(x: 11, y: -3, paint: .white), ArtPixel(x: 16, y: -3, paint: .white)]
            return Self.at(t, [(0.25, ActFrame(pose: P("closed"))),
                               (0.25, ActFrame(pose: P("closed"), dy: 0.5)),
                               (0.15, ActFrame(pose: P("closed", "up"), dx: 0.5, dy: -1, props: spray)),
                               (0.1, ActFrame(pose: P("open", "up"), dx: -0.5, dy: -1)),
                               (0.25, ActFrame(pose: P("open", "up"))),
                               (1, ActFrame())])
        case .rainbow:
            let hue = (t / duration).truncatingRemainder(dividingBy: 1)
            let sparkle = Int(t / 0.25)
            let props = [ArtPixel(x: (sparkle * 7) % 17, y: -1 - (sparkle % 3), paint: .gold),
                         ArtPixel(x: (sparkle * 11 + 5) % 17, y: -2 - (sparkle % 2), paint: .white)]
            let hop = Int(t / 0.3) % 2 == 0 ? 0.0 : -1.0
            return t < duration - 0.2 ? ActFrame(pose: P("open", "up"), dy: hop, props: props, hue: hue) : ActFrame()
        }
    }
}

private func P(_ eyes: String = "open", _ arms: String = "down", _ feet: String = "both") -> ClawdSprite.Pose {
    ClawdSprite.Pose(eyes: eyes, arms: arms, feet: feet)
}

// MARK: - Celebration choice

public enum Celebration {
    /// Finishes within this window that make a "big day".
    public static let bigDayWindow: TimeInterval = 60 * 60
    public static let bigDayCount = 5

    /// All done -> party (big party with trophy on a big day); a single session done -> fist pump.
    public static func pick(allDone: Bool, singleDone: Bool, finishedInWindow: Int) -> Act? {
        if allDone { return finishedInWindow >= bigDayCount ? .bigParty : .party }
        return singleDone ? .fistPump : nil
    }
}

/// Recent finish times (bounded), for the big-day rule.
public struct FinishLog: Sendable {
    public private(set) var times: [Date] = []
    public init() {}
    /// Records a finish (keeps only the last `bigDayWindow`).
    public mutating func record(_ now: Date) {
        times.append(now)
        times = times.filter { now.timeIntervalSince($0) <= Celebration.bigDayWindow }
    }
    public func count(_ now: Date) -> Int { times.filter { now.timeIntervalSince($0) <= Celebration.bigDayWindow }.count }
}

// MARK: - Rare surprises

/// SplitMix64: small, fast, seedable (tests pass a seed; the app seeds from the clock).
public struct SeededRNG: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// When the island may show a surprise: collapsed, nothing working or needing you, and not quiet.
public struct SurpriseGate: Sendable {
    public var collapsed: Bool
    public var anyActive: Bool          // a session working or needing you
    public var muted: Bool
    public var quiet: Bool              // Focus / full screen / Claude frontmost (AlertGate says not .show)
    public var reduceMotion: Bool
    public init(collapsed: Bool, anyActive: Bool, muted: Bool, quiet: Bool, reduceMotion: Bool) {
        self.collapsed = collapsed; self.anyActive = anyActive; self.muted = muted
        self.quiet = quiet; self.reduceMotion = reduceMotion
    }
    public var allows: Bool { collapsed && !anyActive && !muted && !quiet && !reduceMotion }
}

/// One cheap scheduler: the app keeps a single one-shot timer for `nextDelay()`; when it fires it
/// asks `roll` (gated), plays the act if any, and re-arms. Nothing runs in between.
public struct SurpriseScheduler<R: RandomNumberGenerator> {
    public static var minDelay: TimeInterval { 20 * 60 }
    public static var maxDelay: TimeInterval { 40 * 60 }
    public static var ultraRareOdds: Int { 200 }
    public var rng: R
    public init(rng: R) { self.rng = rng }

    public mutating func nextDelay() -> TimeInterval {
        Double.random(in: Self.minDelay...Self.maxDelay, using: &rng)
    }

    /// nil when the gate doesn't allow a surprise now (no roll is spent).
    public mutating func roll(_ gate: SurpriseGate) -> Act? {
        guard gate.allows else { return nil }
        if Int.random(in: 0..<Self.ultraRareOdds, using: &rng) == 0 { return Act.ultraRare.randomElement(using: &rng) }
        let total = Act.rareWeights.reduce(0) { $0 + $1.weight }
        var pick = Int.random(in: 0..<total, using: &rng)
        for (act, w) in Act.rareWeights {
            if pick < w { return act }
            pick -= w
        }
        return Act.rareWeights[0].act
    }
}

// MARK: - Eyes follow the pointer

public enum EyeDirection {
    /// CLI eye pose for a pointer at `pointerX` (same coordinates as `spriteMidX`): "left" / "open" /
    /// "right", with a dead zone around the sprite.
    public static func pose(pointerX: Double, spriteMidX: Double, deadZone: Double = 24) -> String {
        if pointerX < spriteMidX - deadZone { return "left" }
        if pointerX > spriteMidX + deadZone { return "right" }
        return "open"
    }
}
