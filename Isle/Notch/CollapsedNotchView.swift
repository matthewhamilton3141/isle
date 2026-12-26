//
//  CollapsedNotchView.swift
//
//  Resting state: sits either side of the physical camera housing.
//
//  Nothing may be drawn in the middle — that's where the actual camera is.
//  So this is a left cluster, a spacer the width of the cutout, and a right
//  cluster. The camera itself acts as the divider for the music: the album on its left,
//  the waveform on its right. Claude (its icon, and a status word if asked
//  for) is at the right end, past a hairline, so it comes and goes without
//  the music moving. The
//  per-side widths come from the view model (CollapsedSize) so the shape is
//  sized and centred to match.
//
//  Off the notch there's no camera to sit either side of: the same pieces
//  are laid out as one capsule (CollapsedNotchView+Floating.swift).
//

import SwiftUI

struct CollapsedNotchView: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject var island: IslandPresentation
    /// The cover's colours (or the accent's), the same on glass as on
    /// black: the bars, the dots and the words in them are one palette
    /// wherever the island is. On glass they carry a dark edge instead of
    /// a lighter colour (`EqualizerStyle.onGlass`, `IslandTintStyle`).
    var palette: ArtworkPalette

    /// Whether the pill is drawn on glass: only off the notch, in a glass
    /// mode (see NotchRootView). On the notch the pill is always black.
    @Environment(\.islandOnGlass) var onGlass

    private var cutoutWidth: CGFloat {
        island.metrics?.notchSize.width ?? 0
    }

    var body: some View {
        if island.placement.isFloating {
            floatingPill
        } else {
            docked
        }
    }

    private var docked: some View {
        let sides = viewModel.collapsedSideWidths
        return HStack(spacing: 0) {
            // The cutout gap sits between each cluster and the camera, so the
            // clusters tuck against the housing with a little air and the album
            // pulls back toward the outer edge (rather than sitting flush).
            leading
                .padding(.trailing, CollapsedSize.cutoutGap)
                .frame(width: sides.leading, alignment: .trailing)

            // Dead zone over the camera housing.
            Color.clear
                .frame(width: cutoutWidth)

            trailing
                .padding(.leading, CollapsedSize.cutoutGap)
                .frame(width: sides.trailing, alignment: .leading)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Left (the album, the timer)

    @ViewBuilder
    private var leading: some View {
        if let toast = viewModel.collapsedToast {
            // A toast borrows the whole island rather than taking a third
            // seat: its symbol sits in the album cover's footprint, so
            // whatever was there slides back into exactly the same spot when
            // the toast ends.
            toastSymbol(toast)
        } else if viewModel.claudeAtEnd || viewModel.hasMusicActivity {
            // The album, then the timer. One branch whether or not Claude is
            // here, so the album is the same view and never moves for it.
            HStack(spacing: CollapsedSize.gap) {
                if viewModel.hasMusicActivity { artworkThumbnail }
                if viewModel.hasPomodoroActivity { pomodoroCluster }
            }
        } else if viewModel.isClaudeSolo {
            // Claude solo with its word: the two straddle the camera, the icon
            // in the album cover's footprint.
            claudeIcon
        } else if viewModel.isPomodoroSolo {
            // Timer solo: the ring takes the same footprint for the same reason.
            pomodoroRing(size: CollapsedSize.album)
        } else {
            EmptyView()
        }
    }

    // MARK: - Right (the waveform, Claude)

    @ViewBuilder
    private var trailing: some View {
        if let toast = viewModel.collapsedToast {
            toastText(toast)
        } else if viewModel.claudeAtEnd || viewModel.hasMusicActivity {
            // The waveform by the camera, then Claude at the end, past a
            // hairline. With the waveform off its seat is held only while
            // Claude isn't here to take it (see NotchViewModel.waveSlot).
            HStack(spacing: 0) {
                if viewModel.hasMusicActivity, viewModel.showsWaveform || !viewModel.hasClaudeActivity {
                    waveformSlot
                }
                if viewModel.hasClaudeActivity {
                    if viewModel.waveSlot > 0 {
                        Capsule()
                            .fill(.islandSecondary(IslandFloat.dividerOpacity))
                            .frame(width: IslandFloat.divider.width, height: IslandFloat.divider.height)
                            .padding(.horizontal, CollapsedSize.dividerGap)
                    }
                    claudeIcon
                    if !viewModel.collapsedStatusText.isEmpty {
                        statusText.padding(.leading, CollapsedSize.gap)
                    }
                }
            }
        } else if viewModel.isClaudeSolo {
            // Claude solo with its word: the icon is on the left.
            // A live timer tags along after the word.
            HStack(spacing: CollapsedSize.gap) {
                if !viewModel.collapsedStatusText.isEmpty { statusText }
                if viewModel.pomodoroOnTrailingSide {
                    pomodoroCluster
                }
            }
        } else if viewModel.isPomodoroSolo {
            // Timer solo: only the clock here; the ring is on the left.
            pomodoroClock
        } else {
            EmptyView()
        }
    }

    /// The waveform, or an empty frame of the same size when it's switched
    /// off. Without Claude only: the empty seat is what keeps the album and the
    /// waveform's place even either side of the camera.
    @ViewBuilder
    private var waveformSlot: some View {
        if viewModel.showsWaveform {
            equalizer(width: CollapsedSize.wave)
        } else {
            Color.clear.frame(width: CollapsedSize.wave, height: 20)
        }
    }

    // MARK: - Toast

    /// Toast glyphs are sized by *point size*, not fitted to a box.
    ///
    /// Fitting each symbol into a fixed rect overrode the proportions SF
    /// Symbols is drawn at: `battery.100percent` is twice as wide as it is
    /// tall, so it hit the width limit and came out 11pt high, while
    /// `bolt.fill` hit the height limit and came out 15.8 — the bolt rendered
    /// 44% taller than the battery beside it. A point size is the size every
    /// symbol in the set is designed to agree at.
    ///
    /// 12 is the ceiling for a 22pt slot: the widest glyph, `beats.studiobuds`,
    /// is 20.4pt of ink at 12 and 22.1 at 13, which overhangs. This Mac's
    /// `macbook.gen2` is 17.6.
    private static let toastGlyphPointSize: CGFloat = 12

    /// The slot every glyph is centred in, so the wide ones and the narrow
    /// ones share one optical centre — which lands where the album artwork's
    /// centre is, so nothing shifts when a toast takes the island and gives it
    /// back. Tall enough for the tallest glyphs at this point size
    /// (`computermouse.fill`, `airpodsmax`, 16pt) without clipping.
    static let toastGlyphSlot = CGSize(width: CollapsedSize.album, height: 18)

    /// The rune is hand-drawn, so it has no point size to inherit — 16 puts it
    /// between `headphones` (15) and `computermouse.fill` (16) at the same
    /// setting, which are the glyphs it appears alongside.
    private static let toastRuneHeight: CGFloat = 16

    func toastSymbol(_ toast: IslandToast, slot: CGSize = toastGlyphSlot) -> some View {
        Group {
            if let name = toast.symbolName {
                // Nudged onto its own ink rather than its layout box — see
                // GlyphInk for why the two aren't the same place.
                let ink = GlyphInk.centeringOffset(
                    for: name, pointSize: Self.toastGlyphPointSize
                )
                Image(systemName: name)
                    .font(.system(size: Self.toastGlyphPointSize, weight: .semibold))
                    .foregroundStyle(toast.tint)
                    .offset(x: -ink.width, y: -ink.height)
            } else {
                BluetoothRune.view(height: Self.toastRuneHeight, tint: toast.tint)
            }
        }
        // Centres both axes for every glyph, whatever its own proportions.
        .frame(width: slot.width, height: slot.height)
    }

    func toastText(_ toast: IslandToast, fontSize: CGFloat = CollapsedSize.statusFontSize) -> some View {
        Text(toast.text)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(toast.tint)
            .lineLimit(1)
            .fixedSize()
            // Crossfade between consecutive toasts (charging → device level)
            // so the island resizes around a soft swap rather than a hard cut,
            // matching how the Claude status word rotates.
            .contentTransition(.opacity)
    }

    // MARK: - Pieces

    /// Claude's icon on the notch: a little smaller than the album cover, in
    /// the middle of the cover's footprint, so the sides measure the same.
    private var claudeIcon: some View {
        claudeDots(size: CollapsedSize.claude)
            .frame(width: CollapsedSize.album, height: CollapsedSize.album)
    }

    func claudeDots(size: CGFloat) -> some View {
        ClaudeStatusGlyphView(
            state: viewModel.claudeState,
            kind: viewModel.claudeMarkerKind,
            palette: palette,
            tint: viewModel.workingTint
        )
        .frame(width: size, height: size)
        // The word, when it's drawn, says it.
        .accessibilityElement()
        .accessibilityLabel("Claude: \(viewModel.collapsedStatusWord)")
        .accessibilityHidden(!viewModel.collapsedStatusText.isEmpty)
    }

    private var statusText: some View { statusText(fontSize: CollapsedSize.statusFontSize) }

    func statusText(fontSize: CGFloat) -> some View {
        // Matches the width the view model measured for sizing, so the text
        // fits its slot exactly.
        Text(viewModel.collapsedStatusText)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(.islandTint(markerColor))
            .lineLimit(1)
            .fixedSize()
            // Crossfade the word as it rotates ("Coalescing" → "Percolating"),
            // matching the expanded headline, so the swap reads as a soft change
            // rather than a hard cut while the island resizes around it.
            .contentTransition(.opacity)
    }

    /// The status text colour, matched to the dots: the warm thinking/working
    /// tint when it applies, else the marker's fixed hue or the artwork accent.
    var markerColor: Color {
        if let tint = viewModel.workingTint { return tint }
        let design = MarkerStore.shared.design(for: viewModel.claudeMarkerKind)
        return design.colorMode == .fixed ? Color(hex: design.fixedColorHex) : palette.accent
    }

    // MARK: - Pomodoro

    /// The trailing-side cluster: a small ring beside the clock, matching the
    /// dots-plus-word shape of the Claude cluster next to it.
    private var pomodoroCluster: some View {
        HStack(spacing: CollapsedSize.gap) {
            pomodoroRing(size: CollapsedSize.dots)
            pomodoroClock
        }
    }

    /// The countdown, ticking off the display clock rather than a publish so
    /// the digits are exact at any frame. Paused while paused — nothing to
    /// redraw. (`.animation`, not `.periodic`: only the former can be paused;
    /// `.periodic` kept re-evaluating a paused clock once a second to draw
    /// the same digits.)
    private var pomodoroClock: some View {
        pomodoroClock(fontSize: CollapsedSize.statusFontSize, width: viewModel.pomodoroClockWidth)
    }

    func pomodoroClock(fontSize: CGFloat, width: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1, paused: !viewModel.pomodoro.isRunning)) { context in
            Text(PomodoroTimer.clock(viewModel.pomodoro.remaining(at: context.date)))
                .font(.system(size: fontSize, weight: .semibold).monospacedDigit())
                .foregroundStyle(.islandTint(pomodoroTint))
                .lineLimit(1)
                .fixedSize()
                // Pinned to the slot the view model reserved for it (measured
                // in this same font), so the text and the island's width can't
                // disagree and clip the last digit.
                .frame(width: width, alignment: .leading)
        }
    }

    /// A thin progress ring that fills as the interval runs down. Focus draws
    /// in the palette accent; breaks in the softer secondary, so a glance
    /// tells which half of the cycle you're in.
    func pomodoroRing(size: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1, paused: !viewModel.pomodoro.isRunning)) { context in
            PomodoroRing(
                progress: viewModel.pomodoro.progress(at: context.date),
                tint: pomodoroTint,
                lineWidth: size >= CollapsedSize.album ? 2.5 : 2
            )
        }
        .frame(width: size, height: size)
        .opacity(viewModel.pomodoro.isRunning ? 1 : 0.55)
        .animation(.easeInOut(duration: 0.2), value: viewModel.pomodoro.isRunning)
    }

    private var pomodoroTint: Color {
        viewModel.pomodoro.phase.isBreak ? palette.secondary : palette.accent
    }

    func equalizer(width: CGFloat) -> some View {
        LiveEqualizer(
            source: viewModel.audioLevelSource,
            palette: palette,
            isPlaying: viewModel.media.isPlaying,
            listens: viewModel.waveformSource.capturesAudio
        )
        .frame(width: width, height: 20)
    }

    private var artworkThumbnail: some View {
        artworkThumbnail(size: CollapsedSize.album, radius: 5)
    }

    func artworkThumbnail(size: CGFloat, radius: CGFloat) -> some View {
        CoverArt(image: viewModel.media.artwork, awaiting: viewModel.awaitingCover) {
            LinearGradient(
                colors: [palette.primary, palette.secondary],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
