//
//  NotchRootView.swift
//
//  Root of the overlay. Draws the notch shape at whatever size the current
//  state calls for and swaps the content inside it.
//
//  The hosting window stays at its maximum size the whole time and only the
//  content resizes — see NotchWindowController for why. That means this view
//  is responsible for reporting its live hit area back up, so clicks outside
//  the visible notch pass through to whatever is underneath.
//

import SwiftUI
import AppKit

struct NotchRootView: View {
    @ObservedObject var viewModel: NotchViewModel

    /// This island's own state — hover, and the geometry of the screen it's
    /// drawn on. One per display; the view model behind it is shared.
    @ObservedObject var island: IslandPresentation

    /// Which part of the island this tree draws (`IslandGlassLayer`): all of
    /// it, or, as Isle runs, the panel without the glass material over a
    /// second tree in a non-key window that draws the material alone. The
    /// material's tree builds no content and makes no haptics; its outline
    /// follows the same state on the same springs.
    var glassLayer: IslandGlassLayer = .all

    /// Reports the currently occupied rect (in this view's coordinate space)
    /// so the window can restrict hit-testing to it. Optional so previews can
    /// build the view without the window controller's hit-test plumbing.
    var onActiveRectChange: ((CGRect) -> Void)? = nil

    private var state: NotchState { island.state }

    /// The notch's *live* frame, sampled from the animating layout rather than
    /// the discrete target `size`. Drives both the reveal of the expanded
    /// content and the hit-test, so neither jumps ahead of the frame.
    @State private var liveSize: CGSize = .zero

    /// The open spring has finished since the island last opened. From then
    /// the content is fully shown whatever `liveSize` last read.
    ///
    /// `liveSize` follows the frame sample by sample, and the last sample of
    /// an animation can be dropped. The hit box is unioned with the target
    /// for that reason; the reveal had nothing like it, so a dropped sample
    /// left a fully grown panel showing bare glass with all of its content
    /// at zero opacity until something moved it again. Matthew saw exactly
    /// that on approval prompts in Prism (18 Nov): the panel open at full
    /// size, no text, no buttons, no gear.
    @State private var openSettled = false

    /// The size the island last started collapsing from, for the collapse's
    /// taper (see `outline`). Snapshotted from the live frame at the moment
    /// of the close rather than recomputed, because the open size a face
    /// would report can change under a collapse already in flight.
    @State private var collapseOrigin: CGSize?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// What the open panel is drawn on. Reduce Transparency takes the glass
    /// modes back to black.
    private var panelBackground: PanelBackground {
        reduceTransparency ? .black : viewModel.panelBackground
    }

    /// Whether this island has been taken off its notch
    /// (`IslandPlacement`). The window is moved for it elsewhere; here it
    /// changes what is drawn (`IslandFloat`): a complete rounded form with
    /// no flares, a capsule when closed, the mode's material all over, and
    /// a grabber where the camera was.
    private var floating: Bool { island.placement.isFloating }

    /// Which way the island opens (`IslandOpening`): off the notch, toward
    /// where there's room; on it, always down.
    private var direction: IslandOpening { floating ? island.opening : .down }

    /// How far the open panel's walls stand in from its frame: the flare's
    /// radius on the notch, nothing off it, where there are no flares and
    /// the frame comes in to the walls (`IslandFloat.openSize`).
    private var wallInset: CGFloat { openFlare }

    /// The open panel's top-corner flare on the notch: Prism's smaller one
    /// (`IslandPrism.notchFlare`), the full one in every other mode, none
    /// off the notch. The frame comes in by what Prism's flare is short of
    /// the full one, so the panel is as wide between its walls in every
    /// mode. Closed, the pill keeps its flares in every mode.
    private var openFlare: CGFloat {
        if floating { return 0 }
        return panelBackground == .prism ? IslandPrism.notchFlare : IslandMotion.openCorners.top
    }

    /// The camera housing the notch glow grows from: with the glow on, in a
    /// mode that has one, and only on a screen with a real notch — and
    /// only on it: off the notch there's no camera under the panel.
    private var glowHousing: CGSize? {
        guard viewModel.panelNotchGlow, panelBackground.growsNotchGlow, !floating,
              let metrics = island.metrics, metrics.hasPhysicalNotch else { return nil }
        return metrics.notchSize
    }

