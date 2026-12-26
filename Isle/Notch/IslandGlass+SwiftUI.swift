//
//  IslandGlass+SwiftUI.swift
//
//  The glass panel backgrounds as SwiftUI draws them (see `PanelBackground`;
//  the numbers are in IslandGlass.swift):
//
//  - `IslandGlassFill`, the glass half of `IslandFill`: the system material,
//    its tint, the notch glow and the black that covers it all while the
//    island is closed, blended away on the open's progress. Off the notch
//    (`IslandPlacement.floating`) nothing covers it: glass closed and open.
//  - Prism's shade and lens are in IslandPrism+SwiftUI.swift; this file
//    draws them in the fill and asks the glass window for the lens.
//  - The material: Liquid Glass on macOS 26, an `NSVisualEffectView` behind
//    the window on 14 and 15. Both are window-server effects — an offscreen
//    render draws neither — and both are forced dark, so the white content
//    stays readable whatever the light/dark setting.
//  - Where the material is drawn (`IslandGlassLayer`): in the island's own
//    window, or, as Isle runs, in a window of its own under it that never
//    becomes key, because Liquid Glass changes its look with its window's
//    key status (see `IslandGlassWindow`).
//  - The content's legibility lifts on glass — brighter secondary text, a
//    dark edge on coloured words — read from the environment so Black mode
//    resolves to exactly the colours it always drew.
//
//  Nothing here runs on a clock. The blend is `Animatable`, interpolated by
//  the same spring that moves the outline and only for as long as it runs;
//  at rest it doesn't evaluate. The glow is a bitmap built once.
//

import SwiftUI
import AppKit

// MARK: - The fill

/// The fill for a glass panel background, drawn by `IslandFill` in place of
/// its flat black. Closed it is that same black; opening, the black thins
/// to glass on the open's progress, and closing it thickens again. Off the
/// notch there is no black: the capsule is glass too, and no glow grows
/// out of a camera that isn't under it.
///
/// Clipped to the outline once, outside the blend: the clip takes the
/// corner radii's own spring during a collapse, like the black fill, so the
/// glass edge is the black fill's edge to the pixel.
struct IslandGlassFill: View {
    var background: PanelBackground
    var shape: NotchShape
    /// Whether the island is open — the blend's target, 1 or 0.
    var opened: Bool
    /// The physical camera housing to grow the notch glow from; nil with
    /// the glow off, or on a display without a notch.
    var housing: CGSize?
    /// How far the outline sits right of the housing's centre (NotchRootView's
    /// `collapsedShift`), so the glow can stay on the camera.
    var housingShift: CGFloat
    /// The physical camera housing, which Prism keeps black
    /// (`PrismNotchShade`), whatever the glow's setting; nil on a display
    /// without one.
    var notch: CGSize?
    /// What Prism's ribbon follows; nil in every other mode.
    var ribbon: PrismRibbonInput? = nil
    /// Whether the island is off its notch — the lift's target, 1 or 0.
    var floating: Bool = false
    /// The cover's colours, for Mu's edge; none without a cover.
    var edgeColors: [Color] = []

    var body: some View {
        IslandGlassBlend(
            progress: opened ? 1 : 0,
            lift: floating ? 1 : 0,
            background: background,
            shape: shape,
            housing: housing,
            housingShift: housingShift,
            notch: notch,
            ribbon: ribbon,
            edgeColors: edgeColors
        )
        // The blend runs on the width's spring during a collapse — the
        // channel `expandProgress`, and so the content's fade, read off —
        // and on the transaction's own animation otherwise (the open).
        .islandCollapseChannel(.width)
        .clipShape(shape)
    }
}

/// The blend from black to glass as an animatable value, so it follows the
/// spring that moves the outline frame by frame rather than jumping to its
/// end — and with it the lift off the notch, which takes the black away
/// altogether (`IslandGlass.blackCover(progress:lift:)`).
private struct IslandGlassBlend: View, Animatable {
    var progress: Double
    /// 0 on the notch, 1 off it.
    var lift: Double
    var background: PanelBackground
    var shape: NotchShape
    var housing: CGSize?
    var housingShift: CGFloat
    var notch: CGSize?
    var ribbon: PrismRibbonInput?
    var edgeColors: [Color]

    @Environment(\.islandGlassLayer) private var layer

