//
//  IslandPrism.swift
//
//  The numbers behind Prism (see `PanelBackground.prism`), kept free of
//  AppKit and SwiftUI so they compile on their own and can be checked
//  without an app (scripts/test-island-glass.sh):
//
//  - The lens's shape: the open panel is a lip taller than in every other
//    mode, and rounder at the bottom. The content keeps the room it has
//    everywhere else; the lip is glass with nothing on it but light.
//  - The shade: a tint the content can be read on, clearing through the
//    horizon — where the content ends and the lip begins — to all but bare
//    glass; and, on the notch, black over the camera housing that lets go
//    a short way out, following the housing's outline.
//  - The ribbon: a streak of light lying along the lip, split into a
//    fan of colours. At each point across the panel the line is lifted,
//    and the fan spread, by the music's level in one band — a crest for
//    each band, bass at the centre, treble toward the tips, mirrored — so
//    the streak is the waveform. Silent, it's a thin white line with
//    colour only at its fringes.
//  - What moves it when it isn't the music: Claude's status, as a wave, a
//    breath or a single crest.
//  - Its colours: the spectrum, or a fan made from a cover's colours or a
//    status's.
//
//  The drawing is in IslandPrism+SwiftUI.swift and PrismRibbonView.swift.
//

import CoreGraphics
import Foundation

enum IslandPrism {
    // MARK: - The lens's shape

    /// How much taller the open panel is in Prism: clear glass below the
    /// content. With the ribbon, room for it to lie in. Without
    /// (`showsRibbon`), that much bare glass was a hole under the controls
    /// (Matthew: "huge space at the bottom left from the ribbon addition"),
    /// and the lip is the walls' border carried round the bottom
    /// (`sideLip`), so the content sits in an even frame of lens. Tune here.
    static let lip: CGFloat = showsRibbon ? 34 : sideLip

    /// How much wider the open panel is in Prism, each side: with `rim`,
    /// room for a border of clear glass down both walls, so the frosted
    /// part that holds the content sits inside a frame of lens rather than
    /// running wall to wall with glass only under it. The content keeps
    /// its width. Tune here.
    static let sideLip: CGFloat = 12

    /// How far inside each wall the frost (and the scrim) begins, and the
    /// softness of that edge, in points: the walls' border of clear glass.
    static let rim: CGFloat = 17
    static let rimFeather: CGFloat = 6

    /// The open panel's bottom corners in Prism: rounder than the other
    /// modes' 22, so the lip reads as the thick edge of a lens. Less round
    /// round the shallower lip, or the corners would turn in toward the
    /// content: the radius the panel's top corners have off the notch
    /// (`IslandFloat.prismCrownRadius`), so that card is one corner all
    /// four ways round. Tune here.
    static let bottomCornerRadius: CGFloat = showsRibbon ? 38 : 32

    /// How far above the panel's top edge the lens's own top edge is put
    /// while the island is on the notch, in points, so the rim of light a
    /// lens has inside its edge is off the top of the screen and not a
    /// pale line under the bezel (`IslandGlassOutline`). Off the notch it
    /// is 0: there the panel's top edge is a lens's edge like the others.
    ///
    /// Well clear of the edge's own depth: at 6 the rim was still in view
    /// and bent; at 16 and at 40 it was gone, the two alike to the pixel.
    /// What is behind the band (the menu bar) also stops being turned
    /// upside down by the edge, and shows through faint and upright. The
    /// glass above the screen costs nothing: it is clipped. Tune here.
    static let topRise: CGFloat = 40

    /// The open panel's top-corner flare on the notch, in Prism: half the
    /// other modes' 12. A lens draws its rim of light and its bending just
    /// inside its edge, all the way round, and round the full flare that
    /// was a curved dark band in each top corner (Matthew: "weird rounding
    /// in the corners"). With none the corners were square, and he wanted
    /// "a slight rounding at the top"; at 6 he said "thats pretty good".
    /// Tune here.
    static let notchFlare: CGFloat = 6

    // MARK: - The shade

    /// Black over the glass across the panel's whole width, from its top
    /// edge to the horizon: what the glass at the side walls keeps.
    ///
    /// Light, and nearly the same from wall to wall: what keeps white text
    /// readable over a bright window is the cap (`cap`), not this. With a
    /// light shade here and a dark one behind the content (0.06 and 0.32,
    /// for a while) a bright window showed a grey soft-edged block inside
    /// white glass; with one deep shade everywhere (0.42) the colour went
    /// out of everything behind the glass. Tune here.
    static let edgeTint: Double = 0.12

    /// The lightest anything seen through the lens is brought down
    /// toward, as a grey level 0 to 1, and how much of the way
    /// (`PrismCap`). Anything darker than the cap behind the glass is left
    /// as the lens shows it. Short of all the way, so a bright window
    /// still shows through as a window, its shapes bent by the lens, and
    /// not as a flat grey card: white comes out at `capLightest`, on which
    /// white text still reads at 4.5 to 1. Tune here.
    static let cap: Double = 0.34
    static let capStrength: Double = 0.82

    /// What pure white behind the lens comes out as, under the cap.
    static var capLightest: Double { capStrength * cap + (1 - capStrength) }

    /// Black laid behind the content on top of that, inset from the walls
    /// with a soft edge, so text sits on `contentAlpha`. Slight: enough to
    /// settle the text, too little to be seen as a shape of its own inside
    /// the glass (see `edgeTint`). Tune here.
    static let scrim: Double = 0.10

    /// How much frost is laid over the lens behind the content, 0 (bare
    /// lens: what's behind is sharp) to 1 (fully frosted: the system's
    /// regular glass, `PrismFrost`).
    ///
    /// None. Regular Liquid Glass takes its lightness from what is behind
    /// it whatever colour scheme it is asked for, so over a bright page the
    /// frost turned milky: a pale soft-edged block behind the content,
    /// inside a lens that had stayed dark, with the white text on it harder
    /// to read than on the bare lens. Matthew, twice: "weird white and
    /// black background", "random white thing behind the glass thing". The
    /// price is that a document's text behind the panel is dimmed by the
    /// scrim but not blurred.
    static let frost: Double = 0

    /// How far past the camera housing the solid black runs before the
    /// ease to glass begins, in points, below it and to each side: just
    /// past the hardware's edge. The panel is meant to read as glass from
    /// there on, not as a black panel with a glass lip.
    static let bandExtra: CGFloat = 3

    /// How far out from that the black takes to let go, in points, the
    /// same below the housing as beside it and round its corners, so the
    /// fade is the housing's own outline grown. Short: the black is the
    /// camera's, and the panel either side of it and under it is glass.
    /// It used to be a bar from wall to wall as deep as the housing
    /// (Matthew: "this black line that gradients to both ends, i want it
    /// to gradient a little bit from the notch shape"). Tune here.
    ///
    /// 24, not the 32 it was first: that was judged with the black under
    /// the cap, which hid the fade's outer third over anything bright.
    /// Over the cap (`PrismNotchShade`) all of it shows, and 24 is the
    /// same fade to the eye, gone before the Claude face's wings begin.
    static let notchReach: CGFloat = 24

    /// How soon the fade lets go: its ease, raised to this. 1 is the plain
    /// ease, half gone half way out; higher keeps the dark close in to the
    /// housing and leaves only a trace toward the reach's end. At 2 over
    /// a 24pt reach the black is half gone 8.5pt out and all but gone by
    /// 17: a soft edge to the camera with a faint tail, where the plain
    /// ease over a shorter reach read as the housing drawn out of focus.
    /// Tune here.
    static let notchFalloff: Double = 2

    /// The radius of the housing's bottom corners, in points, as near as
    /// the hardware's can be told (nothing reports it). On the small side
    /// of the guess: a tighter corner than the real one only puts more
    /// solid black round it.
    static let notchCornerRadius: CGFloat = 8

