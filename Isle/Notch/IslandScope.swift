//
//  IslandScope.swift
//
//  Which faces one island shows: all of them, as the island on the notch
//  always has, or a single face that was torn off it — dragged out of its
//  tile on Home — and lives as a floating capsule of its own.
//
//  The main island leaves a torn face out (`NotchViewModel.tornFaces`): no
//  tile, no swipe to it, and its part of the closed pill goes with it. The
//  torn island shows that face and nothing else: no Home, no toasts, and no
//  alert opens it, since a Claude alert belongs to the island with Claude's
//  face. Put back on the notch, or on the main island wherever that is, it
//  merges and the face has its tile again.
//
//  Kept free of AppKit and SwiftUI, as `IslandPlacement` is, so it compiles
//  on its own for scripts (scripts/test-island-placement.sh).
//

import CoreGraphics

enum IslandScope: Hashable {
    /// Every face that hasn't been torn off.
    case main
    /// One face, on its own.
    case face(IsleTab)

    var face: IsleTab? {
        if case .face(let tab) = self { return tab }
        return nil
    }

    var isMain: Bool { self == .main }

    /// The faces that can be torn off. Only ones with something of their own
    /// to say in a closed capsule: Music has its cover, title and waveform.
    static let tearable: Set<IsleTab> = [.music]

    /// Whether `tab` may be off on its own, given every face on offer
    /// (`offered`, torn ones included). There has to be another face left
    /// for the main island. The shelf doesn't count: it goes when it's
    /// emptied, and would leave an island with no face at all.
    static func canTear(_ tab: IsleTab, offered: [IsleTab]) -> Bool {
        tearable.contains(tab) && offered.contains(tab)
            && offered.contains { $0 != tab && $0 != .shelf }
    }

    /// The name a torn face's place is remembered by, for a display's own
    /// `key` (`AppSettings.islandOffsets`). The main island's is the
    /// display's alone, as it has always been.
    func placeKey(display key: String) -> String {
        guard let face else { return key }
        return "\(key)|\(face.rawValue)"
    }
}

/// Which of several islands on one screen the pointer is dealing with. With
/// one island a screen it was that screen's; with a torn face beside it, it
/// has to be asked.
enum IslandPick {
    struct Candidate {
        /// Where the island is drawn.
        var drawn: CGRect
        /// The zones of the hover rule (`NotchWindowController.hoverZones`).
        var open: CGRect
        var stayOpen: CGRect
        /// The pointer has it open.
        var hovering: Bool
        var torn: Bool
    }

    /// The index of the island a pointer at `point` is on, or the nearest
    /// when it's on none (which only the swell reads). An island the pointer
    /// has open keeps it for as long as it would stay open, so one lying
    /// under the panel's edge can't take the pointer from it. Then the
    /// island it's over; where two overlap, the torn one, which is the
    /// smaller and the one that was put there.
    static func index(at point: CGPoint, among islands: [Candidate]) -> Int? {
        if let held = islands.firstIndex(where: { $0.hovering && $0.stayOpen.contains(point) }) { return held }
        let over = islands.indices.filter { islands[$0].open.contains(point) }
        if let torn = over.first(where: { islands[$0].torn }) { return torn }
        if let first = over.first { return first }
        return islands.indices.min { distance(point, islands[$0].drawn) < distance(point, islands[$1].drawn) }
    }

    private static func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }
}