    private var look: IslandPrism.Look { background.look }

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(progress, lift) }
        set {
            progress = newValue.first
            lift = newValue.second
        }
    }

    var body: some View {
        let showsGlass = IslandGlass.showsGlass(progress: progress, lift: lift)
        ZStack(alignment: .top) {
            if layer == .materialOnly {
                // The glass window keeps its material in the tree the whole
                // time and shows it by opacity. Added when the open's blend
                // got under way, as it is in the panel's own tree, a view is
                // laid out at the open's final size at once rather than on
                // the outline's spring; there the panel's clip and black
                // cover hid that, but alone in its window it showed as a grey
                // block the size of the open panel for the first few frames
                // of every open. At zero opacity it isn't composited, so the
                // closed pill costs nothing for it.
                material
                    .opacity(showsGlass ? 1 : 0)
            } else if showsGlass {
                material
                    .overlay(alignment: .top) {
                        // Glass's tint. Prism's shade is drawn with the
                        // material, under its ribbon (`material`).
                        if layer != .materialOnly, !background.isLens {
                            Color.black.opacity(IslandGlass.tint(for: background))
                        }
                    }
                    .overlay(alignment: .top) {
                        if background.isLens, layer != .materialOnly {
                            PrismLens(shape: shape, look: look, pane: pane)
                        }
                    }
                    .transition(.identity)
            }
            // Everything from here up is the panel's, never the material's
            // window's: there, under full black, there's simply no glass yet.
            if layer != .materialOnly {
                cover
                // Off the notch, Glass's hairline (Prism's lens has an edge
                // of its own): in with the lift, on its spring.
                if background == .glass, lift > 0 {
                    IslandRim(shape: shape, opacity: IslandFloat.glassRimOpacity)
                        .opacity(lift)
                }
                if look.edgeLight > 0, background.isLens {
                    // The open panel's on the notch, where the closed island
                    // is black; the capsule's too, off it.
                    Group {
                        if let theme = look.theme {
                            GlassThemeEdge(theme: theme, shape: shape, colors: edgeColors, lift: lift)
                        } else {
                            PrismEdgeLight(shape: shape, colors: edgeColors, opacity: look.edgeLight, lift: lift, progress: max(progress, lift))
                        }
                    }
                    .opacity(max(IslandGlass.openOnlyOpacity(progress: progress), lift))
                }
            }
        }
    }

    /// The material itself, or a stand-in that takes its place in the
    /// layout when another window draws it.
    @ViewBuilder
    private var material: some View {
        if layer == .withoutMaterial {
            Color.clear
        } else {
            IslandGlassMaterial(
                shape: shape,
                clear: background.isLens,
                lens: background.isLens,
                // On the notch the lens has no top edge to show: it hangs
                // from the screen's. Off it, it has one like any other.
                rise: background.isLens ? IslandPrism.topRise * CGFloat(1 - min(max(lift, 0), 1)) : 0
            )
            .overlay(alignment: .top) {
                // Prism's shade, frost and ribbon, in the material's own
                // window with the lens: glass on glass and the light in
                // it, under everything the panel draws. The shade first, so
                // the ribbon lies on it rather than under it: over the
                // ribbon, a shade dark enough for a bright window took the
                // colour out of the light. The camera's black over the cap
                // (`PrismNotchShade` says why).
                if background.isLens {
                    PrismShade(look: look)
                    PrismCap(look: look)
                    if let theme = look.theme {
                        GlassThemePane(theme: theme, colors: edgeColors, progress: max(progress, lift))
                    } else {
                        // Off the notch there is no camera to blend into, and
                        // Prism is clear to its top; Mu's stays, to set off its
                        // light from below.
                        PrismDusk()
                            .opacity(look.gloss > 0 ? 1 : 1 - lift)
                        if look.gloss > 0 {
                            PrismGloss(strength: look.gloss, colors: edgeColors, progress: max(progress, lift))
                        }
                    }
                    if let look = IslandPrism.bandLook {
                        PrismBand(look: look, housing: notch, shift: housingShift, lift: lift)
                    } else {
                        PrismNotchShade(housing: notch, shift: housingShift, lift: lift, spread: IslandPrism.bandStyle == .spread, look: look)
                    }
                    PrismFrost(shape: shape, pane: pane)
                    PrismRibbonStrip(shape: shape, ribbon: ribbon)
                        // The ribbon is the open lip's. On the notch the
                        // black cover hides it while closed; off it, it
                        // comes and goes with the open instead.
                        .opacity(lift > 0 ? IslandGlass.openOnlyOpacity(progress: progress) : 1)
                }
            }
        }
    }

    /// Where Prism's frost and scrim lie: the docked pane, the floating
    /// one at this much of the open, or — while the island morphs between
    /// the two — the one part way from the first to the second.
    private var pane: PrismPaneInsets {
        let docked = PrismPaneInsets.docked(look)
        guard lift > 0 else { return docked }
        return docked.mixed(with: PrismPaneInsets(IslandFloat.prismPane(progress: progress, closedHeight: IslandFloat.pillHeight, look: look)), by: lift)
    }

    /// The notch glow and the black that blends away on the open.
    @ViewBuilder
    private var cover: some View {
        ZStack(alignment: .top) {
            if let housing {
                NotchGlow(housing: housing, shift: housingShift)
                    // Hidden rather than removed under full black, so its
                    // counter-offset keeps running with the outline's; the
                    // closed pill is then the plain black fill, edge and all.
                    .opacity(IslandGlass.showsGlass(progress: progress) ? 1 : 0)
            }
            Rectangle()
                .fill(.black)
                .opacity(IslandGlass.blackCover(progress: progress, lift: lift))
        }
    }
}