    // MARK: - The band

    /// What is black across the top of the open panel on the notch.
    ///
    /// The band of the panel beside the camera has the menu bar behind it.
    /// In 1.2.0 it was a black bar from wall to wall as deep as the camera
    /// housing, its foot a fade straight across the glass. Then it was the
    /// camera's black alone (`camera`), and the menu bar showed through
    /// either side of it, faint, behind the crumb. Matthew: "i think u can
    /// bring back the black bar but like u gotta make it look better than
    /// before". Each other case is a bar from wall to wall that lets go
    /// differently (`BandLook`); all of them are drawn over the cap, as the
    /// camera's black is, and fade out with the lift: off the notch there is
    /// no menu bar to hide. Tune here.
    enum BandStyle: Int, CaseIterable {
        /// No bar: the camera's black only (`notchAlpha`), glass either side.
        case camera
        /// A straight bar as deep as the camera's black, whose foot lets go
        /// on an ease in lightness rather than in alpha, so its end isn't a
        /// line.
        case eased
        /// A shallower bar that the camera's black runs into: the foot
        /// drops round the housing in a fillet, as a drop hangs from a
        /// ledge, and lets go along that outline.
        case notched
        /// Smoked glass going to black at the top: solid only under the
        /// bezel, then a long fade with the lens showing through its lower
        /// half, its foot lifting into the walls rather than meeting them
        /// at a corner.
        case tinted
        /// `notched` with `tinted`'s ends: deepest round the camera, lifting
        /// toward each wall.
        case meniscus
        /// No bar: the camera's black spread out (`spreadAlpha`), letting go
        /// from the housing's own edge over a long, gentle ease, further
        /// along the top than down. Matthew, of `camera`: "just make the
        /// gradient spread out more, it looks basically like a solid,
        /// thicker notch at the moment".
        case spread
    }

    /// `spread`. Matthew tried `notched` live: "the bar looks horrible"; he
    /// had said that if a bar wasn't good, the gradient should spread out.
    static let bandStyle: BandStyle = .spread

    /// How a bar lets go, in points from the top of the screen.
    struct BandLook: Equatable {
        /// Solid from the top edge to here, beside the camera.
        var depth: CGFloat
        /// How far the foot takes to let go.
        var reach: CGFloat
        /// The let-go's curve: the light let through is `smootherstep`
        /// raised to this. 1 is that ease in alpha; about 3 is the same
        /// ease in lightness, which is how the eye sees a fade to black (a
        /// linear fade in alpha reads as a dark band with an edge at its
        /// end).
        var gamma: Double
        /// The radius of the fillet where the bar's foot meets the camera's
        /// black, in points; 0 is a plain union, a corner.
        var fillet: CGFloat
        /// The radius the foot turns up through at each wall, in points; 0
        /// meets the wall square.
        var wallRadius: CGFloat
    }

    static let easedLook = BandLook(depth: 34, reach: 11, gamma: 3, fillet: 8, wallRadius: 0)
    static let notchedLook = BandLook(depth: 23, reach: 14, gamma: 3, fillet: 22, wallRadius: 0)
    static let tintedLook = BandLook(depth: 20, reach: 22, gamma: 1.5, fillet: 16, wallRadius: 20)
    static let meniscusLook = BandLook(depth: 23, reach: 14, gamma: 3, fillet: 22, wallRadius: 14)

    /// The bar `bandStyle` asks for; nil for none.
    static var bandLook: BandLook? {
        switch bandStyle {
        case .camera, .spread: return nil
        case .eased: return easedLook
        case .notched: return notchedLook
        case .tinted: return tintedLook
        case .meniscus: return meniscusLook
        }
    }

    /// 6t⁵ − 15t⁴ + 10t³, clamped: an ease with no slope and no bend at
    /// either end, so neither end of a fade is a line.
    static func smootherstep(_ t: Double) -> Double {
        let u = min(max(t, 0), 1)
        return u * u * u * (u * (u * 6 - 15) + 10)
    }

    /// The bar's black `d` points outside its solid (0 or less inside).
    static func bandAlpha(distance d: CGFloat, look: BandLook) -> Double {
        if d <= 0 { return 1 }
        guard look.reach > 0, d < look.reach else { return 0 }
        return 1 - pow(smootherstep(Double(d / look.reach)), look.gamma)
    }

    /// The polynomial smooth minimum of two distances: their minimum, less
    /// a fillet of radius `k` where they are within `k` of each other.
    /// Never more than either.
    static func smoothMin(_ a: CGFloat, _ b: CGFloat, _ k: CGFloat) -> CGFloat {
        guard k > 0 else { return min(a, b) }
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k / 4
    }

    /// How far a point is outside the bar away from the camera: its depth
    /// below the solid, turned up into the wall over `wallRadius`. `u` is
    /// in from the nearer wall (the flare beside the wall counts as the
    /// wall), `y` down from the top of the screen.
    static func bandWallDistance(u: CGFloat, y: CGFloat, look: BandLook) -> CGFloat {
        let r = min(max(look.wallRadius, 0), max(look.depth, 0))
        let u = max(u, 0)
        guard r > 0, u < r else { return y - look.depth }
        let cx = r - u, cy = y - (look.depth - r)
        if cy <= 0 { return -u }
        return (cx * cx + cy * cy).squareRoot() - r
    }

    /// How far a point is outside the bar and the camera's black together,
    /// near the camera: `x` from the housing's centre line, `y` from the
    /// top of the screen. Away from the walls.
    static func bandDistance(x: CGFloat, y: CGFloat, housing: CGSize, look: BandLook) -> CGFloat {
        smoothMin(y - look.depth, notchDistance(x: x, y: y, housing: housing), look.fillet)
    }

    /// How deep the bar is drawn, from the top of the screen: past this it
    /// is clear, beside the camera.
    static func bandHeight(_ look: BandLook) -> CGFloat {
        max(look.depth, 0) + look.reach
    }

    /// The bar away from the camera and the walls: alpha by row, top down,
    /// over `bandHeight` at `scale` pixels per point, sampled at pixel
    /// centres. One pixel wide; drawn stretched across the panel.
    static func bandColumn(look: BandLook, scale: CGFloat) -> (width: Int, height: Int, alpha: [UInt8]) {
        let h = max(Int((bandHeight(look) * scale).rounded(.up)), 1)
        let alpha = (0..<h).map { row -> UInt8 in
            let y = (CGFloat(row) + 0.5) / scale
            return UInt8((bandAlpha(distance: y - look.depth, look: look) * 255).rounded())
        }
        return (1, h, alpha)
    }

    /// The bar's left end, `wallInset` (the flare) plus `wallRadius` wide,
    /// `bandHeight` deep, at `scale`; the right end is its mirror image.
    static func bandEnd(look: BandLook, wallInset: CGFloat, scale: CGFloat) -> (width: Int, height: Int, alpha: [UInt8]) {
        let w = max(Int(((wallInset + max(look.wallRadius, 0)) * scale).rounded(.up)), 1)
        let h = max(Int((bandHeight(look) * scale).rounded(.up)), 1)
        var alpha = [UInt8](repeating: 0, count: w * h)
        for row in 0..<h {
            let y = (CGFloat(row) + 0.5) / scale
            for col in 0..<w {
                let u = (CGFloat(col) + 0.5) / scale - wallInset
                alpha[row * w + col] = UInt8((bandAlpha(distance: bandWallDistance(u: u, y: y, look: look), look: look) * 255).rounded())
            }
        }
        return (w, h, alpha)
    }

