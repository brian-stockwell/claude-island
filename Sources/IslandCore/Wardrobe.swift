import Foundation

/// Clawd's wardrobe: pixel accessories drawn on the same grid as the sprite (same `pixelAspect`,
/// coordinates in pose pixels: x 0…17, y 0 = the head's top row, negative = above the head).
/// Clawd's silhouette never changes and he is never scaled; hats use headroom above the canvas.
public enum Slot: String, CaseIterable, Codable, Sendable { case hat, face, held }

/// Paint for accessory pixels (the app maps these to colours).
public enum Paint: Character, Sendable {
    case red = "R", white = "W", gold = "Y", black = "K", grey = "G", blue = "B", purple = "P",
         brown = "N", green = "g", orange = "o", pink = "p", cyan = "C", tan = "T", water = "w"
}

public struct ArtPixel: Equatable, Sendable { public let x: Int; public let y: Int; public let paint: Paint }

public enum Accessory: String, CaseIterable, Codable, Sendable {
    // hats
    case party, santa, crown, beanie, wizard, cowboy, propeller, pumpkin
    // face
    case sunglasses, monocle, mustache
    // held
    case coffee
    // props (not wearable from the wardrobe)
    case trophy, sweat

    public var slot: Slot? {
        switch self {
        case .party, .santa, .crown, .beanie, .wizard, .cowboy, .propeller, .pumpkin: .hat
        case .sunglasses, .monocle, .mustache: .face
        case .coffee: .held
        case .trophy, .sweat: nil
        }
    }

    public static func wearable(_ s: Slot) -> [Accessory] { allCases.filter { $0.slot == s } }

    public var title: String {
        switch self {
        case .party: "Party Hat"
        case .santa: "Santa Hat"
        case .crown: "Crown"
        case .beanie: "Beanie"
        case .wizard: "Wizard Hat"
        case .cowboy: "Cowboy Hat"
        case .propeller: "Propeller Cap"
        case .pumpkin: "Pumpkin"
        case .sunglasses: "Sunglasses"
        case .monocle: "Monocle"
        case .mustache: "Mustache"
        case .coffee: "Coffee Mug"
        case .trophy: "Trophy"
        case .sweat: "Sweat Drop"
        }
    }

    /// Rows as (x of first char, y, chars); "." is transparent. At most 4 rows above the head
    /// (y >= -4): that is the headroom that fits in the menu bar above a full-size Clawd.
    static let rows: [Accessory: [(Int, Int, String)]] = [
        .party:      [(9, -4, "Y"), (8, -3, "pCp"), (7, -2, "CpCpC"), (6, -1, "pCpCpCp")],
        .santa:      [(14, -4, "W"), (7, -3, "RRRRRR.W"), (5, -2, "RRRRRRRRRR"), (3, -1, "WWWWWWWWWWWWW")],
        .crown:      [(5, -3, "Y...Y...Y"), (5, -2, "YY.YYY.YY"), (5, -1, "YRYYBYYRY")],
        .beanie:     [(8, -4, "WW"), (6, -3, "BBBBBB"), (4, -2, "BBBBBBBBBB"), (3, -1, "WWWWWWWWWWWWW")],
        .wizard:     [(12, -4, "PP"), (9, -3, "PPPY"), (7, -2, "PPYPPPP"), (3, -1, "PPPPPPPPPPPPP")],
        .cowboy:     [(6, -3, "NNN.NNN"), (2, -2, "N...KKKKKKK...N"), (2, -1, "NNNNNNNNNNNNNNN")],
        .propeller:  [(6, -4, "RRRYBBB"), (9, -3, "G"), (5, -2, "RRBBYYgg"), (4, -1, "BBBBBBBBBBB")],
        .pumpkin:    [(9, -4, "g"), (6, -3, "ooooooo"), (5, -2, "ooKoooKoo"), (5, -1, "ooooKoooo")],
        .sunglasses: [(4, 1, "KKKGGGGGKKK")],
        .monocle:    [(13, 0, "Y"), (12, 1, "Y.Y"), (13, 2, "Y"), (14, 3, "Y")],
        .mustache:   [(6, 2, "NNN.NNN"), (5, 3, "N"), (13, 3, "N")],
        .coffee:     [(16, 0, "ww"), (16, 1, "NN"), (16, 2, "WW"), (16, 3, "WW")],
        .trophy:     [(14, -4, "YYYY"), (15, -3, "YY"), (15, -2, "YY"), (14, -1, "YYYY")],
        .sweat:      [(16, -1, "w"), (16, 0, "w")],
    ]