// MARK: - Where the material is drawn

/// Which part of the island's fill a view tree draws.
///
/// Liquid Glass renders differently in a key window: there the system turns
/// on its full lens — the refraction layer and its sampling margin — and
/// what's behind the panel comes through nearly sharp; in a window that
/// isn't key, it's the frosted glass Isle is designed on. The panel window
/// becomes key while the reply field takes typing, which flipped the glass
/// from one to the other mid-reply. Neither the SwiftUI environment
/// (`appearsActive`, `controlActiveState`) nor `NSGlassEffectView` pins it:
/// the switch happens in `NSWindow.becomeKey()`, for the window's own glass.
///
/// So as Isle runs, the material is drawn in a window of its own that never
/// becomes key (`IslandGlassWindow`, a child of the panel, ordered just
/// below it), from the same view tree with `.materialOnly`, while the panel
/// draws everything else with `.withoutMaterial`: the shade, Prism's scrim,
/// the glow and the black that blends away on the open all lie over the
/// glass exactly as before. Both trees follow the same state on the same
/// springs, so the two windows move as one.
enum IslandGlassLayer {
    /// The material and everything over it, in one window: previews, renders.
    case all
    /// The material alone, in the outline: the glass window.
    case materialOnly
    /// Everything but the material: the panel, over the glass window.
    case withoutMaterial
}

private struct IslandGlassLayerKey: EnvironmentKey {
    static let defaultValue = IslandGlassLayer.all
}

extension EnvironmentValues {
    /// Which part of the fill this tree draws (`IslandGlassLayer`).
    var islandGlassLayer: IslandGlassLayer {
        get { self[IslandGlassLayerKey.self] }
        set { self[IslandGlassLayerKey.self] = newValue }
    }
}

/// The notch glow: black growing out of the camera housing, solid over it
/// and fading outward, wider to the sides than down (`IslandGlass.glowAlpha`).
/// Anchored on the camera, not the panel: while the outline is a lopsided
/// pill it is drawn `shift` right of the housing, and gets there on the
/// width's spring, so the glow is moved back by the same amount on the same
/// spring and stays put on screen while the panel narrows around it.
private struct NotchGlow: View {
    var housing: CGSize
    var shift: CGFloat

    var body: some View {
        let extent = IslandGlass.glowExtent(housing: housing)
        // An overlay on a flexible clear view, so the glow takes the fill's
        // size and never sets it: wider and deeper than a pill, as a frame it
        // would grow the fill, and the outline clipped to it with it.
        Color.clear.overlay(alignment: .top) {
            if let image = NotchGlowImage.image(housing: housing) {
                Image(decorative: image, scale: NotchGlowImage.scale)
                    .resizable()
                    .frame(width: extent.width, height: extent.height)
                    .offset(x: -shift)
                    .islandCollapseChannel(.width)
            }
        }
    }
}

/// The glow's falloff as an image, built once per housing size: a static
/// bitmap the compositor only has to place, rather than a field redrawn as
/// the panel moves.
@MainActor
private enum NotchGlowImage {
    static let scale: CGFloat = 2
    private static var cache: [String: CGImage] = [:]