    /// The physical camera housing, for Prism's black over it; nil on a
    /// display without one, where the island hangs from a bare top edge.
    /// (Off the notch too: the fill fades that black out with the lift.)
    private var physicalNotch: CGSize? {
        guard let metrics = island.metrics, metrics.hasPhysicalNotch else { return nil }
        return metrics.notchSize
    }

    /// Horizontal padding inside the collapsed shape: 10 (root) + 4 (collapsed
    /// view), each side. Used to turn content widths into a shape width.
    private static let collapsedHPadding: CGFloat = 28

    private var size: CGSize {
        guard let metrics = island.metrics else { return NotchMetrics.expandedSize }
        if state == .collapsed {
            // Off the notch: one capsule, as wide as what it holds.
            if floating { return FloatingPillLayout.pill(for: viewModel, scope: island.scope).size }
            // Nothing active: collapse to exactly the physical cutout so the
            // island vanishes into the hardware notch. Hover still expands it
            // (the window keeps a hot margin around the notch), so it remains
            // discoverable rather than truly gone.
            if viewModel.isCollapsedIdle {
                return metrics.notchSize
            }
            // Sized to the per-side content: music on the left, Claude on the
            // right, so the shape grows exactly as much as it needs.
            let sides = viewModel.collapsedSideWidths
            return CGSize(
                width: metrics.notchSize.width + sides.leading + sides.trailing + Self.collapsedHPadding,
                height: metrics.notchSize.height
            )
        }
        let open = CGSize(width: metrics.windowSize(for: state).width + 2 * sideLip, height: expandedHeight + lip)
        if floating { return IslandFloat.openSize(docked: open, wallInset: IslandMotion.openCorners.top) }
        // A smaller flare (`openFlare`): the frame comes in by the difference.
        return CGSize(width: open.width - 2 * (IslandMotion.openCorners.top - openFlare), height: open.height)
    }

    /// Prism's wider panel: room each side for its walls' border of clear
    /// glass (`IslandPrism.sideLip`). The content keeps its width.
    private var sideLip: CGFloat {
        panelBackground == .prism ? IslandPrism.sideLip : 0
    }

    /// Prism's lip: clear glass below the content, which only that mode's
    /// open panel has. The content's room is the same in every mode; the
    /// panel is this much taller around it.
    private var lip: CGFloat {
        panelBackground == .prism ? IslandPrism.lip : 0
    }

    /// What Prism's ribbon follows and in which colours. For the tree that
    /// draws the material, which the ribbon is part of (see
    /// `PrismRibbonStrip`).
    private var ribbon: PrismRibbonInput? {
        guard IslandPrism.showsRibbon, panelBackground == .prism, glassLayer != .withoutMaterial else { return nil }
        let subject = ribbonSubject
        return PrismRibbonInput(
            source: viewModel.audioLevelSource,
            listens: viewModel.waveformSource.capturesAudio,
            isPlaying: viewModel.media.isPlaying,
            motion: subject.motion,
            stops: subject.stops,
            open: state.isExpanded,
            reduceMotion: reduceMotion
        )
    }

    /// The ribbon is about what the panel is about. On the Claude face it
    /// is Claude's status, moving as the status does and in its colour.
    /// Everywhere else it is the music, in the cover's colours, while
    /// there is any — and Claude's status when there isn't, so an island
    /// with no music still has a pulse. With neither, the resting streak
    /// in the plain spectrum.
    private var ribbonSubject: (motion: IslandPrism.Motion, stops: [IslandPrism.RGB]) {
        let music = island.scope.isMain ? viewModel.hasMusicActivity : viewModel.hasMusic
        if !island.isDropTarget, island.scope.isMain {
            let kind = viewModel.claudeMarkerKind
            let motion = Self.ribbonMotion(for: kind)
            let onClaude = island.place == .face(.claude)
            if motion != .rest, onClaude || (!music && viewModel.hasClaudeActivity) {
                let design = MarkerStore.shared.design(for: kind)
                // A status with a colour of its own is that colour; one
                // that draws from the palette (working) is the palette.
                let colors = design.colorMode == .fixed
                    ? [Self.rgb(Color(hex: design.fixedColorHex))]
                    : Self.rgb(palette)
                return (motion, IslandPrism.stops(from: colors))
            }
        }
        guard music else { return (.rest, IslandPrism.spectrum) }
        // A cover's colours, or the spectrum when the track has none.
        let stops = viewModel.artworkPalette == nil
            ? IslandPrism.spectrum
            : IslandPrism.stops(from: Self.rgb(viewModel.prismPalette))
        return (viewModel.showsWaveform ? .music : .rest, stops)
    }