    /// The box round the camera where the bar and the camera's black differ
    /// from the bar alone, anchored top-centre on the housing.
    static func bandNotchExtent(housing: CGSize, look: BandLook) -> CGSize {
        let out = bandExtra + look.reach + max(look.fillet, 0)
        return CGSize(
            width: housing.width + 2 * out,
            height: max(housing.height + bandExtra + look.reach, bandHeight(look)) + max(look.fillet, 0)
        )
    }

    /// The black to lay over the bar round the camera, so that together
    /// they are `bandDistance`'s black: what the bar alone leaves to make
    /// up, `1 − (1 − together) / (1 − bar)`, at `scale` over
    /// `bandNotchExtent`. 0 wherever the bar is already solid or the camera
    /// adds nothing, so its edges meet the bar with no seam.
    static func bandNotchMask(housing: CGSize, look: BandLook, scale: CGFloat) -> (width: Int, height: Int, alpha: [UInt8]) {
        let extent = bandNotchExtent(housing: housing, look: look)
        let w = max(Int((extent.width * scale).rounded(.up)), 1)
        let h = max(Int((extent.height * scale).rounded(.up)), 1)
        var alpha = [UInt8](repeating: 0, count: w * h)
        for row in 0..<h {
            let y = (CGFloat(row) + 0.5) / scale
            let bar = bandAlpha(distance: y - look.depth, look: look)
            guard bar < 1 - 1e-6 else { continue }
            for col in 0..<w {
                let x = (CGFloat(col) + 0.5) / scale - extent.width / 2
                let together = bandAlpha(distance: bandDistance(x: x, y: y, housing: housing, look: look), look: look)
                let extra = max(0, 1 - (1 - together) / (1 - bar))
                alpha[row * w + col] = UInt8((extra * 255).rounded())
            }
        }
        return (w, h, alpha)
    }

    // MARK: - The camera's black, spread (`BandStyle.spread`)

    /// How far past the housing the black is solid, in points: none to the
    /// sides, where the cutout's edge is where the safe area says, and a
    /// point below it, where the cutout reaches about a point past the
    /// band. The fade's own start is all but black for its first points
    /// besides. Tune here.
    static let spreadSide: CGFloat = 0
    static let spreadFoot: CGFloat = 1

    /// How far the black takes to let go, in points: along the top, out
    /// from the housing's sides, and down from its foot; round its corners,
    /// the ellipse between the two. Further along than down, so it spreads
    /// along the top edge more than it hangs into the content. Tune here.
    /// Was 120 and 40; Matthew, 2026-11-13: "make the gradient from the
    /// notch a little shorter"; 90 and 30 until 2026-12-25, when he asked
    /// for it smaller again, "by like 5px".
    static let spreadAcross: CGFloat = 85
    static let spreadDown: CGFloat = 25

    /// The let-go's shape: the lightness rises from the housing's edge as
    /// `1 − (1 − t)^spreadEase`, steepest at the edge and flat where it
    /// ends, so it reads as a gradient coming off the camera rather than a
    /// black shape with a soft rim, and has no line where it ends. The
    /// light let through is that lightness cubed (`spreadLightness`), how
    /// lightness is seen. Tune here. `spreadLightness` was 2.5, which held
    /// the black near solid for the first fifth of the reach; Matthew,
    /// 2026-11-13: "make the gradient like go through faster", so it lets
    /// go sooner (72% black a fifth of the way out, was 88%).
    static let spreadEase: Double = 2.5
    static let spreadLightness: Double = 1.5

    /// The spread black at a point: `x` from the housing's centre line, `y`
    /// from the top of the screen.
    static func spreadAlpha(x: CGFloat, y: CGFloat, housing: CGSize, look: Look = .prism) -> Double {
        let spreadAcross = look.spreadAcross, spreadDown = look.spreadDown
        let half = housing.width / 2 + spreadSide
        let foot = housing.height + spreadFoot
        let r = max(min(notchCornerRadius, half, foot), 0)
        let qx = abs(x) - (half - r), qy = y - (foot - r)
        let d: CGFloat, reach: CGFloat
        if qx <= 0 {
            d = qy - r; reach = spreadDown
        } else if qy <= 0 {
            d = qx - r; reach = spreadAcross
        } else {
            let len = (qx * qx + qy * qy).squareRoot()
            d = len - r
            let c = qx / len / max(spreadAcross, 0.001), s = qy / len / max(spreadDown, 0.001)
            reach = 1 / (c * c + s * s).squareRoot()
        }
        if d <= 0 { return 1 }
        guard reach > 0, d < reach else { return 0 }
        let t = Double(d / reach)
        let lightness = 1 - pow(1 - t, spreadEase)
        return 1 - pow(lightness, spreadLightness)
    }

    /// The box the spread black occupies, anchored top-centre on the
    /// housing.
    static func spreadExtent(housing: CGSize, look: Look = .prism) -> CGSize {
        CGSize(width: housing.width + 2 * (spreadSide + look.spreadAcross),
               height: housing.height + spreadFoot + look.spreadDown)
    }

    /// `spreadAlpha` over its extent at `scale`, as `notchMask` is.
    static func spreadMask(housing: CGSize, scale: CGFloat, look: Look = .prism) -> (width: Int, height: Int, alpha: [UInt8]) {
        let extent = spreadExtent(housing: housing, look: look)
        let w = max(Int((extent.width * scale).rounded(.up)), 1)
        let h = max(Int((extent.height * scale).rounded(.up)), 1)
        var alpha = [UInt8](repeating: 0, count: w * h)
        for row in 0..<h {
            let y = (CGFloat(row) + 0.5) / scale
            for col in 0..<w {
                let x = (CGFloat(col) + 0.5) / scale - extent.width / 2
                alpha[row * w + col] = UInt8((spreadAlpha(x: x, y: y, housing: housing, look: look) * 255).rounded())
            }
        }
        return (w, h, alpha)
    }

    /// Which way the ribbon is drawn.
    enum RibbonStyle {
        /// Light: a streak split into a fan of colours.
        case light
        /// Glass: the waveform as three thin sheets of it, overlapping and
        /// swaying across one another like a twisted ribbon — each clear
        /// and dark through its middle, its colours gathered along its
        /// edges the way a film of oil carries them, a hairline of light
        /// on each edge, and a glow under the whole where the light comes
        /// out.
        case crystal
        /// A ribbon of light, twisted along its length and seen from the
        /// side: where it faces you it is a wide bright lobe, where it
        /// turns edge-on it draws to a point, and the lobes cross. One
        /// edge of each lobe is crisp, with a thin fringe of colour, and
        /// the other melts away; a soft bloom lies round the whole.
        ///
        /// It is a waveform, in three layers that travel. The bass, the
        /// mids and the treble each have a ribbon of their own, in their
        /// own part of the fan's colours (the bass its first, the treble
        /// its last), laid over one another so their light adds where they
        /// overlap. Each is the last couple of seconds of its part of the
        /// music, the newest at the right end, moving left: a burst of
        /// sound is a lobe that comes in at the right as tall as the burst
        /// was loud, and shrinks as it crosses, gone before it reaches the
        /// left end. A layer turns edge-on in the dip between two bursts
        /// and shows its other face for the next, so its lobes alternate
        /// and cross (`TwistTrace`). The layers cross at different speeds,
        /// the treble quickest, so they slide over one another. Silent,
        /// there is nothing to carry and the ribbon is a line. With Reduce
        /// Motion nothing travels: each layer stands still as its own
        /// lobe, bass at the centre, mids either side, treble beyond.
        case twist
        /// Glasswave's wave, without its orb (PrismWave.swift): three
        /// ribbons of light, bass, mids and treble, each the space between
        /// two travelling sine curves, bright along one edge and falling
        /// off toward the other, twisting where the curves cross, pointed
        /// at both ends. The light is drawn once for each of eight
        /// colours, a hair apart, which puts a fringe of colour on every
        /// edge. Each ribbon stands as tall as its part of the music, on a
        /// loose spring, so a hit overshoots and settles; louder sound
        /// travels faster. Each takes its layer's part of the fan's
        /// colours, as the twist's layers do. Silent, it closes to a thin
        /// still streak.
        case wave
    }

