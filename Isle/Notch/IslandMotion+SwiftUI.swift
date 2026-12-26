//
//  IslandMotion+SwiftUI.swift
//
//  The island's motions as SwiftUI sees them: the springs as `Animation`s,
//  the transaction flag that gives the collapse its per-channel timing, and
//  the fill that carries the proximity swell — and, off the notch, the
//  edge a black island needs over a dark window. The numbers are in
//  IslandMotion.swift and IslandFloat.swift.
//
//  Nothing here runs on a clock. The collapse is three springs SwiftUI runs
//  for the length of the close and no longer — the outline's width and
//  height as `IslandOutlineLength`s, so for those ~0.35s the outline is laid
//  out at each in-between size; every other size change stays a plain frame
//  change, laid out once and animated by SwiftUI. The swell is a spring
//  started by a stepped reading that changes a handful of times per approach
//  (see `ProximityGate`) and is applied as a render transform, so the
//  island's layout and hit rect never see it.
//

import SwiftUI

extension Animation {
    init(_ spring: IslandMotion.Spring) {
        self = .spring(response: spring.response, dampingFraction: spring.dampingFraction, blendDuration: 0)
    }

    /// Reduce Motion's close: a plain quick ease, nothing shaped, nothing
    /// past the target.
    static var notchCloseReduced: Animation {
        .easeOut(duration: IslandMotion.reducedCloseDuration)
    }

    static var islandSwell: Animation { Animation(IslandMotion.swell) }
}

// MARK: - The collapse's channels

/// Marks the transaction of an open-to-collapsed change, so the modifiers
/// that make up the outline can each swap in their own spring for it (see
/// `islandCollapseChannel`). Set only by NotchRootView's state transaction,
/// and never with Reduce Motion; every other animated change — a toast
/// widening the pill, a face growing the panel — animates as it did before
/// the channels existed.
private struct IslandCollapseKey: TransactionKey {
    static let defaultValue = false
}

extension Transaction {
    var isIslandCollapse: Bool {
        get { self[IslandCollapseKey.self] }
        set { self[IslandCollapseKey.self] = newValue }
    }
}

/// Marks a face change made inside an otherwise untimed transaction — a
/// swipe landing, which swaps the face and re-bases the pager's offset in
/// one frame so nothing on screen jumps. The panel's height still has to
/// move to the new face's (Agenda is taller than Music): NotchRootView gives
/// the flagged transaction the resize spring on the notch's outermost
/// modifier, and takes it away again on the content inside, so only the
/// outline moves.
private struct PanelResizeKey: TransactionKey {
    static let defaultValue = false
}

/// The curve a flagged resize runs on, when it isn't NotchRootView's own
/// resize spring: a swipe landing gives the height the faces' spring
/// (`IslandMotion.faceSettle`), so the face and the height arrive together.
private struct PanelResizeAnimationKey: TransactionKey {
    static let defaultValue: Animation? = nil
}

extension Transaction {
    var isPanelResize: Bool {
        get { self[PanelResizeKey.self] }
        set { self[PanelResizeKey.self] = newValue }
    }

    var panelResizeAnimation: Animation? {
        get { self[PanelResizeAnimationKey.self] }
        set { self[PanelResizeAnimationKey.self] = newValue }
    }
}

enum IslandCollapseChannel {
    case width, height, corners

    var animation: Animation {
        switch self {
        case .width: Animation(IslandMotion.collapseWidth)
        case .height: Animation(IslandMotion.collapseHeight)
        case .corners: Animation(IslandMotion.collapseCorners)
        }
    }
}

/// The animation a transaction carried before the first collapse channel
/// replaced it, so whatever a channel wraps can be given it back (see
/// `IslandOutlineLength`). Stashed once, by the outermost channel.
private struct CollapseStashKey: TransactionKey {
    static let defaultValue: Animation?? = nil
}

extension Transaction {
    fileprivate var collapseStash: Animation?? {
        get { self[CollapseStashKey.self] }
        set { self[CollapseStashKey.self] = newValue }
    }

    /// The animation from before any collapse channel touched this
    /// transaction.
    fileprivate var animationBeforeChannels: Animation? {
        collapseStash ?? animation
    }
}

