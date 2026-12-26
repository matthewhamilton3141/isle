//
//  IslandPrism+SwiftUI.swift
//
//  Prism as SwiftUI draws it (the numbers are in IslandPrism.swift, the
//  ribbon's own drawing in PrismRibbonView.swift), laid over the glass
//  material by `IslandGlassFill`:
//
//  - `PrismShade`: a tint from the top edge, clearing across the horizon
//    to the lip's all but bare glass.
//  - `PrismNotchShade`: on the notch, black over the camera housing that
//    lets go a short way out from it, laid over the cap so the fade has no
//    colour of its own. Off the notch, and on a display without one,
//    there's no camera to be black over.
//  - `PrismBand`: in its place when `IslandPrism.bandStyle` asks for a
//    bar, black from wall to wall across the band on the notch, with the
//    camera's black run into it.
//  - `PrismFrost`: frosted glass behind the content, so the lens is a
//    lens only along the lip — and, off the notch, in a rim all the way
//    round, closed as well as open (`PrismPaneInsets`).
//  - `PrismRibbonStrip`: the ribbon along the lip, part of the material
//    like the frost.
//  - `PrismLens`: the scrim behind the content and — where the system has
//    no Liquid Glass to draw a lens's edge — a specular rim of Isle's own.
//
//  The shade and the scrim are laid out, not measured: fixed lengths at
//  the bottom (the horizon and the lip) with the tint taking whatever is
//  above, so they follow the outline as it opens, collapses and changes
//  height; the black over the camera is one bitmap, built once and held
//  on the camera. Nothing here runs on a clock; the ribbon moves only
//  while the music does.
//

import SwiftUI

/// Prism's shade: `IslandPrism.edgeTint` from the top edge, held to the
/// horizon and cleared across it to `IslandPrism.lipTint`, the same on the
/// notch and off it. (The black over the camera is `PrismNotchShade`.)
///
/// In an overlay on a flexible clear view, so it never sets the fill's
/// size: while the outline is shallower than the fixed parts (the first
/// frames of an open, the last of a collapse; a closed capsule off the
/// notch) they run past the clip. On the notch the cover is solid black
/// that whole while; on a capsule what shows is one or other of two tints
/// a hundredth apart.
struct PrismShade: View {
    var look = IslandPrism.Look.prism

    var body: some View {
        Color.clear.overlay(alignment: .top) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(.black.opacity(look.edgeTint))
                LinearGradient(stops: PrismStops.horizon(look), startPoint: .top, endPoint: .bottom)
                    .frame(height: look.horizonFeather)
                Rectangle()
                    .fill(.black.opacity(look.lipTint))
                    .frame(height: max(look.lip - look.horizonFeather / 2, 0))
            }
        }
    }
}

/// The black over the camera housing: solid over it and a few points
/// round it, then let go a short way out, the same to the sides, below and
/// round the corners (`IslandPrism.notchAlpha`), so what is black in the
/// glass is the camera and not a bar across the panel.
///
/// Over the cap, not under it. The cap darkens channel by channel, and
/// only what is brighter than it: under it, the fade from a coloured
/// window went through that window's colour on the way to black — once
/// the black had taken a channel below the cap the cap let go of it, the
/// strongest channel last — and the camera had a blue rim over a blue
/// toolbar. Over it, the fade is from what the cap shows straight to
/// black, whatever is behind.
///
/// Anchored on the camera, not the panel, as the notch glow is: while the
/// outline is a lopsided pill it is drawn `shift` right of the housing,
/// and gets there on the width's spring, so this is moved back by the same
/// amount on the same spring. Wider and deeper than a pill, so in an
/// overlay: it takes the fill's size and never sets it, and what of it is
/// outside the outline is clipped with everything else.
struct PrismNotchShade: View {
    /// The physical camera housing the island hangs from; nil on a display
    /// without one, where there is nothing to be black over.
    var housing: CGSize?
    /// How far the outline sits right of the housing's centre
    /// (NotchRootView's `collapsedShift`).
    var shift: CGFloat = 0
    /// 0 on the notch, 1 off it; between while the island morphs from one
    /// to the other, when this fades with it.
    var lift: Double = 0
    /// Spread out (`IslandPrism.BandStyle.spread`) rather than close in.
    var spread = false
    var look = IslandPrism.Look.prism