    static let ribbonStyle: RibbonStyle = .wave

    /// Whether the lip has the ribbon in it at all. Off: Matthew asked for
    /// the waveform back in its place ("instead of the ribbon, bring back
    /// the waveform, but make it like liquid glass or glow as well"), so
    /// the lip is bare glass and the bars are back in the Music face's
    /// corner. (The lit-glass bars he tried and didn't like: "just do
    /// normal colours".) The ribbon is all still here, one word away.
    static let showsRibbon = false

    /// The twist's half-width where it is full face-on, in points. Edge-on
    /// it still shows a sliver (a tenth of its width, in the shader), which
    /// is the line a silent ribbon rests as. Tune here.
    static let twistFull: Double = 12.5

    /// How wide each lobe is, as a Gaussian's width in lobe spacings: such
    /// that two neighbours at the same level cancel half way between them,
    /// which is where the ribbon turns edge-on and crosses.
    static let twistLobe: Double = 0.42

    /// The bands as the twist's three lobes — bass, mids, treble — each
    /// the louder of a pair of bands, so a kick in either low band fills
    /// the centre lobe. Fewer bands than six fold the same way.
    static func twistGroups(_ bands: [Double]) -> [Double] {
        func band(_ k: Int) -> Double { k < bands.count ? min(max(bands[k], 0), 1) : 0 }
        return [max(band(0), band(1)), max(band(2), band(3)), max(band(4), band(5))]
    }

    /// How far the ribbon is turned to face you at `u`, -1...1: positive
    /// its near face, negative its far one; 0 is edge-on. Each lobe is its
    /// group's level (lifted, as every level is), the centre lobe on the
    /// near face and each one out on the other face from the last,
    /// mirrored about the centre.
    static func twistFacing(at u: Double, bands: [Double]) -> Double {
        let groups = twistGroups(bands)
        let p = mirrored(u) / bandSpan * Double(groups.count - 1)
        var sum = 0.0
        for (g, level) in groups.enumerated() {
            let d = (p - Double(g)) / twistLobe
            sum += (g % 2 == 0 ? 1 : -1) * pow(level, levelGamma) * exp(-d * d / 2)
        }
        return min(max(sum, -1), 1)
    }

    /// How many seconds of the music each layer holds from its right end
    /// to its left — how long a burst takes to cross — bass, mids, treble.
    /// Different, so the layers slide over one another. Tune here.
    static let twistWindows: [Double] = [2.6, 2.1, 1.7]

    /// How loud each layer's part of the music is, 0...1: bass, mids,
    /// treble, each lifted as every level is.
    static func twistLayerEnergy(_ bands: [Double]) -> [Double] {
        twistGroups(bands).map { pow($0, levelGamma) }
    }

    /// How much of its size a travelling lobe has at `u` (0 the ribbon's
    /// left end, 1 its right): nothing at the right tip where it comes in,
    /// full a little way in, then shrinking all the way across, and gone
    /// `travelGone` of the way from the left end. Tune here.
    static func travelEnvelope(_ u: Double) -> Double {
        let x = min(max(u, 0), 1)
        let enter = IslandGlass.smoothstep(1, 1 - travelEnter, x)
        let shrink = pow(min(max((x - travelGone) / (1 - travelEnter - travelGone), 0), 1), travelShrink)
        return enter * shrink
    }

    static let travelEnter: Double = 0.12
    static let travelGone: Double = 0.07
    static let travelShrink: Double = 1.15

    /// The three layers standing still, for Reduce Motion and the fixed
    /// renders: how far each is turned at `u`, each its own lobe of
    /// `twistFacing` (they sum to it).
    static func twistLayers(at u: Double, bands: [Double]) -> [Double] {
        let groups = twistGroups(bands)
        let p = mirrored(u) / bandSpan * Double(groups.count - 1)
        return groups.enumerated().map { g, level in
            let d = (p - Double(g)) / twistLobe
            return (g % 2 == 0 ? 1 : -1) * pow(level, levelGamma) * exp(-d * d / 2)
        }
    }

    /// The twist's profile for the drawing: how far each of the three
    /// layers is turned at each column, left to right, and the ribbon's
    /// own half-width there in points. Travelling, the width shrinks
    /// leftward (`travelEnvelope`); standing, it is the ribbon's taper.
    static func profile(layers: [[Double]], travelling: Bool) -> (layers: [[Float]], width: [Float]) {
        var out = [[Float]](repeating: [Float](repeating: 0, count: ribbonColumns), count: 3)
        var width = [Float](repeating: 0, count: ribbonColumns)
        for k in 0..<ribbonColumns {
            let u = Double(k) / Double(ribbonColumns - 1)
            width[k] = Float(twistFull * (travelling ? travelEnvelope(u) : taper(u)))
            for g in 0..<3 where g < layers.count && k < layers[g].count {
                out[g][k] = Float(min(max(layers[g][k], -1), 1))
            }
        }
        return (out, width)
    }

    /// Turns how loud the music is, moment by moment, into how far the
    /// ribbon is turned to face you at the point being written (-1...1,
    /// signed by the face showing).
    ///
    /// A burst is how far the music stands above its own recent quiet: a
    /// floor drops to the level the moment the level is under it and
    /// climbs back toward it only slowly, so it sits in the dips between
    /// beats, a little higher each time, and the burst is what's above it.
    /// The next dip comes down to meet it, so the burst goes to nothing in
    /// each dip even when the music never does, which is where the ribbon
    /// is edge-on; and each time it does, the next burst is given the
    /// other face. A held note with no dips in it thins away to a line
    /// over a few seconds: a waveform shows change.
    struct TwistTrace {
        /// The music's recent quiet.
        var floor = 0.0
        /// The face the current burst shows: 1 near, -1 far.
        var face = 1.0
        /// A burst is under way.
        var open = false

        mutating func step(_ energy: Double, dt: Double) -> Double {
            let e = min(max(energy, 0), 1)
            if e <= floor {
                floor = e
            } else if dt > 0 {
                floor += (e - floor) * (1 - exp(-dt / IslandPrism.twistFloorRise))
            }
            let burst = max(e - floor - IslandPrism.twistGate, 0) * IslandPrism.twistGain
            if burst > 0 {
                open = true
            } else if open {
                // The dip after a burst: edge-on, and over to the other face.
                open = false
                face = -face
            }
            return face * min(burst, 1)
        }
    }

    /// How slowly the floor climbs (a time constant, in seconds), the
    /// least that counts as a burst, and how much a burst is scaled up to
    /// fill the ribbon. Tune here.
    static let twistFloorRise: Double = 1.6
    static let twistGate: Double = 0.012
    static let twistGain: Double = 1.6

    /// The ribbon's own half-width at `u`, in points: what a lobe there
    /// would show if it were turned fully face-on.
    static func twistWidth(at u: Double) -> Double {
        taper(u) * twistFull
    }

    /// What shows of the ribbon at `u`, signed like `twistFacing`, in
    /// points: its width times how far it is turned.
    static func twistShown(at u: Double, bands: [Double]) -> Double {
        twistFacing(at: u, bands: bands) * twistWidth(at: u)
    }

    /// Black left over the lip: a little clearer than the walls, so the
    /// glass lightens toward its bottom edge. Under the ribbon, not over
    /// it; the ribbon has its own bed of shade (`ribbonBed`) besides.
    /// Tune here.
    static let lipTint: Double = 0.08