    /// How the ribbon moves for a status: the ones that are under way run,
    /// the ones waiting on an answer breathe, a finish crests once, and a
    /// failure holds still. Anything else is no news, and rests.
    private static func ribbonMotion(for kind: MarkerKind) -> IslandPrism.Motion {
        switch kind {
        case .working, .compacting: return .working
        case .needsApproval, .needsQuestion, .planReview: return .attention
        case .done, .success: return .done
        case .apiError, .serverError, .rateLimited, .networkOffline, .warning: return .steady
        case .disconnected, .idle, .waitingInput, .paused: return .rest
        }
    }

    private static func rgb(_ palette: ArtworkPalette) -> [IslandPrism.RGB] {
        [rgb(palette.primary), rgb(palette.accent), rgb(palette.secondary)]
    }

    private static func rgb(_ color: Color) -> IslandPrism.RGB {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return IslandPrism.RGB(r: 1, g: 1, b: 1) }
        return IslandPrism.RGB(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent))
    }

    /// The open panel's height: the standard 146, unless the face on screen
    /// asks for more — a live question seating its options, the agenda its
    /// day — when it grows to that, capped (see `NotchMetrics.panelHeight`).
    /// Only ever read for an expanded state.
    private var expandedHeight: CGFloat {
        // The drop face stands in for whatever face was open, at the
        // standard height, and goes again with the drag.
        if island.isDropTarget, viewModel.acceptsDrops { return NotchMetrics.expandedSize.height }
        let room = NotchMetrics.contentRoom(bandHeight: notchBandHeight)
        guard let face = island.place.face,
              let content = viewModel.faceContentHeight(of: face, room: room) else { return NotchMetrics.expandedSize.height }
        return NotchMetrics.panelHeight(contentHeight: content, bandHeight: notchBandHeight)
    }

    /// The spring for a height change while open — a face growing or
    /// shrinking the panel. The open and close curves, by direction.
    private var panelResizeAnimation: Animation {
        reduceMotion ? .notchCloseReduced
            : expandedHeight > NotchMetrics.expandedSize.height ? .notchOpen : .notchClose
    }

    /// The collapsed sides are asymmetric (Claude's side is usually wider), so
    /// shift the shape to keep the camera cutout centred under the housing.
    private var collapsedShift: CGFloat {
        // Off the notch there's no camera to stay centred under; the window
        // is centred on the widest open panel, and the island is drawn
        // where the opening puts it for its width: centred on the anchor
        // closed and on the window open, or, pinned near an edge, with its
        // end there at the anchor whatever its width. It gets there on the
        // width's spring, with the width, so a pinned end stays put as the
        // island grows and shrinks (`IslandOpening.offset`).
        if floating { return direction.offset(width: size.width, open: state != .collapsed) }
        guard state == .collapsed else { return 0 }
        let sides = viewModel.collapsedSideWidths
        return (sides.trailing - sides.leading) / 2
    }

    /// 0 when fully collapsed, 1 when fully expanded, tracking the animation.
    private var expandProgress: CGFloat {
        var collapsed = island.metrics?.windowSize(for: .collapsed).width ?? 0
        var expanded = NotchMetrics.expandedSize.width
        if floating {
            // Between the capsule as it is now and the panel less its flares.
            collapsed = FloatingPillLayout.pill(for: viewModel, scope: island.scope).size.width
            expanded = IslandFloat.openSize(docked: NotchMetrics.expandedSize, wallInset: IslandMotion.openCorners.top).width
        }
        if state.isExpanded, openSettled { return 1 }
        guard expanded > collapsed, liveSize.width > 0 else { return state.isExpanded ? 1 : 0 }
        return min(max((liveSize.width - collapsed) / (expanded - collapsed), 0), 1)
    }

    /// The expanded content stays fully hidden until the notch is ~65% open,
    /// then fades in over the rest of the travel — so the title, artwork and
    /// controls never show inside a half-grown notch.
    private var expandedContentOpacity: Double {
        Double(min(1, max(0, (expandProgress - 0.65) / 0.3)))
    }

    /// Resolved on the view model — see `NotchViewModel.palette`. Extraction
    /// itself stays cached there (this only picks between the cached artwork
    /// colours and the accent): deriving it here re-ran extraction on every
    /// body evaluation, which both cost real CPU at 30fps and let a near-tied
    /// colour ranking flip frame to frame.
    ///
    /// Prism draws from the cover's colourful colours instead
    /// (`NotchViewModel.prismPalette`), open and closed alike, so the bars
    /// on the pill are the colour of the bars in the panel.
    private var palette: ArtworkPalette {
        panelBackground == .prism ? viewModel.prismPalette : viewModel.palette
    }

    /// Height of the physical camera housing. Content in the expanded panel
    /// has to start below this. Falls back to the common 32pt housing if
    /// metrics aren't available yet, which is safer than falling back to 0 —
    /// guessing low hides content, guessing high only wastes a few points.
    private var notchBandHeight: CGFloat {
        island.metrics?.notchSize.height ?? 32
    }

    var body: some View {
        // Read here, not in the closure: the transaction is built from the
        // state this body was evaluated for.
        let opening = state.isExpanded
        let reduced = reduceMotion
        IslandRiseLayout(rise: floating ? direction.rise : 0, below: NotchMetrics.floatingBelow) {
            // Opening upward, the island stands on the bottom of its window
            // (the shadow's room under it), and grows up from there; growing
            // both ways, it's `rise` of the way down (`IslandRiseLayout`).
            notch
                .offset(x: collapsedShift)
                // The shift exists to centre an asymmetric pill, so it moves
                // with the width.
                .islandCollapseChannel(.width)
                // A swipe lands in an untimed transaction (see
                // `FacePager.settle`): `disablesAnimations`, so the faces swap
                // and the pager re-bases its offset in one frame. The
                // `.animation(value: expandedHeight)` below honours that flag,
                // which left the height snapping to the new face's. Here a
                // swipe's transaction gets the resize spring back for the
                // outline, and the guard on the content inside takes it away
                // again, so only the outline moves.
                //
                // It has to sit here, on the outermost modifier of the notch:
                // measured, a transaction changed on an inner frame (as the
                // scoped `transaction(_:body:)` on the height frame did) leaves
                // the size's animation as the outer transaction had it.
                .transaction { t in
                    guard t.isPanelResize else { return }
                    t.disablesAnimations = false
                    // A swipe's landing brings its own (the faces' spring);
                    // Reduce Motion keeps the plain curve.
                    t.animation = reduceMotion ? panelResizeAnimation : t.panelResizeAnimation ?? panelResizeAnimation
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Open on the open spring. Close on the close spring, marked as a
        // collapse so the outline's width, height and corners each take their
        // own (see `notch`; the close spring is the height's, and is what the
        // content's fade-out runs on) — or, with Reduce Motion, on a plain
        // quick ease with nothing shaped about it: unmarked, the channels
        // stand aside and the outline closes as one frame.
        .transaction(value: state) { t in
            if opening {
                // Once the open has run its course, the reveal stops
                // depending on the last size sample (`openSettled`). Read
                // through the presentation, not `state`: this closure
                // outlives the body it was made in, and an open cut short
                // by a close must not mark the closed island settled.
                // Added before the guard so an unanimated open settles too.
                let island = island
                t.addAnimationCompletion {
                    // A short fade, for the case it exists for: content
                    // still hidden coming up at once would pop.
                    guard island.state.isExpanded else { return }
                    withAnimation(.easeOut(duration: 0.15)) { openSettled = true }
                }
            }
            guard !t.disablesAnimations else { return }
            if opening {
                t.animation = .notchOpen
            } else if reduced {
                t.animation = .notchCloseReduced
            } else {
                t.animation = .notchClose
                t.isIslandCollapse = true
            }
        }
        // A question arriving while the panel is already open (or leaving it),
        // or a move to or from a taller face, changes the height without
        // changing the state; give that its own spring rather than a jump.
        // The same curves, by direction.
        .animation(panelResizeAnimation, value: expandedHeight)
        // (Leaving the notch and coming back to it need nothing here: the
        // placement is changed inside the animation it should run on — the
        // open spring coming loose, the close spring going home — by
        // whatever changes it, and the flares, the corners, the frame and
        // the material all follow that transaction.)
        .onChange(of: state) { previous, current in
            if previous.isExpanded, !current.isExpanded, liveSize.width > 0, liveSize.height > 0 {
                collapseOrigin = liveSize
            }
            // Closing hands the fade back to the live frame, so the content
            // fades out with the shrinking panel and in again on the next open.
            if !current.isExpanded { openSettled = false }
            // Only on the open/close transition itself, not on changes between
            // the two expanded states — those aren't a gesture the user made
            // and buzzing for them would feel random. Once, from the panel.
            guard previous.isExpanded != current.isExpanded, glassLayer != .materialOnly else { return }
            viewModel.playTransitionHaptic()
        }
        .environment(\.islandGlassLayer, glassLayer)
    }

    /// The island's outline, shared by the clip and the fill so the two can
    /// never disagree. While collapsing it carries the sizes it's collapsing
    /// between, which is what lets it taper (see `NotchShape.genie`).
    private var outline: NotchShape {
        var corners = state.isExpanded ? IslandMotion.openCorners : IslandMotion.collapsedCorners
        if state.isExpanded { corners.top = openFlare }
        if state.isExpanded, panelBackground == .prism { corners.bottom = IslandPrism.bottomCornerRadius }
        // Off the notch: no flares, and the top corners as round as the
        // bottom ones — a card open, a capsule closed.
        var crown: CGFloat = 0
        if floating {
            let free = IslandFloat.corners(open: state.isExpanded, prism: panelBackground == .prism, closedHeight: size.height)
            corners = (free.top, free.bottom)
            crown = free.crown
        }
        var genie: NotchShape.Genie?
        // The taper draws the walls in toward the capsule's end: the bottom,
        // where the island hangs from its top. Standing on its bottom edge
        // (opening upward), or growing both ways, it collapses without one.
        if state == .collapsed, !reduceMotion, !floating || direction.hangs, let collapseOrigin {
            genie = NotchShape.Genie(
                expanded: collapseOrigin,
                collapsed: size,
                // No camera band to keep clear of off the notch.
                band: floating ? .zero : island.metrics?.notchSize ?? NotchMetrics.fallbackNotchSize,
                bandShift: collapsedShift
            )
        }
        return NotchShape(topCornerRadius: corners.top, bottomCornerRadius: corners.bottom, crownRadius: crown, genie: genie)
    }

    private var notch: some View {
        ZStack {
            // Holds the ZStack at the full frame the way the fill used to.
            // The fill itself is now `IslandFill`, behind and outside the
            // clip, so it can carry the proximity swell.
            Color.clear

            content
                // Open, the content stands 10pt inside the walls. (The
                // floating capsule insets its own content.)
                .padding(.horizontal, state.isExpanded ? Self.contentInset + wallInset + sideLip : floating ? 0 : 10)
                // Reserve the camera housing's band. Nothing may be drawn in
                // the top `notchHeight` points of the expanded panel — that's
                // physical hardware, and anything placed there is simply
                // invisible rather than merely obscured. Off the notch the
                // band stays, as the panel's header: every face keeps its
                // layout, and the band's middle has the grabber.
                .padding(.top, state.isExpanded ? notchBandHeight + NotchMetrics.contentTopGap : 0)
                .padding(.bottom, state.isExpanded ? 8 + lip : 0)

            // The way home, inside a face (only when there is more than one
            // face, so there's a home to go back to). In the housing band to
            // the right of the physical cutout: that band is ordinary screen,
            // not hardware, and nothing else uses it — the waveform sits
            // below it. Inside the ZStack so it clips to the notch outline;
            // opacity-gated so it fades in with the rest of the expanded
            // content instead of popping mid-animation.
            //
            // It comes and goes with the tile moves under it, on their spring
            // (see `TileMorph`), rather than popping as the face starts.
            ZStack {
                if glassLayer == .materialOnly {
                    EmptyView()
                } else if state.isExpanded, island.showsHome, !island.isDropTarget, let face = island.place.face {
                    NotchCrumb(face: face, attention: viewModel.needsYouElsewhere) {
                        viewModel.selectHome()
                    }
                    .frame(height: notchBandHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.trailing, Self.crumbInset + wallInset + sideLip)
                    .opacity(expandedContentOpacity)
                    .transition(.opacity)
                } else if state.isExpanded, island.place == .home || !island.showsHome, !island.isDropTarget {
                    // On Home the same spot holds Settings — and on the one
                    // face of an island with no Home, which has no way home
                    // to sit there and would otherwise have no gear at all. Its right edge
                    // sits where the crumb's does (the crumb's label carries
                    // its own 4pt inset; the gear's 22pt target is centred).
                    NotchSettingsButton()
                        .frame(height: notchBandHeight)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.trailing, Self.crumbInset + wallInset - 5 + sideLip)
                        .opacity(expandedContentOpacity)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.28) : .tileMorph, value: island.place == .home)

            // Off the notch, where the camera was: the grabber. The band's
            // middle is clear on every face — it was hardware — so nothing
            // has to move for it. Drawn, not pressed: a click on it (closing
            // the panel to its capsule) and a drag of it (moving the panel)
            // are `IslandCarry`'s, over a target a good deal bigger than the
            // bar (`IslandFloat.grabberTarget`).
            if glassLayer != .materialOnly, floating, state.isExpanded {
                IslandGrabber(size: IslandFloat.grabber)
                    .frame(height: notchBandHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .environment(\.islandOnGlass, panelBackground.isGlass)
                    .opacity(expandedContentOpacity)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        // Where the controls that grow under the pointer are (`.hoverGrow`),
        // for the tracker. Not from the material's window, which lays out no
        // controls and would tell the tracker there are none.
        .overlayPreferenceValue(HoverGrowKey.self) { items in
            if glassLayer != .materialOnly, state.isExpanded {
                HoverTargetsLayer(items: items, tracker: island.hover)
            }
        }
        .environment(\.hoverTracker, glassLayer == .materialOnly ? nil : island.hover)
        .environment(\.ownPressAreas, glassLayer == .materialOnly ? nil : island.ownPresses)
        // Off the notch and open, the roof: the header and everything under
        // it this much lower, in a panel that much taller
        // (`IslandFloat.openSize`).
        .padding(.top, floating && state.isExpanded ? IslandFloat.roof : 0)
        // A swipe's face swap stays instant for everything inside the
        // outline, though the notch's outermost modifier (in `body`) gives
        // the swipe's transaction an animation for the outline's sake.
        .transaction { t in
            guard t.isPanelResize else { return }
            t.disablesAnimations = true
            t.animation = nil
        }
        // Width and height as separate animatable lengths, each under its
        // own channel, so a collapse runs them on separate springs: the
        // width leads, the height follows. Not plain `.frame`s — see
        // `IslandOutlineLength` for why those moved in lockstep. Outside a
        // collapse both lengths snap and the layout animates the size
        // change as one frame, as it always did.
        .modifier(IslandOutlineLength(axis: .horizontal, length: size.width))
        .islandCollapseChannel(.width, snaps: true)
        .modifier(IslandOutlineLength(axis: .vertical, length: size.height))
        .islandCollapseChannel(.height, snaps: true)
        // Clip everything to the notch outline. The expanded content is laid
        // out at its full width the instant the state flips, but the frame
        // only reaches that width at the end of the animation — without this
        // the content spills out of a still-growing notch.
        .clipShape(outline)
        // Flat black on both tabs — the ambient artwork/Claude wash was
        // removed, so nothing tints the panel behind the content — or, in a
        // glass mode, black that blends to glass while open. Drawn
        // outside the clip so the collapsed island can swell a few points as
        // the pointer nears; never part of the hit rect below.
        .background(alignment: .top) {
            IslandFill(
                proximity: island.proximity,
                shape: outline,
                size: size,
                active: state == .collapsed,
                background: panelBackground,
                opened: state.isExpanded,
                housing: glowHousing,
                housingShift: collapsedShift,
                rise: floating ? direction.rise : 0,
                pin: floating ? direction.pin : .centre,
                notch: physicalNotch,
                ribbon: ribbon,
                floating: floating,
                bleed: island.bleed
            )
        }
        // The line that runs round the outline while the island is held.
        .overlay(alignment: .top) {
            // From the edge furthest from the capsule: the bottom, or the
            // top of a panel that opened upward.
            DetachTrace(model: island.detachTrace, outline: outline, size: size, fromTop: floating && direction.rise > 0.5)
        }
        // The corners lead the collapse: the clip's and the fill's radii.
        .islandCollapseChannel(.corners)
        // Hit region is the full bounding rectangle, not the notch outline. The
        // outline's top edge sits at the screen edge and its top corners are
        // carved inward by the concave flares, so the corners of the island
        // would otherwise be dead to the mouse.
        //
        // Hover itself is not read here. `.onHover` knows only this rect, and
        // both halves of the hover rule now live outside it: opening wants a
        // lip below the island (and a sideways sweep across it *not* to count),
        // closing wants a pad around the panel. NotchWindowController owns
        // both — see `handlePointerMove`.
        .contentShape(Rectangle())
        .background(
            GeometryReader { proxy in
                // Tracks the *animating* frame, for the content reveal and the
                // hit box (see `activeRect`). Unioned with the discrete target
                // there, so a dropped final sample can never leave the region
                // stuck smaller than the settled notch.
                Color.clear
                    .onAppear { liveSize = proxy.size }
                    .onChange(of: proxy.size) { _, s in liveSize = s }
            }
        )
        .onAppear { onActiveRectChange?(activeRect) }
        .onChange(of: activeRect) { _, rect in onActiveRectChange?(rect) }
    }

    /// The notch's clickable region in the hosting view's coordinate space
    /// (top-left origin). The union of the discrete target frame and the live
    /// animating frame, so the hit box *follows the animation* instead of
    /// snapping: on open the target leads, so it's interactive at full size at
    /// once; on close the live frame lags the target down, so the shrinking
    /// panel stays hittable (and clicks pass through the area it has vacated)
    /// right until it settles — rather than the region collapsing out from under
    /// a panel that's still visibly on screen. The union also self-heals if a
    /// final animation sample is dropped: the target keeps the settled size live.
    private var activeRect: CGRect {
        let target = frameRect(for: size)
        guard liveSize.width > 0, liveSize.height > 0 else { return target }
        return target.union(frameRect(for: liveSize))
    }

    /// A centred notch frame of the given size, in the hosting view's top-left
    /// space, carrying the collapsed shift that keeps the cutout under the camera.
    private func frameRect(for s: CGSize) -> CGRect {
        let hostWidth = island.metrics?.maximumFrame.width ?? NotchMetrics.expandedSize.width
        let hostHeight = island.metrics?.maximumFrame.height ?? NotchMetrics.expandedSize.height
        return CGRect(
            x: (hostWidth - s.width) / 2 + collapsedShift,
            // Standing on the window's bottom (the shadow's room under it)
            // when it opens upward; `rise` of the way there growing both
            // ways (`IslandRiseLayout`).
            y: floating ? direction.drop(in: hostHeight - NotchMetrics.floatingBelow, height: s.height) : 0,
            width: s.width,
            height: s.height
        )
    }

    @ViewBuilder
    private var content: some View {
        if glassLayer == .materialOnly {
            // The material's window draws no content.
            EmptyView()
        } else if state.isExpanded {
            let glass = panelBackground.isGlass
            ExpandedNotchView(viewModel: viewModel, island: island, palette: palette)
                .environment(\.islandOnGlass, glass)
                .environment(\.islandHasRibbon, panelBackground == .prism && IslandPrism.showsRibbon)
                .environment(\.islandFloating, floating)
                // Opacity gated on how far the notch has actually opened; the
                // transition still handles the fade-out on collapse.
                .opacity(expandedContentOpacity)
                .transition(.opacity)
        } else {
            // On the notch the pill is black in every mode. Off it, it is
            // the mode's material, so its content gets glass's lifts too.
            let glass = floating && panelBackground.isGlass
            CollapsedNotchView(viewModel: viewModel, island: island, palette: palette)
                .environment(\.islandOnGlass, glass)
                .transition(.opacity)
        }
    }

    // MARK: - Crumb

    /// How far inside the panel's walls the open content stands.
    private static let contentInset: CGFloat = 10

    /// Inset of the crumb from the panel's right wall: the content's 10
    /// plus the waveform's own 4, so the crumb ends on the waveform's right
    /// edge in the band just above it. (From the frame's edge, on the
    /// notch, that is 26: the wall stands the flare's 12 inside it.)
    private static let crumbInset: CGFloat = contentInset + 4
}

// MARK: - Previews

#if DEBUG
/// Full-app canvas preview of the notch overlay. Live and interactive — the
/// home grid and the crumb work, so the alert override can be exercised
/// right in the canvas. No subsystems start (the view model is only
/// constructed, never `start()`ed), so nothing touches audio or the adapter.
private enum NotchPreview {
    /// A view model and the one island in front of it, wired the way
    /// `NotchWindowController` wires them for a real screen.
    @MainActor
    static func island(
        _ configure: (NotchViewModel) -> Void = { _ in }
    ) -> (NotchViewModel, IslandPresentation) {
        // Isolated defaults so a preview never reads or writes the real prefs.
        let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.preview")!)
        settings.mode = .both            // show both sources + the home grid
        let vm = NotchViewModel(settings: settings)
        let island = IslandPresentation(content: vm)
        if let screen = NSScreen.main {
            island.metrics = NotchMetrics(screen: screen)
        }
        configure(vm)
        return (vm, island)
    }
}

/// Backdrop so the black notch reads against something, sized to the panel's
/// full width with room below for the expanded panel to hang into.
private struct NotchPreviewStage<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .frame(width: NotchMetrics.expandedSize.width + 120, height: 300)
            .background(
                LinearGradient(
                    colors: [Color(white: 0.32), Color(white: 0.06)],
                    startPoint: .top, endPoint: .bottom
                )
            )
    }
}

#Preview("Notch — live alert (face switch)") {
    // A live approval auto-jumps to the Claude face; go Home and pick Music
    // in the canvas to confirm the manual override sticks.
    let (vm, island) = NotchPreview.island { $0.claudeState = .needsApproval }
    return NotchPreviewStage {
        NotchRootView(viewModel: vm, island: island)
    }
}