    var body: some View {
        Color.clear.overlay(alignment: .top) {
            if let housing, lift < 1, let image = PrismNotchImage.image(housing: housing, spread: spread, look: look) {
                let extent = spread ? IslandPrism.spreadExtent(housing: housing, look: look) : IslandPrism.notchExtent(housing: housing)
                Image(decorative: image, scale: PrismNotchImage.scale)
                    .resizable()
                    .frame(width: extent.width, height: extent.height)
                    .offset(x: -shift)
                    .islandCollapseChannel(.width)
                    .opacity(1 - lift)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The camera's black as an image, built once per housing size: a static
/// bitmap the compositor only has to place.
@MainActor
private enum PrismNotchImage {
    static let scale: CGFloat = 2
    private static var cache: [String: CGImage] = [:]

    static func image(housing: CGSize, spread: Bool, look: IslandPrism.Look) -> CGImage? {
        let key = spread
            ? "\(housing.width)x\(housing.height) spread \(look.spreadAcross) \(look.spreadDown) \(IslandPrism.spreadEase)"
            : "\(housing.width)x\(housing.height)"
        if let cached = cache[key] { return cached }
        let mask = spread
            ? IslandPrism.spreadMask(housing: housing, scale: scale, look: look)
            : IslandPrism.notchMask(housing: housing, scale: scale)
        guard let image = IslandBlackImage.image(width: mask.width, height: mask.height, alpha: mask.alpha) else { return nil }
        cache[key] = image
        return image
    }
}

/// The black bar across the top of the panel on the notch
/// (`IslandPrism.bandStyle`), with the camera's black run into it: in
/// place of `PrismNotchShade` when there is a bar. Over the cap, for the
/// same reason that is.
///
/// Three static bitmaps, built once: one column stretched across the
/// panel between its ends, the two ends, which turn the foot up into the
/// walls and go where the walls go, and round the camera what the camera
/// adds to the bar, held on the camera as `PrismNotchShade` is. The column
/// and the ends take the fill's width, so the bar is always wall to wall.
/// Faded out with the lift: off the notch there's no menu bar to hide.
struct PrismBand: View {
    var look: IslandPrism.BandLook
    /// The physical camera housing; nil on a display without one, where
    /// the bar is drawn alone.
    var housing: CGSize?
    var shift: CGFloat = 0
    var lift: Double = 0

    var body: some View {
        Color.clear.overlay(alignment: .top) {
            if lift < 1, let images = PrismBandImages.images(look: look) {
                let height = IslandPrism.bandHeight(look)
                let end = IslandMotion.openCorners.top + max(look.wallRadius, 0)
                ZStack(alignment: .top) {
                    HStack(spacing: 0) {
                        Image(decorative: images.end, scale: PrismBandImages.scale)
                            .resizable()
                            .frame(width: end)
                        Image(decorative: images.column, scale: PrismBandImages.scale)
                            .resizable()
                        Image(decorative: images.end, scale: PrismBandImages.scale)
                            .resizable()
                            .frame(width: end)
                            .scaleEffect(x: -1)
                    }
                    .frame(height: height)
                    if let housing, let image = PrismBandImages.notch(housing: housing, look: look) {
                        let extent = IslandPrism.bandNotchExtent(housing: housing, look: look)
                        Image(decorative: image, scale: PrismBandImages.scale)
                            .resizable()
                            .frame(width: extent.width, height: extent.height)
                            .offset(x: -shift)
                            .islandCollapseChannel(.width)
                    }
                }
                .opacity(1 - lift)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The bar's bitmaps, built once per look (and housing).
@MainActor
private enum PrismBandImages {
    static let scale: CGFloat = 2
    private static var cache: [String: CGImage] = [:]

    private static func key(_ look: IslandPrism.BandLook) -> String {
        "\(look.depth),\(look.reach),\(look.gamma),\(look.fillet),\(look.wallRadius)"
    }

    private static func cached(_ key: String, _ make: () -> (width: Int, height: Int, alpha: [UInt8])) -> CGImage? {
        if let image = cache[key] { return image }
        let mask = make()
        guard let image = IslandBlackImage.image(width: mask.width, height: mask.height, alpha: mask.alpha) else { return nil }
        cache[key] = image
        return image
    }

    static func images(look: IslandPrism.BandLook) -> (column: CGImage, end: CGImage)? {
        let k = key(look)
        guard let column = cached("column " + k, { IslandPrism.bandColumn(look: look, scale: scale) }),
              let end = cached("end " + k, { IslandPrism.bandEnd(look: look, wallInset: IslandMotion.openCorners.top, scale: scale) })
        else { return nil }
        return (column, end)
    }

    static func notch(housing: CGSize, look: IslandPrism.BandLook) -> CGImage? {
        cached("notch \(housing.width)x\(housing.height) " + key(look)) {
            IslandPrism.bandNotchMask(housing: housing, look: look, scale: scale)
        }
    }
}

/// Prism's cap: what is seen through the lens is brought most of the way
/// down to `IslandPrism.cap` wherever it is lighter than that.
///
/// A lens is as light as what's behind it, and white text on it needs
/// something darker than a white page. A flat black shade deep enough for
/// that dulls everything else as much: a dark, colourful window behind the
/// glass, which needed no help, loses its colour too (Matthew, of an even
/// shade: "colours are hard to see now"). This darkens only what is
/// brighter than the cap, channel by channel, and leaves the rest as the
/// lens shows it.
struct PrismCap: View {
    var look = IslandPrism.Look.prism

    var body: some View {
        Color(white: look.cap)
            .opacity(look.capStrength)
            .blendMode(.darken)
            .allowsHitTesting(false)
    }
}

/// The shade's gradient, sampled from its curve once.
private enum PrismStops {
    private static let prism = stops(.prism), mu = stops(.mu)

    static func horizon(_ look: IslandPrism.Look) -> [Gradient.Stop] {
        look == .prism ? prism : look == .mu ? mu : stops(look)
    }

    private static func stops(_ look: IslandPrism.Look) -> [Gradient.Stop] {
        IslandPrism.horizonStops(look).map {
            Gradient.Stop(color: .black.opacity($0.alpha), location: $0.location)
        }
    }
}

/// Prism's ribbon where it lies: along the bottom of the outline, inset
/// from the walls.
///
/// Part of the material, drawn in the glass window, not the panel. The
/// ribbon is an AppKit view, and one of those inside a SwiftUI tree is
/// composited over everything SwiftUI draws in that window — in the panel
/// it lay over the buttons above the lip and over the black that covers
/// the glass while the island opens. Under the panel's window it is under
/// all of that: the shade's tint over the lip dims it a little, the cover
/// brings it in with the glass, and it can never be in the way of a click.
struct PrismRibbonStrip: View {
    var shape: NotchShape
    /// What the ribbon follows; nil draws none.
    var ribbon: PrismRibbonInput?

    var body: some View {
        if let ribbon {
            Color.clear.overlay(alignment: .bottom) {
                PrismRibbon(input: ribbon)
                    .frame(height: IslandPrism.ribbonStrip)
                    .padding(.horizontal, shape.topCornerRadius + IslandPrism.ribbonInset)
            }
            .allowsHitTesting(false)
        }
    }
}

/// Prism's lens, over its shade and under the content.
struct PrismLens: View {
    var shape: NotchShape
    var look = IslandPrism.Look.prism
    var pane: PrismPaneInsets = .docked

    var body: some View {
        ZStack {
            scrim
            if #unavailable(macOS 26.0) {
                rim
            }
        }
        .allowsHitTesting(false)
    }

    /// Soft-edged black behind the content, over the frost and to the same
    /// outline (`PrismPane`).
    private var scrim: some View {
        Color.black.opacity(look.scrim).mask { PrismPane(shape: shape, insets: pane) }
    }

    /// Before Liquid Glass there's no lens and no edge to it: a thin white
    /// line round the lip, brightest along the bottom, stands in.
    private var rim: some View {
        shape
            .stroke(.white.opacity(0.5), lineWidth: 2)
            .mask {
                VStack(spacing: 0) {
                    Color.clear
                    LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom)
                        .frame(height: look.lip + 20)
                }
            }
            .blendMode(.plusLighter)
    }
}

/// Prism's frost: frosted glass over the lens, behind the content only.
/// Off as Isle ships (`IslandPrism.frost` is 0, and says why); kept so the
/// amount can be turned back up.
///
/// A lens shows what's behind it nearly sharp, and a line of someone's
/// document running through the controls can't be tinted away without
/// tinting the glass to black. Frosted, the part of the panel that holds
/// content is the system's regular glass laid over the clear lens,
/// masked to end across the horizon, and the lip below is left a lens.
/// Part of the material: drawn in the glass window, under the shade.
/// Before Liquid Glass the material is already frosted throughout, and
/// this draws nothing.
struct PrismFrost: View {
    var shape: NotchShape
    var pane: PrismPaneInsets = .docked

    var body: some View {
        // No frost, no glass view: an effect masked to nothing is still
        // an effect the window server composites.
        if #available(macOS 26.0, *), IslandPrism.frost > 0 {
            Color.clear
                .glassEffect(.regular, in: Rectangle())
                .environment(\.colorScheme, .dark)
                .mask { PrismPane(shape: shape, insets: pane).opacity(IslandPrism.frost) }
        }
    }
}

/// The part of the panel that holds content, as a soft-edged shape: from
/// above the top edge, so it has no top to be seen, down to the horizon, and
/// `IslandPrism.rim` inside each wall. The frost is masked to it and the
/// scrim drawn in it, so both stop short of the walls and the lip and
/// leave them clear glass. Flattened to one bitmap, so its blur costs
/// nothing at rest.
///
/// Off the notch its top can be seen, so it has a top rim and top corners
/// too, and closed it is the capsule's own shape a little way inside it
/// (`IslandFloat.prismPane`).
struct PrismPane: View {
    var shape: NotchShape
    var insets: PrismPaneInsets = .docked

    var body: some View {
        Color.clear.overlay {
            UnevenRoundedRectangle(
                topLeadingRadius: insets.topRadius,
                bottomLeadingRadius: insets.bottomRadius,
                bottomTrailingRadius: insets.bottomRadius,
                topTrailingRadius: insets.topRadius,
                style: .continuous
            )
            .fill(.white)
            // The walls stand the top flare's radius in from the frame.
            .padding(.horizontal, shape.topCornerRadius + insets.side)
            .padding(.bottom, insets.bottom)
            .padding(.top, insets.top)
            .blur(radius: insets.feather)
        }
        .drawingGroup()
    }
}

/// Where the pane lies inside the outline: how far inside the walls, the
/// bottom edge and the top edge, how round, and how soft.
struct PrismPaneInsets: Equatable {
    var top: CGFloat
    var side: CGFloat
    var bottom: CGFloat
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    var feather: CGFloat

    /// On the notch: square at the top and run up past the panel's top
    /// edge, so there is no edge of it across the band.
    static let docked = docked(.prism)

    static func docked(_ look: IslandPrism.Look) -> PrismPaneInsets {
        PrismPaneInsets(
            top: -3 * look.rimFeather,
            side: look.rim,
            bottom: look.lip,
            topRadius: 0,
            bottomRadius: IslandFloat.prismPaneRadius,
            feather: look.rimFeather
        )
    }

    init(top: CGFloat, side: CGFloat, bottom: CGFloat, topRadius: CGFloat, bottomRadius: CGFloat, feather: CGFloat) {
        self.top = top
        self.side = side
        self.bottom = bottom
        self.topRadius = topRadius
        self.bottomRadius = bottomRadius
        self.feather = feather
    }

    /// Off the notch (`IslandFloat.prismPane`).
    init(_ pane: IslandFloat.PrismPane) {
        self.init(top: pane.top, side: pane.side, bottom: pane.bottom,
                  topRadius: pane.topRadius, bottomRadius: pane.bottomRadius, feather: pane.feather)
    }

    /// This pane `t` of the way to `other`: the island leaving the notch,
    /// or returning to it.
    func mixed(with other: PrismPaneInsets, by t: Double) -> PrismPaneInsets {
        let t = CGFloat(min(max(t, 0), 1))
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
        return PrismPaneInsets(
            top: mix(top, other.top), side: mix(side, other.side), bottom: mix(bottom, other.bottom),
            topRadius: mix(topRadius, other.topRadius), bottomRadius: mix(bottomRadius, other.bottomRadius),
            feather: mix(feather, other.feather)
        )
    }
}

// MARK: - Mu's shine

/// The crystal's edge: a thin bright line just inside the outline and a
/// fainter one deeper in, the two faces of a thick piece of glass, with the
/// light gathered in two places along the way. The rim is in the cover's own
/// colours (`colors`), with a soft glow of them in the glass behind it
/// ("the rim should match the album colours more"); with no cover it is the
/// blue and teal of the flow (`PrismFlow`), whatever the accent is, since an
/// accent as muted as slate made it a grey line (Matthew, 2026-12-25).
///
/// The bright places slide along as the panel opens, as a reflection does
/// when glass turns: they follow the open itself (`progress`), so nothing
/// runs once it's open.
///
/// On the notch it fades out toward the top, where the panel hangs from the
/// screen and has no edge.
struct PrismEdgeLight: View {
    var shape: NotchShape
    var colors: [Color]
    var opacity: Double
    /// How far off the notch the island is, 0 to 1.
    var lift: Double
    /// How far open it is; past 1 on the spring's overshoot.
    var progress: Double = 1

    var body: some View {
        ZStack {
            if !colors.isEmpty {
                shape.stroke(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing), lineWidth: 12)
                    .blur(radius: 4)
                    .opacity(0.36)
            }
            Group {
                if colors.isEmpty {
                    PrismFlow(progress: progress).opacity(0.6)
                } else {
                    LinearGradient(stops: cover, startPoint: .leading, endPoint: .trailing).opacity(0.62)
                }
            }
            .mask { shape.stroke(.white, lineWidth: 8).blur(radius: 1.6) }
            // Its middle, where the light is still white.
            shape.stroke(.white, lineWidth: 4)
                .blur(radius: 1)
                .mask { glints(rest: 0, narrow: 0.42) }
                .opacity(0.85)
            // The far face.
            shape.stroke(.white, lineWidth: 11)
                .overlay { shape.stroke(.white, lineWidth: 9.4).blendMode(.destinationOut) }
                .compositingGroup()
                .mask { glints(rest: 0.12) }
                .opacity(0.42)
            // The near one.
            shape.stroke(.white, lineWidth: 2)
                .mask { glints(rest: 0.22) }
                .opacity(0.9)
        }
        .clipShape(shape)
        .mask {
            VStack(spacing: 0) {
                // Nothing at all of the rim's top edge: a trace of it was a
                // hairline across the panel.
                LinearGradient(stops: [.init(color: .white.opacity(lift), location: 0), .init(color: .white.opacity(lift), location: 0.25), .init(color: .white, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 76)
                Color.white
            }
        }
        .opacity(opacity)
        .allowsHitTesting(false)
    }

    /// The two bright places, as fractions of the width, and how wide each is.
    private var places: [(at: Double, width: Double, strength: Double)] {
        let turn = (min(progress, 1.2) - 1) * 0.9
        return [(0.24 + turn, 0.13, 1), (0.84 + turn, 0.09, 0.8)]
    }

    /// The cover's colours along the rim and back. Only its own: no hue a
    /// cover doesn't have.
    private var cover: [Gradient.Stop] {
        let run = colors + colors.dropLast().reversed()
        let turn = (min(progress, 1.2) - 1) * 0.5
        return run.enumerated().map { i, color in
            .init(color: color, location: Double(i) / Double(max(run.count - 1, 1)) + turn)
        }
    }

    /// Where the light falls, left to right: `rest` between the two.
    private func glints(rest: Double, narrow: Double = 1) -> some View {
        let stops = (0...48).map { i -> Gradient.Stop in
            let x = Double(i) / 48
            let lit = places.reduce(0) { $0 + $1.strength * exp(-pow((x - $1.at) / ($1.width * narrow), 2)) }
            return .init(color: .white.opacity(rest + (1 - rest) * min(lit, 1)), location: x)
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }
}

/// The glass going dark toward the top, where the camera is, so that clear
/// glass doesn't meet solid black (Matthew: "the goal is to make the
/// transparent glass not clash too much with the solid physical notch").
/// The whole width alike, with no shape of its own: a fade in the camera's
/// shape read as a smudge round it at every size. Over the cap, under the
/// camera's black.
struct PrismDusk: View {
    var body: some View {
        LinearGradient(stops: Self.stops, startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
    }

    private static let stops: [Gradient.Stop] = (0...20).map { i in
        let t = Double(i) / 20
        return .init(color: .black.opacity(IslandPrism.dusk(at: t)), location: t)
    }
}

/// The reflection in Mu's pane: soft light coming up from the bottom of
/// polished glass, in the cover's colour where there is one. The top is where the camera is, and light beside
/// it made its black stand out ("the bright should come from like the
/// bottom, it contrasts heavily with the camera border"). No edge anywhere:
/// Matthew turned down straight stripes, and then a sheen that stopped at a
/// curve ("i dont like the whole line thing"). Drawn over the cap and under
/// the camera's black and everything the panel shows. It slides into place
/// as the panel opens (`progress`), then rests.
struct PrismGloss: View {
    /// The light at its brightest, as white.
    var strength: Double
    /// The cover's colours; empty with none.
    var colors: [Color]
    var progress: Double = 1

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let turn = min(progress, 1.2) - 1
            ZStack {
                if let near = colors.first, let far = colors.last {
                    pool(far, strength * 0.9, width: w * 1.1, height: h * 1.5)
                        .position(x: w * (0.14 + turn), y: h * 1.1)
                    pool(near, strength * 0.9, width: w * 1.1, height: h * 1.5)
                        .position(x: w * (0.86 + turn), y: h * 1.1)
                }
                pool(.white, colors.isEmpty ? strength : strength * 0.4, width: w * 1.4, height: h * 1.5)
                    .position(x: w * (0.5 + turn), y: h * 1.08)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .allowsHitTesting(false)
    }

    /// A pool of light with no rim to it: a bell curve, sampled closely
    /// enough that no step shows.
    private func pool(_ color: Color, _ peak: Double, width: CGFloat, height: CGFloat) -> some View {
        let stops = (0...16).map { i -> Gradient.Stop in
            let r = Double(i) / 16
            return .init(color: color.opacity(peak * (exp(-3.2 * r * r) - exp(-3.2)) / (1 - exp(-3.2))), location: r)
        }
        return EllipticalGradient(stops: stops, center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            .frame(width: width, height: height)
    }
}

/// The colour on the rim with no cover, cut from a picture of colour flowing
/// through glass: long soft curves from blue through teal and mint.
///
/// A still picture, made once. It drifts into place as the panel opens
/// (`progress`), as a reflection does when glass turns, and then rests.
struct PrismFlow: View {
    var progress: Double = 1

    /// How much wider than the pane the picture is, for the drift.
    private static let spare: CGFloat = 1.3

    var body: some View {
        if let image = Self.picture {
            GeometryReader { proxy in
                let w = proxy.size.width * Self.spare
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: w, height: max(w / 2, proxy.size.height))
                    .position(x: proxy.size.width / 2 + (min(max(progress, 0), 1.2) - 1) * (w - proxy.size.width) / 2,
                              y: proxy.size.height / 2)
            }
            .clipped()
            .allowsHitTesting(false)
        }
    }

    private static let picture = make()

    private static func make() -> CGImage? {
        let width = 400, height = 200
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for row in 0..<height {
            for column in 0..<width {
                let c = IslandPrism.flowColor(x: Double(column) / Double(height), y: Double(row) / Double(height))
                let at = (row * width + column) * 4
                pixels[at] = UInt8(c.r * 255); pixels[at + 1] = UInt8(c.g * 255); pixels[at + 2] = UInt8(c.b * 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
