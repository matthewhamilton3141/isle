//
//  GlassDraft.swift
//
//  Five drafts of a glass background, side by side with Prism and Mu, for
//  Matthew to pick from. What isn't picked is deleted, this file with it.
//
//  Each is a `Look` (how much of what's behind is let through) and two
//  layers of light: one in the pane, one on the rim
//  (GlassDraft+SwiftUI.swift). They share what he has settled already: dark
//  toward the camera, light from the bottom, nothing with an edge or a line
//  across the pane, white text readable over a white window.
//

import CoreGraphics

enum GlassDraft: String, CaseIterable {
    /// A thick block: a second lens inside the first, so there is a real
    /// bevel between them that bends what's behind.
    case slab
    /// Coloured through and through, in the cover's colours.
    case stained
    /// Black at the notch, dissolving to bare glass at the bottom.
    case ink
    /// Smoked, and lit from underneath in the cover's colours.
    case ember
    /// Clear, with a rim that changes colour round it, as a film does.
    case halo

    var look: IslandPrism.Look {
        var look = IslandPrism.Look.mu
        look.draft = self
        switch self {
        case .slab: look.cap = 0.32; look.lip = 10; look.sideLip = 10; look.rim = 12; look.bottomCornerRadius = 32
        case .stained: look.cap = 0.26; look.capStrength = 0.86
        case .ink: look.cap = 0.30; look.edgeTint = 0.04; look.bottomCornerRadius = 30
        case .ember: look.cap = 0.16; look.capStrength = 0.92
        case .halo: look.cap = 0.32
        }
        return look
    }

    /// How dark the glass is at the very top, and how far down it's clear.
    var dusk: (depth: Double, reach: Double) {
        switch self {
        case .slab: return (0.60, 0.70)
        case .stained: return (0.70, 0.85)
        case .ink: return (0.97, 1.0)
        case .ember: return (0.60, 0.80)
        case .halo: return (0.62, 0.74)
        }
    }
}