    static func image(housing: CGSize) -> CGImage? {
        let key = "\(housing.width)x\(housing.height)"
        if let cached = cache[key] { return cached }
        let mask = IslandGlass.glowMask(housing: housing, scale: scale)
        guard let image = IslandBlackImage.image(width: mask.width, height: mask.height, alpha: mask.alpha) else { return nil }
        cache[key] = image
        return image
    }
}

/// Black at the given alphas (row major from the top, one 0...255 value
/// per pixel) as an image: what the notch glow and Prism's black over the
/// camera are drawn from.
enum IslandBlackImage {
    static func image(width: Int, height: Int, alpha: [UInt8]) -> CGImage? {
        guard width > 0, height > 0, alpha.count == width * height else { return nil }
        // Black, premultiplied: every channel but alpha is zero.
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<alpha.count { pixels[i * 4 + 3] = alpha[i] }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: width, height: height,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }
}

// MARK: - The material

/// Glass, dark: Liquid Glass where there is any, else the HUD material
/// blurred from behind the window. Never sampled or tinted by Isle from the
/// desktop — the panel usually sits over app windows, and the material
/// reads whatever is really there.
///
/// Glass draws the frosted `.regular` variant; Prism the `.clear`, which
/// lets more of the backdrop's colour and light through, and asks for it
/// as a lens. In the window it's drawn in, which never becomes key
/// (`IslandGlassLayer`), Glass stays frosted: the backdrop's shapes and
/// colours come through, its detail doesn't. (In a key window the system
/// lenses the backdrop nearly sharp — which is what a focused reply field
/// used to show for as long as it was focused, and what Prism asks for on
/// purpose.)
/// It is never tinted through `Glass.tint` — black there lightens the glass
/// to grey rather than darkening it — so the shade over it does that. Not
/// `.interactive()`: the panel is a surface with buttons on it, not a
/// control, and shouldn't flex under a click.
private struct IslandGlassMaterial: View {
    /// The outline, so Liquid Glass's rim follows it. The fill clips to it
    /// as well, which is what holds the edge exact while it moves.
    var shape: NotchShape
    /// Liquid Glass's clear variant rather than the frosted.
    var clear: Bool = false
    /// Drawn as a lens (Prism): asks the glass window for the look Liquid
    /// Glass keeps for key windows (`IslandGlassWindow.lensed`). Only that
    /// window answers, so in a preview or a render, where the material is
    /// in the panel's own window, this is the frosted clear glass.
    var lens: Bool = false
    /// How far above the outline's top edge the glass's own top edge is
    /// put (`IslandPrism.topRise`); 0 leaves the glass the outline's shape.
    var rise: CGFloat = 0

    var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear
                .glassEffect(clear ? .clear : .regular, in: IslandGlassOutline(shape: shape, rise: rise))
                // The glass view is that much taller, upward, so the whole
                // of its shape is inside it; the fill's clip and the
                // window's top edge cut it back to the outline.
                .padding(.top, -rise)
                .environment(\.colorScheme, .dark)
                .background(IslandGlassLensSwitch(lens: lens))
        } else {
            IslandVisualEffect()
        }
    }
}

/// The outline as Liquid Glass is given it: the outline itself, or, with a
/// `rise`, the outline carried up past its own top edge by that much, in
/// a rect that much taller.
///
/// A lens has a rim: a line of light just inside its edge, all the way
/// round. Down the walls and round the lip that is the look. Along the
/// top of a panel that hangs from the screen's top edge it is a pale line
/// against the bezel, which the black bar across the band used to cover
/// (Matthew, once the bar had gone: "theres this weird seem at the top").
/// With the glass's top edge above the screen there is no rim to see: the
/// fill is clipped to the real outline, and the window ends there too.
///
/// The walls go straight up into it, without the flares at the outline's
/// top corners. A lens bends what's behind it most round a corner that
/// turns inward, and there it reached above the screen and drew the black
/// it found as a crease in each top corner (Matthew, 24 Dec: "those like
/// creases at the top left and top right"). The flares are still in the
/// clip, and the shade over the glass still fills them.
struct IslandGlassOutline: Shape {
    var shape: NotchShape
    var rise: CGFloat