extension View {
    /// During a collapse, animate what this wraps on `channel`'s spring.
    ///
    /// Outside a collapse: a channel over a render value (the corners, the
    /// shift) passes the transaction through. A channel over an
    /// `IslandOutlineLength` (`snaps: true`) takes the animation away
    /// instead, so that length goes to its new value at once and the size
    /// change animates the way any frame change does — by the layout's own
    /// geometry animation, on the transaction outside the notch. That keeps
    /// the open, a face growing the panel and a toast widening the pill
    /// exactly as they were.
    func islandCollapseChannel(_ channel: IslandCollapseChannel, snaps: Bool = false) -> some View {
        transaction { t in
            let original = t.animationBeforeChannels
            if t.collapseStash == nil { t.collapseStash = .some(original) }
            if t.isIslandCollapse, original != nil {
                t.animation = channel.animation
            } else if snaps {
                t.animation = nil
            } else {
                t.animation = original
            }
        }
    }
}

/// One axis of the island's outline frame, as an animatable value.
///
/// Why this and not `.frame(width:)`: a frame's size change is animated by
/// SwiftUI's layout as one geometry — width and height together, on
/// whichever transaction reaches the layout first — so per-axis
/// transactions around two `.frame`s still drew them in lockstep (measured:
/// width and height reached 90% of the collapse in the same frame). An
/// `Animatable` modifier is interpolated on its own, with the animation of
/// the transaction its input changed in, and lays out the in-between
/// lengths itself; two of them, each under its own channel, really do run
/// on two springs.
///
/// What it wraps gets the transaction's original animation back (see
/// `islandCollapseChannel`), so the content's own transitions run as they
/// would without the channels.
struct IslandOutlineLength: ViewModifier, Animatable {
    var axis: Axis
    var length: CGFloat

    var animatableData: CGFloat {
        get { length }
        set { length = newValue }
    }

    func body(content: Content) -> some View {
        content
            .transaction { t in
                if let original = t.collapseStash { t.animation = original }
            }
            .frame(
                width: axis == .horizontal ? length : nil,
                height: axis == .vertical ? length : nil
            )
    }
}

// MARK: - The swell

/// One island's proximity reading, published on its own so a change
/// re-evaluates only the fill below — not the root view and the faces, which
/// observe `IslandPresentation` itself.
@MainActor
final class IslandProximityModel: ObservableObject {
    @Published var reading: IslandProximity = .rest
}

