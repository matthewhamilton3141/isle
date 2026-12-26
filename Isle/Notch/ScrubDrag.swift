//
//  ScrubDrag.swift
//
//  When a press on the playbar moves the song. Only a drag along it does:
//  past a few points, and more sideways than up or down. A click used to
//  seek too, and it was too easy to do by accident (Matthew, 24 Dec: "i
//  often accidentally click on the playbar and adjust the time in the
//  song"). A press held on the bar stays the bar's (`OwnPress.swift`).
//
//  The release that ends a press the island took from elsewhere comes from
//  far below the window (`NotchWindow.cancellingRelease`): by the same rule
//  that's no drag along the bar either.
//
//  Free of SwiftUI, so it runs in scripts/test-island-placement.sh.
//

import CoreGraphics

struct ScrubDrag {
    private enum Phase { case undecided, scrubbing, refused }
    private var phase: Phase = .undecided

    /// The pointer is `translation` from the press and `x` along a bar
    /// `width` wide. Where in the song that is, 0 to 1, or nil while the
    /// press isn't a scrub.
    mutating func moved(_ translation: CGSize, x: CGFloat, width: CGFloat) -> Double? {
        guard width > 0 else { return nil }
        if phase == .undecided, hypot(translation.width, translation.height) > IslandHold.slop {
            // Decided once: a scrub may wander off the bar, and a press that
            // set off up or down was never one.
            phase = abs(translation.width) > abs(translation.height) ? .scrubbing : .refused
        }
        guard phase == .scrubbing else { return nil }
        return Double(min(max(0, x / width), 1))
    }

    /// The press ended. Whether it was a scrub, to be sent to the player.
    mutating func ended() -> Bool {
        defer { phase = .undecided }
        return phase == .scrubbing
    }
}