    /// The outline's own, so the corners move as they do in the clip.
    var animatableData: NotchShape.AnimatableData {
        get { shape.animatableData }
        set { shape.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard rise > 0 else { return shape.path(in: rect) }
        let body = CGRect(x: rect.minX, y: rect.minY + rise, width: rect.width, height: max(rect.height - rise, 0))
        let outline = shape.path(in: body)
        let box = outline.boundingRect
        guard !box.isNull, !box.isEmpty else { return outline }
        // The outline between its walls, and a strip as wide from the top
        // of the taller rect down into it, past where the walls begin.
        let flare = min(max(shape.topCornerRadius - max(shape.crownRadius, 0), 0), min(box.width, box.height) / 2)
        let walls = CGRect(x: box.minX + flare, y: rect.minY, width: box.width - 2 * flare, height: box.maxY - rect.minY)
        guard walls.width > 0 else { return outline }
        return outline.intersection(Path(walls))
            .union(Path(CGRect(x: walls.minX, y: rect.minY, width: walls.width, height: rise + 1)))
    }
}

/// Tells the window the material is drawn in whether its glass is a lens.
/// In every mode, so leaving Prism for another puts the frosted look back.
private struct IslandGlassLensSwitch: NSViewRepresentable {
    var lens: Bool

    func makeNSView(context: Context) -> SwitchView {
        let view = SwitchView()
        view.lens = lens
        return view
    }

    func updateNSView(_ view: SwitchView, context: Context) {
        view.lens = lens
    }

    final class SwitchView: NSView {
        var lens = false { didSet { apply() } }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func apply() {
            (window as? IslandGlassWindow)?.lensed = lens
        }
    }
}

/// `NSVisualEffectView` for macOS 14 and 15. Behind-window blending is what
/// blurs the windows under the panel (the panel window is non-opaque with a
/// clear background, which that needs), and the state is pinned active
/// because Isle is never the active app.
private struct IslandVisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = PassThroughVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = false
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// Never the target of a click. SwiftUI draws the panel's content in the
/// hosting view's own layer, so to AppKit this subview lies on top of every
/// button in the panel; let it take a hit and the panel goes dead.
private final class PassThroughVisualEffectView: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Content on glass

private struct IslandOnGlassKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether the content is drawn on glass rather than black. Set by
    /// NotchRootView on the open panel's content alone.
    var islandOnGlass: Bool {
        get { self[IslandOnGlassKey.self] }
        set { self[IslandOnGlassKey.self] = newValue }
    }
}

private struct IslandHasRibbonKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether the panel has Prism's ribbon along its lip
    /// (`IslandPrism.showsRibbon`). The ribbon is the waveform there, so
    /// the Music face leaves its own bars out.
    var islandHasRibbon: Bool {
        get { self[IslandHasRibbonKey.self] }
        set { self[IslandHasRibbonKey.self] = newValue }
    }
}

/// Secondary text: white at `opacity` on black; on glass brighter
/// (`IslandGlass.liftedOpacity`) and with a soft dark edge
/// (`IslandGlass.textShade`), so it holds over a light window. On black it
/// resolves to exactly `.white.opacity(opacity)`.
struct IslandSecondaryStyle: ShapeStyle {
    var opacity: Double

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        guard environment.islandOnGlass else { return AnyShapeStyle(Color.white.opacity(opacity)) }
        return AnyShapeStyle(
            Color.white.opacity(IslandGlass.liftedOpacity(opacity))
                .shadow(.drop(color: .black.opacity(IslandGlass.textShade), radius: IslandGlass.textShadeRadius))
        )
    }
}

extension ShapeStyle where Self == IslandSecondaryStyle {
    static func islandSecondary(_ opacity: Double) -> IslandSecondaryStyle {
        IslandSecondaryStyle(opacity: opacity)
    }
}

/// A cover's colour or a status's, for words and small marks: on black,
/// the colour; on glass the same colour with a dark edge
/// (`IslandGlass.tintEdge`, `tintShade`), where it used to be a paler
/// colour. On black it resolves to exactly `color`.
struct IslandTintStyle: ShapeStyle {
    var color: Color

    func resolve(in environment: EnvironmentValues) -> AnyShapeStyle {
        guard environment.islandOnGlass else { return AnyShapeStyle(color) }
        return AnyShapeStyle(
            color
                .shadow(.drop(color: .black.opacity(IslandGlass.tintEdge), radius: IslandGlass.tintEdgeRadius))
                .shadow(.drop(color: .black.opacity(IslandGlass.tintShade), radius: IslandGlass.tintShadeRadius))
        )
    }
}

extension ShapeStyle where Self == IslandTintStyle {
    static func islandTint(_ color: Color) -> IslandTintStyle {
        IslandTintStyle(color: color)
    }
}
