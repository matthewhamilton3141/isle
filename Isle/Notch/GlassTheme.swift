//
//  GlassTheme.swift
//
//  Two glass backgrounds beside Prism and Mu, picked by Matthew from five
//  drafts (2026-12-26; the others, Slab, Ember and Halo, are in the history
//  of this file).
//
//  Each is a `Look` (how much of what's behind is let through) and two
//  layers of light: one in the pane, one on the rim
//  (GlassTheme+SwiftUI.swift). They share what he had settled already: dark
//  toward the camera, nothing with an edge or a line across the pane, white
//  text readable over a white window.
//

import CoreGraphics

enum GlassTheme: String, CaseIterable {
    /// Coloured through and through, in the cover's colours.
    case stained
    /// Black at the notch, dissolving to bare glass at the bottom.
    case ink

    var look: IslandPrism.Look {
        var look = IslandPrism.Look.mu
        look.theme = self
        // Mu's light from below isn't drawn: each has its own, or none.
        look.gloss = 0
        switch self {
        case .stained: look.cap = 0.26; look.capStrength = 0.86
        case .ink: look.edgeTint = 0.04; look.bottomCornerRadius = 30
        }
        return look
    }

    /// How dark the glass is at the very top, and how far down it's clear.
    var dusk: (depth: Double, reach: Double) {
        switch self {
        case .stained: return (0.70, 0.85)
        case .ink: return (0.97, 1.0)
        }
    }
}