    /// The horizon: how many points the shade takes to clear from the
    /// content's tint to the lip's, centred on the line where the content's
    /// bottom inset ends and the lip begins.
    static let horizonFeather: CGFloat = 18

    /// Black over the glass where the content sits: the shade and the
    /// scrim composited.
    static var contentAlpha: Double { IslandGlass.over(edgeTint, scrim) }

    /// The shade's black at `y` points from the top of a panel `height`
    /// tall (lip included), away from the camera and without the scrim:
    /// `edgeTint` from the top edge, held to the horizon, and cleared to
    /// `lipTint` across it.
    static func shadeAlpha(y: CGFloat, height: CGFloat) -> Double {
        let horizonTop = height - lip - horizonFeather / 2
        let horizonBottom = height - lip + horizonFeather / 2
        if y >= horizonBottom { return lipTint }
        guard y > horizonTop else { return edgeTint }
        let t = Double((y - horizonTop) / horizonFeather)
        return edgeTint + (lipTint - edgeTint) * IslandGlass.ease(t)
    }

    /// How far a point is outside the black that is solid over the camera
    /// housing, in points; 0 or less inside it. The solid is the housing
    /// grown by `bandExtra` to each side and below, its bottom corners
    /// rounded to match, and has no top: the housing hangs from the top of
    /// the screen. `x` is from the housing's centre line, `y` from the top
    /// of the screen.
    static func notchDistance(x: CGFloat, y: CGFloat, housing: CGSize) -> CGFloat {
        let half = housing.width / 2 + bandExtra
        let foot = housing.height + bandExtra
        let r = min(notchCornerRadius + bandExtra, half, foot)
        // From the centre of the corner's arc: beside it, under it, or
        // round it.
        let qx = abs(x) - (half - r), qy = y - (foot - r)
        if qx <= 0 { return qy - r }
        if qy <= 0 { return qx - r }
        return (qx * qx + qy * qy).squareRoot() - r
    }

    /// The black over the camera housing at a point (`notchDistance`'s):
    /// 1 over the housing and `bandExtra` round it, then eased away over
    /// `notchReach`, with no slope where it leaves the solid or where it
    /// ends, so neither is an edge.
    static func notchAlpha(x: CGFloat, y: CGFloat, housing: CGSize) -> Double {
        let d = notchDistance(x: x, y: y, housing: housing)
        if d <= 0 { return 1 }
        guard notchReach > 0, d < notchReach else { return 0 }
        return pow(1 - IslandGlass.ease(Double(d / notchReach)), notchFalloff)
    }

    /// The box the black over the housing occupies, anchored top-centre on
    /// the housing: past it there is none.
    static func notchExtent(housing: CGSize) -> CGSize {
        CGSize(
            width: housing.width + 2 * (bandExtra + notchReach),
            height: housing.height + bandExtra + notchReach
        )
    }

    /// `notchAlpha` sampled over its extent at `scale` pixels per point:
    /// row major from the top, one 0...255 alpha per pixel, sampled at
    /// pixel centres.
    static func notchMask(housing: CGSize, scale: CGFloat) -> (width: Int, height: Int, alpha: [UInt8]) {
        let extent = notchExtent(housing: housing)
        let w = max(Int((extent.width * scale).rounded(.up)), 1)
        let h = max(Int((extent.height * scale).rounded(.up)), 1)
        var alpha = [UInt8](repeating: 0, count: w * h)
        for row in 0..<h {
            let y = (CGFloat(row) + 0.5) / scale
            for col in 0..<w {
                let x = (CGFloat(col) + 0.5) / scale - extent.width / 2
                alpha[row * w + col] = UInt8((notchAlpha(x: x, y: y, housing: housing) * 255).rounded())
            }
        }
        return (w, h, alpha)
    }

    /// The horizon as (location, alpha) stops, top to bottom.
    static func horizonStops(_ look: Look = .prism) -> [(location: Double, alpha: Double)] {
        let n = 8
        return (0...n).map {
            let t = Double($0) / Double(n)
            return (t, look.edgeTint + (look.lipTint - look.edgeTint) * IslandGlass.ease(t))
        }
    }

    // MARK: - The ribbon

    /// The strip the ribbon is drawn in, measured up from the panel's
    /// bottom edge: the lip, and room above it for a loud band's crest to
    /// rise behind the content's bottom inset.
    static let ribbonStrip: CGFloat = 58

    /// The ribbon's line at rest, in points above the panel's bottom edge:
    /// the lip's middle, where the lens is at its clearest and the rim's
    /// own highlight doesn't crowd it.
    static let ribbonCentre: CGFloat = 17

    /// How far in from the glass's side walls the ribbon's tips sit.
    static let ribbonInset: CGFloat = 58

    /// How far a full level lifts the line off its rest, in points: the
    /// line is the waveform, a crest for each band, and the fan below is
    /// what rides on it. Tune here.
    static let fullLift: Double = 12

    /// The fan at rest and at a full level, in points either side of the
    /// line: the spectrum's first colour at the top of it, its last at the
    /// bottom. At rest the colours all but coincide and the streak is
    /// white; a loud band spreads them. Tune here.
    static let restSpread: Double = 1.1
    static let fullSpread: Double = 8.5

    /// Each colour's own softness, as a Gaussian's width in points: at
    /// rest, and what a point of spread adds.
    static let restSigma: Double = 1.05
    static let sigmaPerSpread: Double = 0.2

    /// The streak's brightness at rest, as a fraction of its brightness at
    /// a full level: a lens catching a little light, not a lamp. Tune here.
    static let restGlow: Double = 0.5

    /// How much of its own light the ribbon covers what's under it with, 0
    /// (pure added light, invisible over white) to 1, and the shade it
    /// lies on at full brightness, as black's alpha. Tune here.
    static let ribbonCover: Double = 1.0
    static let ribbonBed: Double = 0.7

    /// How many points across the panel the profile is sampled at for the
    /// drawing. The shader interpolates between them.
    static let ribbonColumns = 96

    /// How much of the way from the centre to a tip the bands are laid
    /// over: bass at the centre, the top band here, and the rest of the
    /// way out only the taper. Well short of the tip, so the top bands
    /// crest where the streak is still near its full strength rather than
    /// in its point.
    static let bandSpan: Double = 0.74

    /// How wide each band's crest is, as a Gaussian's width in band
    /// spacings. Narrower than the spacing, so neighbouring bands are
    /// separate crests with a dip between them and each moves on its own;
    /// laid edge to edge they ran together into one slow swell. Tune here.
    static let crestWidth: Double = 0.46

    /// A level's shape before it is drawn: quiet bands are lifted (the
    /// capture's levels are scaled for bars an island tall, and a ribbon a
    /// few points deep needs more of the low end). Tune here.
    static let levelGamma: Double = 0.72

    /// 0 at the ribbon's centre, 1 at either tip, for `u` 0...1 across it.
    static func mirrored(_ u: Double) -> Double {
        abs(2 * min(max(u, 0), 1) - 1)
    }

    /// The streak's taper: 1 at the centre, 0 at the tips — full for most
    /// of its length and drawn to a point.
    static func taper(_ u: Double) -> Double {
        let m = mirrored(u)
        return pow(1 - pow(m, 4), 1.3)
    }

