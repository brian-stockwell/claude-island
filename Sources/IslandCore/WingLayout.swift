import Foundation

/// How much room the island may take beside the notch without covering menu-bar items.
///
/// `obstacles` are x-ranges (global screen x) of things in the menu-bar row: visible status items,
/// and app menu titles when Accessibility is already trusted. Anything hidden behind the notch is
/// ignored. A wing narrower than `minUseful` is dropped; if either wing is dropped the island uses
/// a "chin" below the notch instead of wings, so nothing in the menu bar is ever covered.
public struct WingLayout: Equatable, Sendable {
    public var left: Double
    public var right: Double
    public var chin: Bool

    public static let maxLeft: Double = 26     // sprite only
    public static let maxRight: Double = 34    // count / badge
    public static let minUseful: Double = 18
    public static let gap: Double = 4

    public init(left: Double, right: Double, chin: Bool) {
        self.left = left; self.right = right; self.chin = chin
    }

    public static func compute(notchMinX: Double, notchMaxX: Double,
                               obstacles: [ClosedRange<Double>]) -> WingLayout {
        var leftRoom = maxLeft, rightRoom = maxRight
        for o in obstacles {
            if o.upperBound <= notchMinX + 1 {            // left of the notch
                leftRoom = min(leftRoom, notchMinX - o.upperBound - gap)
            } else if o.lowerBound >= notchMaxX - 1 {     // right of the notch
                rightRoom = min(rightRoom, o.lowerBound - notchMaxX - gap)
            } else if o.lowerBound < notchMinX && o.upperBound > notchMaxX {
                leftRoom = 0; rightRoom = 0               // something spans the notch (no-notch Macs)
            } else if o.lowerBound < notchMinX {
                leftRoom = 0                              // reaches under the notch from the left
            } else if o.upperBound > notchMaxX {
                rightRoom = 0
            }
        }
        let l = leftRoom >= minUseful ? leftRoom : 0
        let r = rightRoom >= minUseful ? rightRoom : 0
        if l == 0 || r == 0 { return WingLayout(left: 0, right: 0, chin: true) }
        return WingLayout(left: l, right: r, chin: false)
    }
}
