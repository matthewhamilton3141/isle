//
//  HoverZone.swift
//
//  Where a pointer opens a closed island. On the island, and on the notch
//  only once it's properly in: the island's bottom edge is where another
//  app's window begins, and in a browser that's the tabs.
//
//  There used to be a 14pt lip below the island, to meet a pointer on its
//  way up. A maximised window starts a point under a 32pt notch, so the lip
//  lay over the top 13pt of its tabs, as wide as the closed island (Matthew,
//  24 Dec: "ill be trying to click a tab on my browser or like move the
//  order of tabs and the notch will open"). Now the pointer has to come
//  `depth` past the edge, so reaching a tab and running a little over it
//  opens nothing. The top of the screen stops a pointer sent to the notch on
//  purpose, so it always gets there. Nothing here waits: in the zone, it
//  opens at once.
//
//  Screen coordinates, y up. Free of AppKit, for
//  scripts/test-island-placement.sh.
//

import CoreGraphics

enum HoverZone {
    /// How far past the bottom edge of an island on its notch.
    static let depth: CGFloat = 8

    /// A pointer against the top of the screen reports the screen's own
    /// `maxY`, which `CGRect.contains` leaves out.
    static let topSlack: CGFloat = 2

    /// How far outside the island a *file drag* counts as over it: a drag is
    /// slow and deliberate, and the drop face is what it's looking for.
    static let dropLip: CGFloat = 14

    static func open(_ drawn: CGRect, floating: Bool) -> CGRect {
        guard !floating else { return drawn }
        let depth = min(depth, drawn.height / 2)
        return CGRect(x: drawn.minX, y: drawn.minY + depth, width: drawn.width, height: drawn.height - depth + topSlack)
    }

    static func drop(_ drawn: CGRect, floating: Bool) -> CGRect {
        CGRect(x: drawn.minX, y: drawn.minY - dropLip, width: drawn.width,
               height: drawn.height + dropLip + (floating ? dropLip : topSlack))
    }

    /// Whether the window takes the mouse beyond what's drawn: a little,
    /// open, for a pointer working along its edge. Closed, nothing — those
    /// points are somebody else's tabs.
    static func clickPad(open: Bool) -> CGFloat { open ? 6 : 0 }
}

/// A press that began in another app and ended over an island — a browser tab
/// let go a little high — isn't an arrival: the pointer has to leave the
/// island and come back before it opens.
struct ArrivalGate {
    private(set) var spent = false

    mutating func pressEnded(overIsland: Bool) { spent = overIsland }

    /// A move with no button held. Whether being in the zone counts.
    mutating func mayOpen(inZone: Bool) -> Bool {
        if !inZone { spent = false }
        return inZone && !spent
    }
}