    /// The level at `u` across the ribbon, from `bands` (0...1 each, bass
    /// first): a crest for each band, laid from the centre outward and
    /// mirrored, the highest of them at each point (their soft maximum, so
    /// the dips between crests have no corner). No bands is silence.
    static func level(at u: Double, bands: [Double], crest: Double = crestWidth) -> Double {
        guard !bands.isEmpty else { return 0 }
        let p = mirrored(u) / bandSpan * Double(max(bands.count - 1, 1))
        // Sum of the fourth powers, fourth-rooted: near the maximum where
        // one crest dominates, smooth where two meet.
        var sum = 0.0
        for (i, band) in bands.enumerated() {
            let d = (p - Double(i)) / crest
            let crest = pow(min(max(band, 0), 1), levelGamma) * exp(-d * d / 2)
            sum += crest * crest * crest * crest
        }
        return min(pow(sum, 0.25), 1)
    }

    /// Which way the waveform goes from its resting line.
    enum RibbonShape {
        /// Crests rise: the line is lifted by the level, the fan on it.
        case up
        /// Both ways at once: the line stays put and the fan opens above
        /// and below it by the level, a waveform's mirrored outline.
        case mirrored
        /// Both ways in turn: the line snakes, one band's crest above the
        /// rest line and the next band's below.
        case snake
    }

    static let ribbonShape: RibbonShape = .mirrored

    /// The mirrored shape's fan at a full level, and the snake's lift and
    /// fan, in points. Each keeps a full crest inside the lip.
    static let mirroredSpread: Double = 11
    static let snakeLift: Double = 9
    static let snakeSpread: Double = 4.5

    /// The level at `u` with each band's crest counted up or down in turn
    /// (the centre band up), for the snake: -1...1.
    static func signedLevel(at u: Double, bands: [Double]) -> Double {
        guard !bands.isEmpty else { return 0 }
        let p = mirrored(u) / bandSpan * Double(max(bands.count - 1, 1))
        var sum = 0.0
        for (i, band) in bands.enumerated() {
            let d = (p - Double(i)) / crestWidth
            sum += (i % 2 == 0 ? 1 : -1) * pow(min(max(band, 0), 1), levelGamma) * exp(-d * d / 2)
        }
        return min(max(sum, -1), 1)
    }

    /// How far the line is lifted off its rest at `u`, in points.
    static func lift(at u: Double, bands: [Double]) -> Double {
        // The twist doesn't lift: this is what shows of it, signed by
        // the face showing.
        if ribbonStyle == .twist { return twistShown(at: u, bands: bands) }
        // The crystal doesn't lift: this is its sheets' sway instead.
        if ribbonStyle == .crystal { return taper(u) * crystalSway * signedLevel(at: u, bands: bands) }
        switch ribbonShape {
        case .up: return taper(u) * fullLift * level(at: u, bands: bands)
        case .mirrored: return 0
        case .snake: return taper(u) * snakeLift * signedLevel(at: u, bands: bands)
        }
    }

    /// The fan's half-height at `u`, in points.
    static func spread(at u: Double, bands: [Double]) -> Double {
        // The twist's own width; how much of it shows is `lift`.
        if ribbonStyle == .twist { return twistWidth(at: u) }
        var full: Double
        switch ribbonShape {
        case .up: full = fullSpread
        case .mirrored: full = mirroredSpread
        case .snake: full = snakeSpread
        }
        // The crystal is always the mirrored outline: sheets of glass
        // opening above and below the line.
        if ribbonStyle == .crystal { full = mirroredSpread }
        let rest = ribbonStyle == .crystal ? crystalRest : restSpread
        return taper(u) * (rest + (full - rest) * level(at: u, bands: bands))
    }

    /// The crystal's half-thickness at rest, in points: a slim rod of
    /// glass, where the light style rests as a hairline.
    static let crystalRest: Double = 2.3

    /// How far the crystal's sheets sway apart at a full level, in points:
    /// one up and one down, by turns from band to band, so their edges
    /// cross and the ribbon looks twisted rather than stacked.
    static let crystalSway: Double = 3

    /// The streak's brightness at `u`, 0...1.
    static func glow(at u: Double, bands: [Double]) -> Double {
        let shown = ribbonStyle == .twist ? abs(twistFacing(at: u, bands: bands)) : level(at: u, bands: bands)
        let lift = min(shown * 1.25, 1)
        return pow(taper(u), 0.6) * (restGlow + (1 - restGlow) * lift)
    }

    /// The profile the drawing takes: the line's lift, the fan's spread
    /// and the brightness at `ribbonColumns` points across the ribbon.
    static func profile(bands: [Double]) -> (lift: [Float], spread: [Float], glow: [Float]) {
        var l = [Float](repeating: 0, count: ribbonColumns)
        var s = [Float](repeating: 0, count: ribbonColumns)
        var g = [Float](repeating: 0, count: ribbonColumns)
        for k in 0..<ribbonColumns {
            let u = Double(k) / Double(ribbonColumns - 1)
            l[k] = Float(lift(at: u, bands: bands))
            s[k] = Float(spread(at: u, bands: bands))
            g[k] = Float(glow(at: u, bands: bands))
        }
        return (l, s, g)
    }

    // MARK: - The ribbon's motion

    /// How fast a band follows the music up and lets go of it, as time
    /// constants in seconds. The capture publishes about thirty levels a
    /// second, already smoothed for six bars; this only carries them
    /// between publishes at the display's rate, so it is quick — any
    /// slower and a beat reads as a swell. Tune here.
    static let attack: Double = 0.028
    static let release: Double = 0.095

    /// A band's next value, `dt` seconds on, on its way to `target`.
    static func follow(_ value: Double, toward target: Double, dt: Double) -> Double {
        let tau = target > value ? attack : release
        guard dt > 0, tau > 0 else { return value }
        return value + (target - value) * (1 - exp(-dt / tau))
    }

    /// Closer than this to their targets, the bands are there: the ribbon
    /// stops drawing until something changes.
    static let settled: Double = 0.002

    /// What moves the ribbon.
    enum Motion: Equatable {
        /// The music: the capture's levels, or the bars' own pattern when
        /// the waveform is set to Animated.
        case music
        /// Claude is working: a low wave running from the centre out to
        /// the tips, over and over.
        case working
        /// Claude needs an answer — an approval, a question: the whole
        /// ribbon swelling and ebbing, slowly, like a breath held.
        case attention
        /// Claude has finished: one crest running from the centre out to
        /// the tips, then the resting streak.
        case done
        /// Something to notice that isn't moving — an error: the streak a
        /// little fuller than at rest, still.
        case steady
        /// Nothing to show: the resting streak.
        case rest
    }

    /// The bands `motion` asks for, `t` seconds after it began. `music` has
    /// none of its own here (its levels are the capture's); with
    /// `reduceMotion` the moving ones hold a still shape instead.
    static func pattern(_ motion: Motion, band: Int, at t: Double, reduceMotion: Bool = false) -> Double {
        switch motion {
        case .music, .rest:
            return 0
        case .working:
            if reduceMotion { return 0.22 }
            // A crest every `workingPeriod`, a band's width behind for each
            // band out from the centre.
            let phase = 2 * Double.pi * (t / workingPeriod - Double(band) / 5)
            return 0.1 + 0.34 * pow((1 + cos(phase)) / 2, 2)
        case .attention:
            if reduceMotion { return 0.34 }
            let breath = (1 - cos(2 * Double.pi * t / attentionPeriod)) / 2
            return (0.12 + 0.4 * breath) * (1 - 0.1 * Double(band))
        case .done:
            if reduceMotion { return 0 }
            // One crest leaving the centre `doneDelay` in, reaching the
            // last band `doneRun` later, each band up and down as it passes.
            let run = t - doneDelay
            guard run > 0 else { return 0 }
            let at = run / doneRun * 5 - Double(band)
            return 0.75 * exp(-at * at / 0.9) * max(0, 1 - run / (doneRun * 1.6))
        case .steady:
            return 0.14
        }
    }