    public var pixels: [ArtPixel] {
        (Self.rows[self] ?? []).flatMap { x0, y, s in
            s.enumerated().compactMap { i, ch in Paint(rawValue: ch).map { ArtPixel(x: x0 + i, y: y, paint: $0) } }
        }
    }

    /// Hats share the head; this is the highest row any accessory uses.
    public static let headroom = 4
}

// MARK: - Unlocks & stats

/// Counts only (no content): finished sessions, distinct days the island saw activity, big days,
/// whether an ultra-rare surprise was seen. Stored as JSON in Application Support.
public struct IslandStats: Codable, Equatable, Sendable {
    public var finishedSessions = 0
    public var daysUsed = 0
    public var lastDay: String?          // yyyy-MM-dd of the last counted day
    public var bigDays = 0
    public var lastBigDay: String?
    public var sawUltraRare = false
    public init() {}

    public static func dayKey(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Counts the day once. Returns true if this is the first activity of a new day.
    @discardableResult
    public mutating func noteDay(_ now: Date, calendar: Calendar = .current) -> Bool {
        let k = Self.dayKey(now, calendar)
        guard k != lastDay else { return false }
        lastDay = k; daysUsed += 1
        return true
    }

    /// Counts at most one big day per calendar day.
    public mutating func noteBigDay(_ now: Date, calendar: Calendar = .current) {
        let k = Self.dayKey(now, calendar)
        guard k != lastBigDay else { return }
        lastBigDay = k; bigDays += 1
    }
}

public enum Unlocks {
    public static let crownSessions = 100
    public static let wizardDays = 30
    public static let cowboyBigDays = 10

    /// nil = unlocked from the start.
    public static func rule(_ a: Accessory) -> (have: (IslandStats) -> Int, need: Int, unit: String)? {
        switch a {
        case .crown: ({ $0.finishedSessions }, crownSessions, "sessions")
        case .wizard: ({ $0.daysUsed }, wizardDays, "days")
        case .cowboy: ({ $0.bigDays }, cowboyBigDays, "big days")
        case .propeller: ({ $0.sawUltraRare ? 1 : 0 }, 1, "ultra-rare surprise")
        default: nil
        }
    }

    public static func isUnlocked(_ a: Accessory, _ s: IslandStats) -> Bool {
        guard let r = rule(a) else { return true }
        return r.have(s) >= r.need
    }

    /// "37 / 100 sessions", or nil when unlocked.
    public static func progress(_ a: Accessory, _ s: IslandStats) -> String? {
        guard let r = rule(a), r.have(s) < r.need else { return nil }
        if a == .propeller { return "Spot an ultra-rare surprise" }
        return "\(min(r.have(s), r.need)) / \(r.need) \(r.unit)"
    }
}

// MARK: - Outfit resolution

/// Per slot: follow the seasons (`auto`), wear nothing, or wear a chosen item.
public enum Choice: Codable, Equatable, Sendable {
    case auto, none, item(Accessory)
}

public enum Outfit {
    /// Seasonal autopilot: December Santa, October pumpkin, June-August sunglasses, coffee before 11:00.
    public static func seasonal(_ slot: Slot, now: Date, calendar: Calendar = .current) -> Accessory? {
        let c = calendar.dateComponents([.month, .hour], from: now)
        switch slot {
        case .hat: return c.month == 12 ? .santa : c.month == 10 ? .pumpkin : nil
        case .face: return (6...8).contains(c.month ?? 0) ? .sunglasses : nil
        case .held: return (c.hour ?? 12) < 11 ? .coffee : nil
        }
    }

    /// What Clawd wears. A manual choice for a slot overrides the season for that slot; a locked
    /// item (e.g. after stats were reset) falls back to the season.
    public static func resolve(_ choices: [Slot: Choice], seasonal: Bool, stats: IslandStats,
                               now: Date, calendar: Calendar = .current) -> [Accessory] {
        Slot.allCases.compactMap { slot in
            switch choices[slot] ?? .auto {
            case .none: return nil
            case .item(let a) where a.slot == slot && Unlocks.isUnlocked(a, stats): return a
            default: return seasonal ? Outfit.seasonal(slot, now: now, calendar: calendar) : nil
            }
        }
    }
}