/// Runs the toast cycle live in the canvas. A view of its own so the loop is
/// owned by something with a lifetime — started in `.task`, cancelled when the
/// canvas tears the preview down, rather than left spinning behind it.
private struct ToastPreviewLoop: View {
    @ObservedObject var viewModel: NotchViewModel
    let island: IslandPresentation

    var body: some View {
        NotchRootView(viewModel: viewModel, island: island)
            .task { await viewModel.runPreviewToastLoop() }
    }
}

/// The one to watch: every toast on a loop, through the real queue and the
/// real timers, with Claude working underneath so each toast is seen taking the
/// island and handing it back.
#Preview("Notch — toasts (live)") {
    // Something for the toast to displace and return to. `working` is ambient,
    // so it doesn't suppress the toast the way an approval would — see
    // `NotchViewModel.showsToast`.
    let (vm, island) = NotchPreview.island { $0.claudeState = .working }
    return NotchPreviewStage {
        ToastPreviewLoop(viewModel: vm, island: island)
    }
}

/// Stills, for checking copy, colour and width without waiting for the cycle.
#Preview("Notch — toasts (stills)") {
    let pinned = NotchViewModel.previewToasts().map { toast in
        NotchPreview.island { $0.pinPreviewToast(toast) }
    }
    return VStack(spacing: 10) {
        ForEach(Array(pinned.enumerated()), id: \.offset) { _, pair in
            NotchRootView(viewModel: pair.0, island: pair.1)
                .frame(height: 40)
        }
    }
    .frame(width: NotchMetrics.expandedSize.width + 120)
    .padding(.vertical, 16)
    .background(
        LinearGradient(
            colors: [Color(white: 0.32), Color(white: 0.06)],
            startPoint: .top, endPoint: .bottom
        )
    )
}

#Preview("Notch — resting") {
    let (vm, island) = NotchPreview.island()
    return NotchPreviewStage {
        NotchRootView(viewModel: vm, island: island)
    }
}
#endif