    /// The working wave's period, the attention breath's, and how long the
    /// done crest takes to run out to the tips, in seconds. Tune here.
    static let workingPeriod: Double = 1.9
    static let attentionPeriod: Double = 2.4
    static let doneRun: Double = 0.8

    /// How long the done crest waits before it leaves the centre. A motion
    /// begins as the panel opens, and the glass is under black for the
    /// first part of the open: started at once, the crest was half way out
    /// before there was anything to see it on.
    static let doneDelay: Double = 0.35

    /// Whether `motion` is still moving `t` seconds after it began — the
    /// ribbon draws frames only while this holds (or a band hasn't
    /// settled). `music` is the caller's to judge.
    static func isMoving(_ motion: Motion, at t: Double, reduceMotion: Bool = false) -> Bool {
        switch motion {
        case .working, .attention: return !reduceMotion
        case .done: return !reduceMotion && t < doneDelay + doneRun * 1.6
        case .music, .steady, .rest: return false
        }
    }

    /// The pattern when the waveform is set to Animated (no capture), or
    /// the capture has nothing to say: each band its own slow sine, the
    /// frequencies the bars use so the two never disagree about the beat
    /// they aren't following. `t` in seconds.
    static func procedural(band: Int, at t: Double) -> Double {
        let frequencies: [Double] = [1.00, 1.37, 0.83, 1.61, 1.13, 0.71]
        let phases: [Double] = [0.0, 0.9, 1.8, 0.45, 2.3, 1.35]
        let f = frequencies[band % frequencies.count], p = phases[band % phases.count]
        return 0.18 + (sin(t * f * 3.1 + p) + 1) / 2 * 0.62
    }

    // MARK: - The ribbon's colours

    /// A colour as sRGB, each channel 0...1.
    struct RGB: Equatable {
        var r: Double
        var g: Double
        var b: Double
    }

    /// How many colours the fan is drawn through, top to bottom.
    static let stopCount = 8

    /// The ribbon with nothing to take its colours from: the spectrum,
    /// red uppermost to violet, lighter and less green than a true rainbow.
    static let spectrum: [RGB] = [
        RGB(r: 1.00, g: 0.16, b: 0.20),
        RGB(r: 1.00, g: 0.45, b: 0.10),
        RGB(r: 1.00, g: 0.80, b: 0.22),
        RGB(r: 0.62, g: 1.00, b: 0.55),
        RGB(r: 0.18, g: 0.90, b: 1.00),
        RGB(r: 0.20, g: 0.48, b: 1.00),
        RGB(r: 0.50, g: 0.28, b: 1.00),
        RGB(r: 0.95, g: 0.30, b: 0.90),
    ]