/// The island's fill, swollen and leaning by the proximity reading: flat
/// black, or in a glass mode (`PanelBackground`) black that blends to glass
/// while the island is open.
///
/// It's the only fill: drawn behind the clipped content, outside the clip,
/// so it can reach a few points past the outline the content and the hit
/// rect use. The growth is a `scaleEffect` anchored on the top edge — a
/// render transform over the same path the clip uses, so the top stays
/// flush with the screen, the taper and corners match the clip exactly, and
/// a change costs no layout.
///
/// Off the notch the swell still grows from the top edge, though nothing
/// there is flush with a screen: the island's top edge is its window's
/// (see `IslandPlacement`), so a capsule swelling about its middle would
/// have its upper half cut off by the window.
struct IslandFill: View {
    @ObservedObject var proximity: IslandProximityModel
    var shape: NotchShape
    /// The outline's settled size, which the swell is measured against.
    var size: CGSize
    /// Collapsed and allowed to swell. False takes the swell back to rest.
    var active: Bool
    /// What the open panel is drawn on. Black is the plain black fill; the
    /// glass modes draw `IslandGlassFill`, which is that same black while
    /// closed and blends to glass as the island opens.
    var background: PanelBackground = .black
    /// Whether the island is open, for the glass blend.
    var opened: Bool = false
    /// The physical camera housing to grow the notch glow from (nil for no
    /// glow), and how far right of it the outline is drawn.
    var housing: CGSize? = nil
    var housingShift: CGFloat = 0
    /// Off the notch, how much of its growth goes above the capsule
    /// (`IslandOpening.rise`): opening upward it stands on its bottom edge,
    /// so the swell grows from there instead of from the top; growing both
    /// ways, from the same height on the capsule the panel does.
    var rise: CGFloat = 0
    /// Off the notch and pinned to one side (`IslandOpening.pin`): the
    /// swell grows from that end, and leans only away from it, so the end
    /// stays where the island was put — against a screen edge, perhaps.
    /// Leaning toward a pointer, it grows from the same point the open
    /// panel does.
    var pin: IslandOpening.Pin = .centre
    /// The physical camera housing, which Prism keeps black whatever the
    /// glow's setting; nil on a display without one.
    var notch: CGSize? = nil
    /// What Prism's ribbon follows; nil in every other mode.
    var ribbon: PrismRibbonInput? = nil
    /// Whether the island is off its notch (`IslandPlacement`): glass all
    /// over, closed as well as open, or black with an edge of its own.
    var floating: Bool = false
    /// The cover's colours, for Mu's edge; none without a cover.
    var edgeColors: [Color] = []
    /// The notch's black on the island as it's carried near the notch
    /// (`IslandBleedStain`); nil draws none.
    var bleed: IslandBleedModel? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.islandGlassLayer) private var glassLayer

    var body: some View {
        let reading = active && !reduceMotion ? proximity.reading : .rest
        let swell = reading.swell
        surface
            // Over the rim and the glass, under the content: the panel's
            // tree only (the glass window's is the material).
            .overlay {
                if let bleed, glassLayer != .materialOnly {
                    IslandBleedStain(model: bleed, shape: shape, floating: floating)
                }
            }
            .animation(.islandSwell) { fill in
                fill
                    .scaleEffect(
                        x: size.width > 0 ? 1 + 2 * swell.width / size.width : 1,
                        y: size.height > 0 ? 1 + swell.height / size.height : 1,
                        anchor: swellAnchor
                    )
                    .offset(x: lean(reading.leanOffset))
            }
    }

    /// Where the swell grows from: the edge the island hangs from or
    /// stands on, at its middle or at its pinned end.
    private var swellAnchor: UnitPoint {
        UnitPoint(x: pin.fraction, y: rise)
    }

    /// The lean toward the pointer, never toward the pinned end.
    private func lean(_ offset: CGFloat) -> CGFloat {
        switch pin {
        case .centre, .lean: return offset
        case .leading: return max(offset, 0)
        case .trailing: return min(offset, 0)
        }
    }

    @ViewBuilder
    private var surface: some View {
        if background.isGlass {
            IslandGlassFill(
                background: background,
                shape: shape,
                opened: opened,
                housing: housing,
                housingShift: housingShift,
                notch: notch,
                ribbon: ribbon,
                floating: floating,
                edgeColors: edgeColors
            )
        } else if glassLayer == .materialOnly {
            // The glass window has no glass to draw in Black.
            Color.clear
        } else {
            shape.fill(.black)
                // Off the notch: a soft shadow under it and a hairline
                // round it. Each comes and goes with the placement, on the
                // spring that morphs the outline. By opacity, not by being
                // put in and taken out: a view on its way out keeps the
                // shape it had, and the old outline's rim and shadow would
                // hang there fading while the island changed under them.
                // At no opacity nothing of them is drawn.
                .background {
                    IslandShadow(shape: shape)
                        .opacity(floating ? 1 : 0)
                }
                .overlay {
                    IslandRim(shape: shape, opacity: IslandFloat.rimOpacity)
                        .opacity(floating ? 1 : 0)
                }
        }
    }
}

// MARK: - The island's edge, off the notch

/// The hairline just inside a floating island's outline: on the notch the
/// island runs into the bezel and needs no edge; over a dark window, off
/// it, black would have none (`IslandFloat.rimOpacity`) and dark glass
/// next to none (`glassRimOpacity`).
struct IslandRim: View {
    var shape: NotchShape
    var opacity: Double

    var body: some View {
        // Centred on the outline and clipped to it, so the inner half
        // shows: a hairline that follows the outline exactly as it moves.
        shape
            .stroke(.white.opacity(opacity), lineWidth: IslandFloat.rimWidth)
            .clipShape(shape)
            .allowsHitTesting(false)
    }
}

/// The shadow under a floating black island: the outline's own, soft and
/// cast downward, growing from nothing at the top edge.
///
/// The island's top edge is its window's (the window is never resized, and
/// the island hangs from its top — see `IslandPlacement`), so a shadow all
/// round would be cut off square along the top. Rising from nothing there
/// over `IslandFloat.shadowRise`, it reads as light from above and there
/// is nothing to cut. To the sides and below it has `shadowReach` of room,
/// which the window has in every state (see the tests).
private struct IslandShadow: View {
    var shape: NotchShape

    var body: some View {
        let reach = IslandFloat.shadowReach
        shape
            .fill(.black)
            .shadow(color: .black.opacity(IslandFloat.shadowOpacity), radius: IslandFloat.shadowRadius, y: IslandFloat.shadowDrop)
            // Room for the shadow inside the mask's bounds, then given
            // back, so the fill's own layout is the outline's.
            .padding(.horizontal, reach.side)
            .padding(.bottom, reach.below)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: IslandFloat.shadowRise)
                    Color.black
                }
            }
            .padding(.horizontal, -reach.side)
            .padding(.bottom, -reach.below)
            .allowsHitTesting(false)
    }
}