    static func hsb(_ c: RGB) -> IslandGlass.HSB {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == c.r { h = ((c.g - c.b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == c.g { h = (c.b - c.r) / d + 2 }
            else { h = (c.r - c.g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return IslandGlass.HSB(h: h, s: mx > 0 ? d / mx : 0, b: mx)
    }

    static func rgb(_ c: IslandGlass.HSB) -> RGB {
        let v = IslandGlass.rgb(c)
        return RGB(r: v.r, g: v.g, b: v.b)
    }

    /// A colour as the ribbon's light: its hue kept, bright, and — if it
    /// has a hue at all — at least `lightMinSaturation` saturated, so a
    /// dark or dusty colour still throws light of its own colour. Greys
    /// stay grey: silver light, not a hue made up from noise.
    static func light(_ c: RGB) -> IslandGlass.HSB {
        let v = hsb(c)
        let hued = IslandGlass.smoothstep(0.06, 0.18, v.s)
        return IslandGlass.HSB(h: v.h, s: max(v.s, lightMinSaturation * hued), b: max(v.b, lightMinBrightness))
    }

    static let lightMinSaturation: Double = 0.62
    static let lightMinBrightness: Double = 0.95

    /// How far apart, as a fraction of the colour wheel, the fan's two
    /// ends are held when the colours it's given are closer than that: a
    /// prism splits even one colour a little.
    static let minHueFan: Double = 0.07

    /// The fan's colours from up to three of a cover's (or an accent's):
    /// each as light, ordered round the colour wheel the short way from the
    /// first, so neighbours in the fan are neighbours in hue, then laid
    /// top to bottom with a paler tip above the first and a deeper one
    /// below the last. Colours closer in hue than `minHueFan` are fanned
    /// out to it. No colours is the spectrum.
    static func stops(from colors: [RGB]) -> [RGB] {
        guard !colors.isEmpty else { return spectrum }
        let lit = colors.prefix(3).map(light)
        let base = lit[0].h
        // Each hue as an offset from the first's, -0.5...0.5, ascending.
        var keyed = lit.map { c -> (offset: Double, color: IslandGlass.HSB) in
            var d = c.h - base
            if d > 0.5 { d -= 1 }
            if d < -0.5 { d += 1 }
            return (c.s < 0.06 ? 0 : d, c)
        }
        keyed.sort { $0.offset < $1.offset }
        var lo = keyed.first!.offset, hi = keyed.last!.offset
        if hi - lo < minHueFan {
            let mid = (lo + hi) / 2
            lo = mid - minHueFan / 2
            hi = mid + minHueFan / 2
            if keyed.count == 1 { keyed = [keyed[0], keyed[0]] }
            keyed[0].offset = lo
            keyed[keyed.count - 1].offset = hi
        }
        func color(_ k: (offset: Double, color: IslandGlass.HSB)) -> IslandGlass.HSB {
            var h = base + k.offset
            h -= h.rounded(.down)
            return IslandGlass.HSB(h: h, s: k.color.s, b: k.color.b)
        }
        let top = color(keyed.first!), bottom = color(keyed.last!)
        // Keys along the fan: a paler tip, the colours, a deeper tip.
        var keys: [(at: Double, color: RGB)] = [(0, rgb(IslandGlass.HSB(h: top.h, s: top.s * 0.55, b: 1)))]
        for (i, k) in keyed.enumerated() {
            let at = keyed.count == 1 ? 0.5 : 0.16 + 0.68 * Double(i) / Double(keyed.count - 1)
            keys.append((at, rgb(color(k))))
        }
        keys.append((1, rgb(IslandGlass.HSB(h: bottom.h, s: min(1, bottom.s * 1.15), b: bottom.b * 0.82))))
        return (0..<stopCount).map { n in
            let t = Double(n) / Double(stopCount - 1)
            let j = max(1, keys.firstIndex { $0.at >= t } ?? keys.count - 1)
            let a = keys[j - 1], b = keys[j]
            let f = b.at > a.at ? (t - a.at) / (b.at - a.at) : 0
            return RGB(r: a.color.r + (b.color.r - a.color.r) * f,
                       g: a.color.g + (b.color.g - a.color.g) * f,
                       b: a.color.b + (b.color.b - a.color.b) * f)
        }
    }

    /// How long the ribbon takes to turn from one set of colours to the
    /// next, as a time constant in seconds.
    static let colorTurn: Double = 0.18
}

// MARK: - The two lenses

extension IslandPrism {
    /// What differs between the modes drawn as a lens. Prism's are the
    /// constants above, each explained there.
    struct Look: Equatable {
        var lip: CGFloat
        var sideLip: CGFloat
        var rim: CGFloat
        var rimFeather: CGFloat
        var bottomCornerRadius: CGFloat
        var horizonFeather: CGFloat
        var edgeTint: Double
        var lipTint: Double
        var cap: Double
        var capStrength: Double
        var scrim: Double
        var spreadAcross: CGFloat
        var spreadDown: CGFloat
        /// How strong the light along the edge is (`PrismEdgeLight`); 0 for
        /// none.
        var edgeLight: Double
        /// How much of the flowing colour in the pane is laid over the glass
        /// (`PrismFlow`), 0 to 1; 0 for none.
        var flow: Double = 0

        static let prism = Look(
            lip: IslandPrism.lip, sideLip: IslandPrism.sideLip, rim: IslandPrism.rim, rimFeather: IslandPrism.rimFeather,
            bottomCornerRadius: IslandPrism.bottomCornerRadius, horizonFeather: IslandPrism.horizonFeather,
            edgeTint: IslandPrism.edgeTint, lipTint: IslandPrism.lipTint,
            cap: IslandPrism.cap, capStrength: IslandPrism.capStrength, scrim: IslandPrism.scrim,
            spreadAcross: IslandPrism.spreadAcross, spreadDown: IslandPrism.spreadDown, edgeLight: 0)

        /// Mu: half Prism's border, a lighter shade under a cap that still
        /// keeps white text at 4.5 to 1 over a white window, reflection and
        /// all, and only a soft edge of black round the camera. It ends
        /// before anything else starts: the wings begin 12pt from the
        /// camera (`ClaudePanelLayout.wingClearance`), and at 32 it ran on
        /// under them (Matthew, 2026-12-25: "it takes too much space and
        /// starts like getting close to other elements").
        /// Then the shine, after two pictures Matthew sent (2026-12-26): a
        /// crystal ("make it like less intense") for the double rim, and
        /// iridescent folded glass ("not a ribbon specifically, but like that
        /// effect") for the colour, deep in the pane and bright on the rim.
        /// No bar, no frost behind the content and no colour in the corners
        /// alone: Matthew has turned each of those down.
        static let mu = Look(
            lip: 6, sideLip: 6, rim: 10, rimFeather: 5,
            bottomCornerRadius: 27, horizonFeather: 12,
            edgeTint: 0.07, lipTint: 0.03,
            cap: 0.28, capStrength: 0.78, scrim: 0.08,
            spreadAcross: 10, spreadDown: 3, edgeLight: 1, flow: 0.46)

        /// What pure white behind the content comes out as, 0 to 1.
        var lightest: Double {
            glassOverWhite * (1 - scrim)
        }

        private var glassOverWhite: Double {
            (capStrength * cap + (1 - capStrength)) * (1 - edgeTint)
        }

        /// The brightest the flowing colour gets over pure white, as relative
        /// luminance: what white text has to be read on at worst.
        var brightestLuminance: Double {
            func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return IslandPrism.flowDeep.all.map { c in
                func over(_ c: Double) -> Double { linear((glassOverWhite * (1 - flow) + c * flow) * (1 - scrim)) }
                return 0.2126 * over(c.r) + 0.7152 * over(c.g) + 0.0722 * over(c.b)
            }.max() ?? 0
        }
    }

    /// A colour of the flow, 0 to 1 each.
    struct FlowColor: Equatable {
        var r: Double, g: Double, b: Double

        func mixed(with other: FlowColor, by k: Double) -> FlowColor {
            FlowColor(r: r + (other.r - r) * k, g: g + (other.g - g) * k, b: b + (other.b - b) * k)
        }
    }

    /// The flow's colours: the ones the glass runs through, evenly spaced
    /// and meeting at the ends, and a crease's: ink on the side it falls
    /// away, coral at the lip and pink beyond it. Tune here.
    struct FlowPalette {
        var around: [FlowColor]
        var ink: FlowColor, coral: FlowColor, pink: FlowColor

        var all: [FlowColor] { around + [ink, coral, pink] }
    }

    /// At full brightness, for the rim, where nothing is read.
    static let flowBright = FlowPalette(
        around: [FlowColor(r: 0.36, g: 0.84, b: 0.76), FlowColor(r: 0.76, g: 0.95, b: 0.94), FlowColor(r: 0.44, g: 0.68, b: 1.00),
                 FlowColor(r: 0.20, g: 0.36, b: 0.92), FlowColor(r: 0.40, g: 0.62, b: 0.98), FlowColor(r: 0.72, g: 0.93, b: 0.94),
                 FlowColor(r: 0.06, g: 0.50, b: 0.48)],
        ink: FlowColor(r: 0.07, g: 0.05, b: 0.42), coral: FlowColor(r: 1.00, g: 0.50, b: 0.46), pink: FlowColor(r: 1.00, g: 0.74, b: 0.88))

    /// The same for the pane, under the text: each deep enough that white
    /// reads on it, so it is the glass that is coloured. The pale ones laid
    /// on thin turned to mud.
    static let flowDeep = FlowPalette(
        around: [FlowColor(r: 0.08, g: 0.44, b: 0.41), FlowColor(r: 0.20, g: 0.52, b: 0.56), FlowColor(r: 0.14, g: 0.38, b: 0.74),
                 FlowColor(r: 0.08, g: 0.18, b: 0.60), FlowColor(r: 0.13, g: 0.34, b: 0.72), FlowColor(r: 0.20, g: 0.50, b: 0.60),
                 FlowColor(r: 0.00, g: 0.20, b: 0.21)],
        ink: FlowColor(r: 0.04, g: 0.02, b: 0.24), coral: FlowColor(r: 0.76, g: 0.30, b: 0.32), pink: FlowColor(r: 0.56, g: 0.32, b: 0.54))

    /// A place where the glass folds over itself: a curve, strongest at `x`
    /// and gone `reach` to either side, so it surfaces and melts away.
    /// `over` and `under` are how far its light and its dark spread.
    private struct FlowCrease {
        var x: Double, reach: Double, over: Double, under: Double
        var curve: (Double) -> Double
    }

    private static let flowCreases = [
        FlowCrease(x: 1.40, reach: 0.42, over: 0.15, under: 0.15) { 0.54 - 0.21 * tanh(($0 - 1.38) * 5) + 0.04 * sin(5 * $0) },
        FlowCrease(x: 0.52, reach: 0.42, over: 0.10, under: 0.10) { 0.36 + 0.13 * sin(3.4 * $0 + 0.2) },
    ]

    /// The flow at a point, `x` (0 to 2) and `y` (0 to 1) in heights of its
    /// picture. Each axis is bent by the other, so the colours run in long
    /// curves and never in stripes.
    static func flowColor(x: Double, y: Double, in palette: FlowPalette) -> FlowColor {
        let a = x + 0.22 * sin(2.3 * y + 0.8 * x + 0.6)
        let b = y + 0.20 * sin(2.1 * a + 0.4) + 0.07 * sin(4.3 * a + 2.2 * y + 1)
        let phase = 0.10 + 0.42 * a + 0.40 * b + 0.10 * sin(2.6 * a - 2 * b)
        let n = palette.around.count
        let along = (phase - phase.rounded(.down)) * Double(n), i = min(Int(along), n - 1), k = along - Double(i)
        var color = palette.around[i].mixed(with: palette.around[(i + 1) % n], by: k * k * (3 - 2 * k))
        for crease in flowCreases {
            let u = (x - crease.x) / crease.reach
            guard abs(u) < 1 else { continue }
            let fade = pow(1 - u * u, 1.3)
            let line = crease.curve(x), slope = (crease.curve(x + 0.002) - line) / 0.002
            let d = (y - line) / (1 + slope * slope).squareRoot()
            // Smoothed over a point or so, or the line comes out as steps.
            let t = min(max((d + 0.006) / 0.012, 0), 1), below = t * t * (3 - 2 * t)
            color = color.mixed(with: palette.pink, by: 0.75 * fade * (1 - below) * exp(-pow(d / crease.over, 2)))
            color = color.mixed(with: palette.coral, by: 0.75 * fade * (1 - below) * exp(-abs(d) / (crease.over * 0.32)))
            color = color.mixed(with: palette.ink, by: 0.9 * fade * below * exp(-pow(abs(d) / crease.under, 1.3)))
        }
        return color
    }
}
