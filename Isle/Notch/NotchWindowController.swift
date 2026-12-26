//
//  NotchWindowController.swift
//
//  Owns the overlay panels and keeps them glued to the right screens.
//
//  There is one *island* — one panel, one hosting view, one IslandPresentation
//  — per screen Isle is drawing on, and exactly one NotchViewModel behind all
//  of them. Every island shows the same track, the same Claude status, the same
//  power toast; what differs per screen is the cutout geometry and which island
//  the pointer is currently on. See IslandPresentation for that split.
//
//  Sizing note: each panel is created once at its maximum extent and never
//  resized while animating. The SwiftUI content inside grows and shrinks
//  against a fixed frame. Resizing an NSWindow per frame fights the window
//  server and shows up as tearing along the notch edge, which is the one
//  place it's most visible.
//
//  An island can be taken off its notch and left anywhere on its screen
//  (hold the open panel; see IslandHold and IslandCarry). That moves the
//  window and nothing else: the island is still drawn at the top centre of
//  it, so everything here that asks where the island is — the hover zones,
//  click-through, drops — asks the window's frame and the drawn rect, never
//  the screen's top edge.
//
//  A face can be torn off onto an island of its own (`IslandScope`): dragged
//  off its tile on Home, it's one more panel on the same screen, always off
//  the notch, showing that face alone. So a screen has one main island and
//  at most one more for a torn face, and the pointer is dealt with by the
//  island it's on rather than by the screen's (`IslandPick`).
//

import AppKit
import SwiftUI
import Combine

@MainActor
final class NotchWindowController {
    /// One screen's worth of overlay. A class rather than a struct because the
    /// SwiftUI layout callback mutates `activeRectInView` from outside the
    /// dictionary that holds it.
    private final class Island {
        let presentation: IslandPresentation
        let window: NotchWindow
        let hosting: NotchHostingView<NotchRootView>

        /// This island's way off its notch and back: the press-and-hold,
        /// the carrying, and where its window is (see `IslandCarry`).
        let carry: IslandCarry

        /// The screen this island is drawn on. Re-resolved on every sync: a
        /// hotplug can hand back a different `NSScreen` object for the same
        /// display, with a different frame.
        var screen: NSScreen

        /// The notch's live clickable region, in the hosting view's coordinate
        /// space (top-left origin). Drives `ignoresMouseEvents` so the window
        /// server passes clicks outside the drawn notch straight through — see
        /// `updateClickThrough`.
        var activeRectInView: CGRect?

        init(
            presentation: IslandPresentation,
            window: NotchWindow,
            hosting: NotchHostingView<NotchRootView>,
            carry: IslandCarry,
            screen: NSScreen
        ) {
            self.presentation = presentation
            self.window = window
            self.hosting = hosting
            self.carry = carry
            self.screen = screen
        }
    }

    /// Live islands, keyed by the display's runtime ID.
    ///
    /// `CGDirectDisplayID` is reassigned across reconnects and reboots, so it
    /// would be no use for *persisting* a choice of display — but that is
    /// exactly what this doesn't do. The key only has to be stable for as long
    /// as a display stays plugged in, which is what lets a re-sync reuse the
    /// existing panel (and so keep its marquee and equalizer phases) rather
    /// than rebuild it.
    ///
    /// By display and by what they show: the main island, and one for a face
    /// torn off it.
    private var islands: [IslandKey: Island] = [:]

    struct IslandKey: Hashable {
        var display: CGDirectDisplayID
        var scope: IslandScope = .main
    }

    /// The main islands, one per screen.
    private var mainIslands: [Island] { islands.filter { $0.key.scope.isMain }.map(\.value) }

    private func mainIsland(_ id: CGDirectDisplayID) -> Island? { islands[IslandKey(display: id)] }

    private var screenObserver: (any NSObjectProtocol)?
    private var pointerMonitor: Any?
    private var localPointerMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    /// A sync arrived while an island was open and was deferred — see
    /// `syncIslands`. Run as soon as everything has collapsed.
    private var syncDeferred = false

    private let viewModel: NotchViewModel
    private let settings: AppSettings

    /// Where the pointer is, on screen. The tests put it where they like.
    var pointerLocation: () -> CGPoint = { NSEvent.mouseLocation }

    /// Whether a file drag is under way, read off the same global monitor
    /// as the hover — see `FileDrop.swift`.
    private let fileDrag = FileDragWatch()

    /// The global keyboard shortcuts. Made in `init`: it needs `self`.
    private var shortcuts: NotchShortcuts!

    /// The island whose display the pointer was last on, to tell the
    /// shortcuts when that changes.
    private var lastPointerIsland: ObjectIdentifier?

    /// Between `show()` and `hide()`. Screen and settings changes only re-place
    /// panels while this is true.
    private var isRunning = false

    /// The Settings window, while the island previews what it changes (see
    /// `SettingsPreview.swift`), and the island the preview holds open.
    private weak var settingsWindow: NSWindow?
    private var settingsPreview = SettingsPreviewHold<CGDirectDisplayID>()
    private var settingsPreviewObservers: [any NSObjectProtocol] = []

    var isVisible: Bool { islands.values.contains { $0.window.isVisible } }

    /// The capture behind the waveform, for Settings to report on. The view
    /// model owns it; this is the only way out.
    var audioLevels: SystemAudioLevels { viewModel.audioLevelSource }

    init(viewModel: NotchViewModel? = nil, settings: AppSettings = .shared) {
        self.settings = settings
        self.viewModel = viewModel ?? NotchViewModel(settings: settings)
        observeScreenChanges()
        observeDisplayScope()
        fileDrag.onChange = { [weak self] inFlight in
            self?.fileDragChanged(inFlight)
        }
        observeComposing()
        observeReduceMotion()
        observeSettingsChanges()
        observeOfferedFaces()
        shortcuts = NotchShortcuts(viewModel: self.viewModel, host: self)
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
        if let pointerMonitor {
            NSEvent.removeMonitor(pointerMonitor)
        }
        if let localPointerMonitor {
            NSEvent.removeMonitor(localPointerMonitor)
        }
        for observer in settingsPreviewObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Running for a test, with nothing to see or take keys from.
    private var isUnseen: Bool {
        #if DEBUG
        return runsUnseen
        #else
        return false
        #endif
    }

    #if DEBUG
    /// For scripts/test-tear-off.sh: the real islands and the real wiring,
    /// with nothing to see, click or press. The windows are transparent and
    /// pass the mouse through, and no pointer monitor, player, audio tap,
    /// watcher or global shortcut starts.
    private(set) var runsUnseen = false

    func showUnseen() {
        runsUnseen = true
        isRunning = true
        syncIslands()
    }

    /// A pointer move, as the monitors hand it over.
    func unseenPointerMoved(_ event: NSEvent) { handlePointerMove(event) }

    /// The parts of one island a test drives and reads.
    struct UnseenIsland {
        let window: NotchWindow
        let presentation: IslandPresentation
        let carry: IslandCarry
        let hosting: NotchHostingView<NotchRootView>
        let drawn: CGRect?
    }

    func unseenIsland(_ scope: IslandScope) -> UnseenIsland? {
        islands.first { $0.key.scope == scope }.map { _, island in
            UnseenIsland(window: island.window, presentation: island.presentation, carry: island.carry,
                         hosting: island.hosting, drawn: drawnRectInScreen(island))
        }
    }
    #endif

    // MARK: - Lifecycle

    func show() {
        isRunning = true
        syncIslands()
        guard !islands.isEmpty else { return }
        observePointer()
        viewModel.start()
        shortcuts.refresh()
    }

    /// Quit path. Hides as usual, then waits briefly for the audio tap to come
    /// down rather than leaving it to the OS to reclaim on process death.
    func shutdown() {
        hide()
        viewModel.shutdown()
    }

    func hide() {
        isRunning = false
        viewModel.endCompose()
        giveKeysBack()
        for island in islands.values {
            // An island in the user's hand is put down where it is.
            island.carry.cancel()
            island.presentation.endDrop(collapse: false)
            island.presentation.setHovering(false)
            island.presentation.relaxProximity()
            island.window.orderOut(nil)
            island.presentation.hover.pointerLeft()
        }
        // The panels are kept, not destroyed: `hide()` is a toggle from the
        // menu bar, and rebuilding the hosting views on the way back would
        // restart the marquee and equalizer phases.
        if let pointerMonitor {
            NSEvent.removeMonitor(pointerMonitor)
            self.pointerMonitor = nil
        }
        if let localPointerMonitor {
            NSEvent.removeMonitor(localPointerMonitor)
            self.localPointerMonitor = nil
        }
        cancelSweepRecheck()
        viewModel.stop()
        // Not running: every shortcut let go.
        shortcuts.refresh()
    }

    // MARK: - Placement

    /// Reconcile the live islands against the screens Isle should be drawing on.
    ///
    /// Idempotent and cheap: an existing island is reframed in place, a newly
    /// attached screen gets a panel, and a screen that has gone away — or
    /// dropped out of scope — loses one. Called on launch, on display changes,
    /// and when the user changes the display scope.
    ///
    /// "In place" is on the notch, or wherever an island taken off it was
    /// left: each island's placement is read back from what was remembered
    /// for its display and checked against the screen as it is now
    /// (`rememberedPlacement`), so an island is never left where a screen
    /// used to be. A screen that goes away takes its island with it; what
    /// was remembered stays for when that display comes back.
    private func syncIslands() {
        guard isRunning else { return }

        // Never re-place a panel the pointer is inside. The hover rule below
        // assumes a target that stays put, and a display change while the user
        // is reaching for the island — plugging in a monitor renumbers screens
        // and can move the built-in display's origin — would move it mid-reach.
        // Defer instead, and pick it up on collapse.
        // Nor one that's being carried, or is still gliding to where it
        // was put down.
        if islands.values.contains(where: { $0.presentation.isHovering || $0.carry.isBusy }) {
            syncDeferred = true
            return
        }
        syncDeferred = false

        let screens = targetScreens()
        guard !screens.isEmpty else {
            NSLog("Isle: no screen available to place the island on")
            return
        }

        var wanted = Set<IslandKey>()

        for screen in screens {
            guard let id = Self.displayID(of: screen) else { continue }
            let metrics = NotchMetrics(screen: screen)
            // The main island, then any face torn off and left on this
            // display — if it can still be: its mode may have been switched
            // off, or the others, leaving nothing for the main island.
            let torn = IslandScope.tearable
                .filter { IslandScope.canTear($0, offered: viewModel.offeredTabs) }
                .map(IslandScope.face)
            for scope in [.main] + torn {
                let key = IslandKey(display: id, scope: scope)
                let placement = rememberedPlacement(for: key, on: metrics)
                // A torn face with no place of its own isn't torn. One
                // screen at most has it.
                guard scope.isMain || (placement.isFloating && !wanted.contains { $0.scope == scope }) else { continue }
                wanted.insert(key)
                if let island = islands[key] {
                    island.screen = screen
                    island.presentation.metrics = metrics
                    island.carry.place(placement)
                    island.window.orderFrontRegardless()
                } else {
                    makeIsland(key: key, screen: screen, metrics: metrics, placement: placement)
                }
            }
        }

        for key in islands.keys where !wanted.contains(key) {
            removeIsland(key)
        }
        noteTornFaces()
    }

    private func removeIsland(_ key: IslandKey) {
        guard let island = islands[key] else { return }
        island.carry.cancel()
        island.presentation.endDrop(collapse: false)
        island.presentation.setHovering(false)
        IslandLift.shared.set(island.window, lifted: false)
        island.window.orderOut(nil)
        islands.removeValue(forKey: key)
    }

    /// Tells the content which faces are off on their own, from the islands
    /// there are.
    private func noteTornFaces() {
        viewModel.setTornFaces(Set(islands.keys.compactMap(\.scope.face)))
    }

    /// `placement` is where it's put before it's first shown.
    private func makeIsland(key: IslandKey, screen: NSScreen, metrics: NotchMetrics, placement: IslandPlacement) {
        let id = key.display
        let presentation = IslandPresentation(content: viewModel, scope: key.scope)
        presentation.metrics = metrics
        // A hover (or a shortcut's hold) is the user going to the island,
        // which the shortcuts read (`islandPresence`).
        presentation.$isHovering
            .removeDuplicates()
            .sink { [weak self] _ in self?.shortcuts.refresh() }
            .store(in: &cancellables)
        // So is an alert opening it, which the island takes in a turn after
        // the view model changes (`opensForActivity`) — after the shortcuts'
        // own read of that change, which would otherwise see it closed.
        presentation.$opensForActivity
            .removeDuplicates()
            .sink { [weak self] _ in self?.shortcuts.refresh() }
            .store(in: &cancellables)
        // A hold that ended any way but the preview's own end — the pointer
        // visited, the shortcut, a click in another app — isn't the
        // preview's to close any more.
        presentation.$isHeldOpen
            .removeDuplicates()
            .filter { !$0 }
            .sink { [weak self] _ in if key.scope.isMain { self?.settingsPreview.released(id) } }
            .store(in: &cancellables)

        let (window, hosting) = Self.makePanel(
            viewModel: viewModel,
            presentation: presentation,
            metrics: metrics
        ) { [weak self] rect in
            self?.updateActiveRect(rect, on: key)
        }
        #if DEBUG
        if runsUnseen {
            window.alphaValue = 0
            window.ignoresMouseEvents = true
        }
        #endif
        // A two-finger swipe across an open face moves between faces.
        window.scrollInterceptor = { [weak presentation] event in
            presentation?.handleScroll(event) ?? false
        }
        // So do a mouse's back and forward buttons.
        window.buttonInterceptor = { [weak presentation] event in
            presentation?.handleButton(event) ?? false
        }
        // Files dragged onto the island open the drop face — the main one;
        // a torn face takes none.
        if key.scope.isMain {
            window.registerForDraggedTypes([.fileURL])
            window.dropHandler = self
        }
        // A click on the island outside the field that has the keys lets it
        // go, as Esc does.
        window.watchClicksOutsideComposeFields(viewModel)

        // A press held on the open panel takes the island off the notch.
        let carry = IslandCarry(presentation: presentation, window: window)
        window.pressInterceptor = { [weak carry] event in
            carry?.handle(event) ?? .pass
        }
        carry.drawnRect = { [weak self] in
            guard let self, let island = self.islands[key] else { return nil }
            return self.drawnRectInScreen(island)
        }
        // Not while a reply is being typed, nor with files in flight.
        carry.canArm = { [weak self] in
            guard let self else { return false }
            return self.viewModel.composing == nil && self.keyIsland == nil && !self.fileDrag.isDraggingFiles
        }
        carry.reduceMotion = { [weak self] in self?.reduceMotion ?? false }
        carry.haptic = { [weak self] in self?.playHaptic($0) }
        carry.onPlaced = { [weak self] placement in self?.remember(placement, for: key) }
        carry.onArrived = { [weak self] in self?.islandArrived(key) }
        carry.onClick = { [weak self] click in self?.islandClicked(key, click) }
        carry.isOwnPress = { [weak self] point in
            guard let island = self?.islands[key] else { return false }
            return island.presentation.ownPresses.contains(
                island.hosting.topLeftPoint(fromWindow: island.window.convertPoint(fromScreen: point)))
        }
        if key.scope.isMain {
            carry.tearableTile = { [weak self] point in self?.tearableTile(at: point, on: key) }
            carry.onTear = { [weak self] tab, point in self?.tearOff(tab, from: key, at: point) }
        } else {
            carry.merges = { [weak self] pointer, top in self?.mergesOnMain(id, pointer: pointer, top: top) ?? false }
            carry.onMerge = { [weak self] in self?.merge(key) }
            carry.closedWidth = { [weak self] in
                self.map { FloatingPillLayout.pill(for: $0.viewModel, scope: key.scope).size.width }
            }
        }

        // In the dictionary before the content view is set: SwiftUI can report
        // its first layout during the `contentView` assignment, and the
        // callback above looks the island up by id.
        islands[key] = Island(
            presentation: presentation,
            window: window,
            hosting: hosting,
            carry: carry,
            screen: screen
        )

        #if DEBUG
        // What this island is showing, for the constraint pass log's records
        // of its two windows (see `ConstraintPassLog`).
        let describe = { [weak self, weak presentation] () -> String in
            guard let self, let presentation else { return "gone" }
            return "display \(id) \(key.scope) \(presentation.state) hover \(presentation.isHovering) held \(presentation.isHeldOpen)"
                + " placement \(presentation.placement) opening rise \(presentation.opening.rise) pin \(presentation.opening.pin)"
                + " face \(presentation.place)"
                + " composing \(self.viewModel.composing.map { "\($0)" } ?? "no") background \(self.viewModel.panelBackground.rawValue)"
        }
        ConstraintPassLog.watch(window, as: "notch panel", describe: describe)
        ConstraintPassLog.watch(window.glassWindow, as: "island glass", describe: describe)
        #endif

        window.attachContent(hosting)
        carry.place(placement)
        window.orderFrontRegardless()
        // It stays put while the desktops slide.
        IslandLift.shared.set(window, lifted: true)
    }

    // MARK: - Torn faces

    /// The tile under `point` whose face can go off on its own.
    private func tearableTile(at point: CGPoint, on key: IslandKey) -> IsleTab? {
        guard let island = islands[key], island.presentation.place == .home else { return nil }
        let local = island.hosting.topLeftPoint(fromWindow: island.window.convertPoint(fromScreen: point))
        return island.presentation.tileFrames.first {
            $0.value.contains(local) && IslandScope.canTear($0.key, offered: viewModel.offeredTabs)
        }?.key
    }

    /// `tab`'s tile was dragged off the island `key`: an island of its own
    /// for it under the pointer, and the one it came off closes. Not
    /// remembered until it's put down.
    private func tearOff(_ tab: IsleTab, from key: IslandKey, at point: CGPoint) -> IslandCarry? {
        guard let source = islands[key], let metrics = source.presentation.metrics else { return nil }
        let torn = IslandKey(display: key.display, scope: .face(tab))
        guard islands[torn] == nil else { return nil }
        let placement = IslandPlacement.floating(anchor: CGPoint(x: point.x, y: point.y + IslandFloat.pillHeight / 2))
        makeIsland(key: torn, screen: source.screen, metrics: metrics, placement: placement)
        noteTornFaces()
        cancelSweepRecheck()
        source.presentation.setHovering(false)
        return islands[torn]?.carry
    }

    /// Whether a torn face let go here goes back: its top within the
    /// notch's reach, as the island itself would be taken, or the pointer on
    /// the main island where that's been taken off its notch.
    private func mergesOnMain(_ id: CGDirectDisplayID, pointer: CGPoint, top: CGPoint) -> Bool {
        guard let main = mainIsland(id), let bounds = main.presentation.metrics?.placementBounds else { return false }
        if bounds.captures(top) { return true }
        guard main.presentation.placement.isFloating, let drawn = drawnRectInScreen(main) else { return false }
        return drawn.insetBy(dx: -HoverZone.dropLip, dy: -HoverZone.dropLip).contains(pointer)
    }

    /// A torn face goes back into the main island: forgotten as torn at
    /// once, so its tile and its part of the pill come back while its own
    /// capsule fades.
    private func merge(_ key: IslandKey) {
        guard let island = islands[key], !key.scope.isMain else { return }
        remember(.docked, for: key)
        islands.removeValue(forKey: key)
        noteTornFaces()
        // Out of the dictionary, nothing else will end its hover, which the
        // player polls count.
        island.presentation.setHovering(false)
        island.presentation.hover.pointerLeft()
        island.window.ignoresMouseEvents = true
        // Kept until it's gone: the press that did this may still be
        // unwinding through its window and its carry.
        island.window.fadeOut(over: 0.18) { IslandLift.shared.set(island.window, lifted: false) }
        // After the press that did it is over: this can be inside it.
        DispatchQueue.main.async { [weak self] in self?.runDeferredSync() }
    }

    /// A face can only be off on its own while the main island has another:
    /// the mode or a face switched off in Settings can end that, and
    /// switched on again can bring it back.
    private func observeOfferedFaces() {
        // What `offeredTabs` reads, bar the shelf, which `canTear` ignores.
        // (On the main queue: `@Published` fires before the value lands.)
        Publishers.MergeMany(
            settings.$mode.dropFirst().map { _ in }.eraseToAnyPublisher(),
            settings.$pomodoroEnabled.dropFirst().map { _ in }.eraseToAnyPublisher(),
            settings.$showCalendarEvents.dropFirst().map { _ in }.eraseToAnyPublisher(),
            settings.$showReminders.dropFirst().map { _ in }.eraseToAnyPublisher()
        )
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncIslands() }
            .store(in: &cancellables)
    }

    // MARK: - Off the notch

    /// A display's name for remembering by: its UUID, which it keeps across
    /// reconnects and reboots (its display ID it doesn't).
    private static func displayKey(_ id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// Where the island of display `id` belongs: where it was left, if that
    /// is still somewhere on this screen, else on the notch.
    private func rememberedPlacement(for key: IslandKey, on metrics: NotchMetrics) -> IslandPlacement {
        guard let display = Self.displayKey(key.display) else { return .docked }
        return metrics.placementBounds.placement(restoring: settings.islandOffsets[key.scope.placeKey(display: display)])
    }

    /// The island of display `id` was put down at `placement`.
    private func remember(_ placement: IslandPlacement, for key: IslandKey) {
        guard let display = Self.displayKey(key.display), let metrics = islands[key]?.presentation.metrics else { return }
        var offsets = settings.islandOffsets
        if key.scope.isMain {
            offsets[display] = metrics.placementBounds.offset(of: placement)
        } else {
            // One place for a torn face, whichever display it was on last.
            for old in offsets.keys where old.hasSuffix(key.scope.placeKey(display: "")) { offsets[old] = nil }
            offsets[key.scope.placeKey(display: display)] = metrics.placementBounds.offset(of: placement)
        }
        settings.islandOffsets = offsets
    }

    /// The window of display `id`'s island has stopped moving after being
    /// put down. It may have moved out from under a pointer that didn't —
    /// going home to the notch, or settling clear of the menu bar — and no
    /// pointer move is coming to say so.
    private func islandArrived(_ key: IslandKey) {
        guard let island = islands[key] else { return }
        updateClickThrough(island)
        if island.presentation.isHovering, island !== keyIsland, !island.presentation.isHeldOpen,
           let zones = hoverZones(for: island), !zones.stayOpen.contains(pointerLocation()) {
            cancelSweepRecheck()
            island.presentation.setHovering(false)
        }
        runDeferredSync()
    }

    /// A click on display `id`'s island off its notch: on the open panel's
    /// grabber, which closes it to its capsule, in place, held compact so
    /// it can be taken somewhere without opening under the pointer; or on
    /// the capsule, which opens it.
    private func islandClicked(_ key: IslandKey, _ click: IslandCarry.Click) {
        guard let island = islands[key], island.presentation.placement.isFloating else { return }
        let presentation = island.presentation
        switch click {
        case .grabber:
            guard presentation.state.isExpanded, let drawn = drawnRectInScreen(island) else { return }
            cancelSweepRecheck()
            presentation.holdCompact(panel: drawn.size)
            // An alert opens every island whatever the hover; the grabber's
            // click retracts it as a click on its panel would, where that's
            // allowed (and leaves it open where it isn't).
            if presentation.state.isExpanded { presentation.dismissAlert() }
            runDeferredSync()
        case .capsule:
            guard !presentation.state.isExpanded else { return }
            cancelSweepRecheck()
            presentation.openFromClick()
        }
    }

    private func playHaptic(_ haptic: IslandCarry.Haptic) {
        switch haptic {
        case .lifted:
            // The island's own tap, as for an open or a close.
            viewModel.playTransitionHaptic()
        case .snapped:
            guard viewModel.mayTap() else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    /// An island is off its notch.
    var hasFloatingIsland: Bool {
        islands.values.contains { $0.presentation.placement.isFloating }
    }

    /// Every island off its notch goes back onto it (the menu bar's
    /// "Return Island to Notch"). One in the user's hand is left there.
    func returnIslandsToNotch() {
        for island in islands.values {
            island.carry.returnToNotch()
        }
    }

    /// One screen's panel and its glass window, with their view trees, built
    /// the one way Isle builds them — here, so scripts/test-island-windows.sh
    /// checks exactly what runs. The panel's hosting view is left for the
    /// caller to attach (`NotchWindow.attachContent`, never as the content
    /// view itself; the controller registers the island first), and it
    /// isn't placed or shown.
    static func makePanel(
        viewModel: NotchViewModel,
        presentation: IslandPresentation,
        metrics: NotchMetrics,
        onActiveRectChange: @escaping (CGRect) -> Void
    ) -> (NotchWindow, NotchHostingView<NotchRootView>) {
        let window = NotchWindow(contentRect: metrics.maximumFrame)
        let hosting = NotchHostingView(
            rootView: NotchRootView(
                viewModel: viewModel,
                island: presentation,
                glassLayer: .withoutMaterial,
                onActiveRectChange: onActiveRectChange
            )
        )
        // The window is sized and placed by `maximumFrame` alone
        // (`NotchWindow.place`). Left to its defaults the hosting view also
        // sizes it, to the SwiftUI content's ideal width (the 520pt panel),
        // keeping the origin: with the side pad's 16pt on each side that took
        // 32pt off the right and drew the whole island 16pt left of the
        // camera, the collapsed pill's right cluster half under the housing.
        hosting.sizingOptions = []
        // The glass material, in its own window under the panel, which never
        // becomes key (see `IslandGlassLayer`). Sized by the window alone,
        // like the panel's.
        let glassHosting = NSHostingView(
            rootView: NotchRootView(viewModel: viewModel, island: presentation, glassLayer: .materialOnly)
        )
        glassHosting.sizingOptions = []
        window.attachGlass(glassHosting)
        return (window, hosting)
    }

    /// The screens to draw on, in the user's chosen scope.
    ///
    /// Mirrored secondaries are dropped in both scopes: a mirror already shows
    /// the primary's island, and drawing a second one would put two panels on
    /// the same pixels with two independent hover states.
    private func targetScreens() -> [NSScreen] {
        switch settings.displayScope {
        case .builtIn:
            // `preferredScreen` is the notched screen, else main — so on a
            // clamshelled MacBook or a Mac mini this still means *somewhere*
            // rather than nowhere.
            return [NotchMetrics.preferredScreen()].compactMap { $0 }
        case .all:
            let screens = NSScreen.screens.filter { !Self.isMirrorSecondary($0) }
            return screens.isEmpty ? [NotchMetrics.preferredScreen()].compactMap { $0 } : screens
        }
    }

    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value
    }

    private static func isMirrorSecondary(_ screen: NSScreen) -> Bool {
        guard let id = displayID(of: screen) else { return false }
        return CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay
    }

    private func updateActiveRect(_ rect: CGRect, on key: IslandKey) {
        guard let island = islands[key] else { return }
        island.activeRectInView = rect
        island.hosting.activeRect = rect
        updateClickThrough(island)
    }

    // MARK: - Hover zones

    /// How far outside the panel the pointer may stray before it collapses.
    /// Deliberately lopsided: generous below and to the sides, where the
    /// pointer overshoots on its way to a control, and tight up top, where
    /// there is nothing to overshoot into.
    /// The side is `NotchMetrics.stayOpenSidePad`, which the window frame is
    /// widened by so a file drag in the pad still reaches the window.
    private static let stayOpenPad = (top: CGFloat(10), side: NotchMetrics.stayOpenSidePad, bottom: CGFloat(26))

    /// A move faster than this, and mostly sideways, is the pointer crossing
    /// the island on its way to the menu bar rather than arriving at it.
    /// (Off the notch, any direction: see `handlePointerMove`.)
    private static let sweepSpeed: CGFloat = 900        // points per second
    private static let sweepAspect: CGFloat = 2.5       // |dx| vs |dy|

    /// How long after a suppressed sweep to look again. A sweep carries the
    /// pointer clear in far less than this (900pt/s covers 72pt), so what's
    /// left is a fast *approach* that stopped on the island — which stops
    /// producing events, and so needs asking rather than waiting for.
    private static let sweepRecheck: TimeInterval = 0.08

    /// Keeps a tab or a window let go over the island from opening it.
    private var arrival = ArrivalGate()

    private var lastPointerTimestamp: TimeInterval = 0

    /// The pointer's last few places, newest last: where it was before it
    /// reached an island, which says which side it came from
    /// (`IslandApproach`). A move a frame apart is a point or two at an
    /// arrival's speed, so this reaches back well past the open lip.
    private var pointerTrail: [CGPoint] = []
    private static let pointerTrailLength = 12
    private var sweepRecheckWork: DispatchWorkItem?

    /// Tracks the pointer to do three things: keep clicks passing through the
    /// dead area around each notch, open a panel when the pointer arrives on
    /// its island, and collapse it once the pointer leaves for good. (It also
    /// feeds the collapsed island's proximity swell, which costs a rect test
    /// while the pointer is out of reach — see `ProximityGate`.) Isle never
    /// becomes the active app, so a global monitor (not a local one) is what
    /// sees these moves.
    ///
    /// The left button's down, dragged and up events come through the same
    /// monitor, for one thing only: telling a file drag under way, which
    /// sends no `mouseMoved` at all (see `FileDragWatch`). None of these
    /// needs a permission — a global monitor is gated behind Accessibility
    /// for key events only, and mouse events are delivered as they are for
    /// `.mouseMoved`.
    ///
    /// One monitor covers every island: the pointer is only ever in one place,
    /// so each move is routed to the island whose screen it is on and every
    /// other island is told to collapse.
    ///
    /// A global monitor sees only events sent to *other* apps, so it goes
    /// blind exactly when Isle is where the moves are sent: while the AirDrop
    /// sheet has Isle active, or while a panel is key for a reply. A local
    /// monitor on `mouseMoved` sees those, and they take the same path. An
    /// event goes to one app or the other, never both, so the two don't
    /// overlap; `handlePointerMove` drops a repeat all the same.
    private func observePointer() {
        guard pointerMonitor == nil else { return }
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.fileDrag.handle(event)
                switch event.type {
                case .mouseMoved:
                    self.handlePointerMove(event)
                case .leftMouseDragged:
                    self.handleDragMove()
                case .leftMouseDown:
                    // A click in another app — never on an island, which
                    // would have been Isle's own — puts away an island a
                    // shortcut is holding open, as it would a popover.
                    self.closeHeldIsland()
                case .leftMouseUp:
                    // Another app's press, ended wherever the pointer is.
                    let pointer = self.pointerLocation()
                    let zone = self.island(containing: pointer).flatMap { self.hoverZones(for: $0)?.open }
                    self.arrival.pressEnded(overIsland: zone?.contains(pointer) == true)
                default:
                    break
                }
            }
        }
        // Moves only. Isle's own presses and drags — an item dragged off the
        // shelf — are no file drag *to* the island, and stay unseen as before.
        localPointerMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.fileDrag.handle(event)
                self.handlePointerMove(event)
            }
            return event
        }
    }

    /// The whole hover rule, in one place.
    ///
    /// Open and close use different zones on purpose. Opening asks for the
    /// island itself plus a lip below it — small, so the panel doesn't leap out
    /// at a pointer merely passing near. Closing asks for a much larger region
    /// around the open panel, so a pointer that overshoots a control by a few
    /// points doesn't shut it. The gap between the two is the hysteresis: easy
    /// to commit to, hard to lose by accident.
    private func handlePointerMove(_ event: NSEvent) {
        // A move already handled, or one older than it: no news. Matters
        // only for the sweep reading below, which would take a repeat for a
        // pause — and a pause for an arrival.
        guard event.timestamp > lastPointerTimestamp else { return }

        // A move with no button held: whatever drag there was is over. The
        // window's own drag callbacks end the drop face on the way out; this
        // is the backstop for one that never got them.
        endDropTargets()
        // Likewise a press on an island whose release went somewhere this
        // app never saw.
        for island in islands.values {
            island.carry.pointerMovedFreely()
        }

        let pointer = pointerLocation()
        pointerTrail.append(pointer)
        if pointerTrail.count > Self.pointerTrailLength { pointerTrail.removeFirst() }

        // An island closed by its grabber stays closed until the pointer
        // has left the room it was in: then coming back opens it as ever.
        for island in islands.values where island.presentation.isHeldCompact {
            if compactZone(for: island)?.contains(pointer) != true {
                island.presentation.releaseCompact()
            }
        }

        // Every move: reconcile click-through on every island, so the window
        // server only routes clicks to Isle when the pointer is over a drawn
        // notch and passes everything else to what's underneath.
        for island in islands.values {
            updateClickThrough(island)
        }

        // Measured on every move, in zone or out: the reading is an interval
        // between consecutive events, so sampling it only once the pointer is
        // already over the island would date it from whenever the pointer was
        // last there — and a sweep would clear the gate on its first frame.
        let move = measureMove(event)

        let pointerIsland = island(containing: pointer)

        // The control under the pointer grows (`HoverTracker`): the island
        // under the pointer gets the move in its own window's space, where
        // its controls are laid out; every other island is told it's gone.
        for island in islands.values {
            if island === pointerIsland {
                island.presentation.hover.pointerMoved(
                    island.hosting.topLeftPoint(fromWindow: island.window.convertPoint(fromScreen: pointer)))
            } else {
                island.presentation.hover.pointerLeft()
            }
        }
        // Onto another display: whether an open island is in front of the
        // user changed, which the shortcuts read (`islandPresence`).
        let pointerDisplay = mainIsland(containing: pointer).map(ObjectIdentifier.init)
        if pointerDisplay != lastPointerIsland {
            lastPointerIsland = pointerDisplay
            shortcuts.refresh()
        }
        guard let active = pointerIsland else {
            collapseAll()
            return
        }

        // The pointer is on one screen, so nothing on any other screen can
        // still be hovered. This is what closes the island you just left —
        // unless a reply is being typed in it, which holds it open wherever
        // the pointer goes.
        for other in islands.values where other !== active {
            other.presentation.relaxProximity()
            if other !== keyIsland, !other.presentation.isHeldOpen { other.presentation.setHovering(false, byPointer: true) }
        }

        // On the notch the island can only be crossed sideways, on the way
        // along the menu bar. Off it the pointer crosses in any direction,
        // on its way to anything, so any fast move over it is a crossing.
        let sweeping = move.fast && (move.sideways || active.presentation.placement.isFloating)

        // The swell, before the hover rule and independent of it: it never
        // opens, delays or holds anything. A sweep is the pointer passing,
        // not arriving, so it gets no reaction either.
        if sweeping || reduceMotion {
            active.presentation.relaxProximity()
        } else {
            active.presentation.trackProximity(pointer: pointer, drawn: drawnRectInScreen(active))
        }

        guard let zones = hoverZones(for: active) else { return }

        guard !active.presentation.isHovering else {
            // Open: only a real departure closes it. SwiftUI's `.onHover` sees
            // the drawn rect and nothing more, which is why closing is owned
            // here — it's the only place that knows about the pad. A field
            // taking keys holds it: moving the pointer off to read the
            // terminal mustn't throw away what's being written.
            // A shortcut's hold ends the first time the pointer comes in;
            // until then a pointer that was never there can't leave.
            if zones.stayOpen.contains(pointer) {
                active.presentation.notePointerInside()
            } else if active !== keyIsland, !active.presentation.isHeldOpen {
                cancelSweepRecheck()
                active.presentation.setHovering(false, byPointer: true)
                runDeferredSync()
            }
            return
        }

        guard arrival.mayOpen(inZone: zones.open.contains(pointer)) else {
            cancelSweepRecheck()
            runDeferredSync()
            return
        }

        // Arriving is instant; crossing is not. A fast sideways move through
        // the island is the pointer on its way somewhere else — the single
        // most common way this panel used to open when nobody asked it to.
        if sweeping {
            scheduleSweepRecheck(on: active)
        } else {
            cancelSweepRecheck()
            open(active)
        }
    }

    /// Opens an island on the hover, off its notch leaning back along the
    /// way the pointer came in (`IslandApproach`).
    private func open(_ island: Island) {
        if island.presentation.placement.isFloating, let drawn = drawnRectInScreen(island) {
            island.presentation.approach = IslandApproach(trail: pointerTrail, onto: drawn)
        }
        island.presentation.setHovering(true, byPointer: true)
        // Used up if it opened; if it didn't, it's nobody else's.
        island.presentation.approach = nil
    }

    /// Which island the pointer is on, or the nearest on its screen
    /// (`IslandPick`): a screen can have a torn face beside its main island.
    private func island(containing pointer: CGPoint) -> Island? {
        guard let main = mainIsland(containing: pointer) else { return nil }
        // Nearly always there's one island a screen, and nothing to pick.
        let here = islands.values.filter { $0.screen == main.screen }
        guard here.count > 1 else { return main }
        let placed = here.compactMap { island -> (Island, IslandPick.Candidate)? in
            guard let drawn = drawnRectInScreen(island), let zones = hoverZones(for: island) else { return nil }
            return (island, .init(drawn: drawn, open: zones.open, stayOpen: zones.stayOpen,
                                  hovering: island.presentation.isHovering, torn: !island.presentation.scope.isMain))
        }
        return IslandPick.index(at: pointer, among: placed.map(\.1)).map { placed[$0].0 } ?? main
    }

    /// The main island of the screen the pointer is on.
    ///
    /// The strict test comes first; the 1pt-grown fallback covers the top edge,
    /// where `NSEvent.mouseLocation` can report exactly `frame.maxY` and
    /// `CGRect.contains` excludes its own upper bound — which is precisely
    /// where the island lives.
    private func mainIsland(containing pointer: CGPoint) -> Island? {
        if let hit = mainIslands.first(where: { $0.screen.frame.contains(pointer) }) {
            return hit
        }
        return mainIslands.first { $0.screen.frame.insetBy(dx: -1, dy: -1).contains(pointer) }
    }

    private func collapseAll() {
        relaxAllProximity()
        for island in islands.values where island !== keyIsland && !island.presentation.isHeldOpen {
            island.presentation.setHovering(false, byPointer: true)
        }
        cancelSweepRecheck()
        runDeferredSync()
    }

    private func relaxAllProximity() {
        for island in islands.values {
            island.presentation.relaxProximity()
        }
    }

    // MARK: - Reduce Motion

    /// System Settings › Accessibility › Reduce Motion, cached: it's read on
    /// every pointer move, and the workspace says when it changes. With it
    /// on there's no swell at all (the views also check, through the
    /// environment, and the collapse goes plain there).
    private var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var accessibilityObserver: (any NSObjectProtocol)?

    private func observeReduceMotion() {
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                if self.reduceMotion { self.relaxAllProximity() }
            }
        }
    }

    /// Run a sync that was held off because an island was open.
    private func runDeferredSync() {
        guard syncDeferred,
              !islands.values.contains(where: { $0.presentation.isHovering || $0.carry.isBusy })
        else {
            return
        }
        syncIslands()
    }

    /// The open and stay-open regions in screen coordinates, or nil before the
    /// first layout.
    ///
    /// Both hang off the island as it's drawn, wherever its window is, so
    /// they follow an island off its notch with nothing more said. What
    /// changes there is above it: on the notch that's the edge of the
    /// screen, and off it it's more screen — somewhere the pointer can
    /// arrive from and overshoot into — so the generous pad goes on top as
    /// well as underneath.
    private func hoverZones(for island: Island) -> (open: CGRect, stayOpen: CGRect)? {
        guard let drawn = drawnRectInScreen(island) else { return nil }
        let floating = island.presentation.placement.isFloating
        return (
            open: HoverZone.open(drawn, floating: floating),
            stayOpen: Self.stayOpenZone(around: drawn, floating: floating)
        )
    }

    /// The pad round an open island that a pointer has to leave to close
    /// it: below and to the sides, and above too off the notch.
    private static func stayOpenZone(around drawn: CGRect, floating: Bool) -> CGRect {
        let pad = stayOpenPad
        let padAbove = floating ? pad.bottom : pad.top
        return CGRect(
            x: drawn.minX - pad.side,
            y: drawn.minY - pad.bottom,
            width: drawn.width + pad.side * 2,
            height: drawn.height + pad.bottom + padAbove
        )
    }

    /// The room an island closed by its grabber is held compact in: where
    /// its panel would stay open, were it open — the panel it closed from,
    /// laid out the way it opens from where the capsule is now (it may have
    /// been carried since) — and the capsule's own. Nil when it isn't held,
    /// or is back on its notch.
    private func compactZone(for island: Island) -> CGRect? {
        let presentation = island.presentation
        guard let size = presentation.compactPanel, let anchor = presentation.placement.anchor,
              let bounds = presentation.metrics?.placementBounds
        else { return nil }
        let panel = bounds.panel(size, at: anchor, opening: presentation.opening)
        var zone = Self.stayOpenZone(around: panel, floating: true)
        if let drawn = drawnRectInScreen(island) { zone = zone.union(Self.stayOpenZone(around: drawn, floating: true)) }
        return zone
    }

    /// Speed and direction of this move: whether it's fast enough to be a
    /// crossing, and whether it's mostly sideways. The first event after a
    /// pause has no meaningful interval behind it, so it never counts as
    /// fast — which is the safe way round: it opens.
    private func measureMove(_ event: NSEvent) -> (fast: Bool, sideways: Bool) {
        let interval = event.timestamp - lastPointerTimestamp
        lastPointerTimestamp = event.timestamp
        guard interval > 0, interval < 0.2 else { return (false, false) }
        let dx = abs(event.deltaX), dy = abs(event.deltaY)
        return (hypot(dx, dy) / interval > Self.sweepSpeed, dx > dy * Self.sweepAspect)
    }

    private func scheduleSweepRecheck(on island: Island) {
        guard sweepRecheckWork == nil else { return }
        let work = DispatchWorkItem { [weak self, weak island] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sweepRecheckWork = nil
                guard let island,
                      let zones = self.hoverZones(for: island),
                      zones.open.contains(self.pointerLocation())
                else { return }
                self.open(island)
            }
        }
        sweepRecheckWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.sweepRecheck, execute: work)
    }

    private func cancelSweepRecheck() {
        sweepRecheckWork?.cancel()
        sweepRecheckWork = nil
    }

    // MARK: - File drags

    /// A file drag moved. The pointer is held down, so `mouseMoved` is silent
    /// and click-through would stay as the drag found it — leaving every
    /// island transparent to the drag it's meant to receive. Reconciled here
    /// instead, only while the drag carries files.
    private func handleDragMove() {
        guard fileDrag.isDraggingFiles else { return }
        for island in islands.values {
            updateClickThrough(island)
        }
    }

    private func fileDragChanged(_ inFlight: Bool) {
        viewModel.fileDragChanged(inFlight)
        IslandLift.shared.setYielding(.drag, inFlight)
        // A drag sends no moves to keep the swell current, so it starts from
        // the island exactly as it rests.
        if inFlight { relaxAllProximity() }
        // Back to the plain hot rect once it's over; the drag's own grown
        // one from its first event.
        for island in islands.values {
            updateClickThrough(island)
        }
    }

    /// Ends every drop face without collapsing, and forgets the payload.
    private func endDropTargets() {
        guard viewModel.dropPayload != nil || islands.values.contains(where: { $0.presentation.isDropTarget }) else {
            return
        }
        for island in islands.values {
            island.presentation.endDrop(collapse: false)
        }
        viewModel.setDropPayload(nil)
    }

    private func island(for window: NotchWindow) -> Island? {
        islands.values.first { $0.window === window }
    }

    /// Where a file drag counts as over an island. Collapsed, the island and
    /// a lip round it (`HoverZone.drop`); open on the drop face, the
    /// panel and the same pad a hover stays open in. Nothing here looks at
    /// speed: a drag is slow and deliberate, and nothing sweeps past with
    /// files in hand on the way to the menu bar.
    private func dropZone(for island: Island) -> CGRect? {
        guard let drawn = drawnRectInScreen(island) else { return nil }
        let floating = island.presentation.placement.isFloating
        return island.presentation.isDropTarget
            ? Self.stayOpenZone(around: drawn, floating: floating)
            : HoverZone.drop(drawn, floating: floating)
    }

    /// Makes a panel transparent to the mouse everywhere except its drawn
    /// notch. Returning `nil` from the hosting view's `hitTest` is not enough:
    /// the window server has already chosen this panel as the click target
    /// before `hitTest` runs, so a `nil` result drops the click rather than
    /// forwarding it to the menu bar or window underneath. Toggling
    /// `ignoresMouseEvents` makes the window server skip the panel outright, so
    /// the click lands on whatever is really there.
    ///
    /// This is also what keeps a non-notched display usable. The fallback pill
    /// sits over a *real* menu bar there, not over hardware — and everything
    /// either side of the drawn pill, which is where the app menus and status
    /// items are, stays clickable because the panel is transparent to the mouse
    /// outside it.
    ///
    /// Driven by the same `activeRect` the content reports, converted from the
    /// hosting view's top-left space to the screen's bottom-left space. Padded
    /// so the panel goes live a hair before the pointer reaches the visible
    /// notch — otherwise the flip could land one event too late and the first
    /// hover-in would be missed.
    private func updateClickThrough(_ island: Island) {
        #if DEBUG
        if runsUnseen { return }
        #endif
        // The button went down in this window, and the face it tore off is
        // still in the user's hand: the drag has to keep coming here.
        if island.carry.isTearing {
            if island.window.ignoresMouseEvents { island.window.ignoresMouseEvents = false }
            return
        }
        guard let screenRect = drawnRectInScreen(island) else {
            // No layout yet — err toward interactive so the notch is never dead.
            island.window.ignoresMouseEvents = false
            return
        }

        // Open, a little beyond the panel. Closed, exactly what's drawn: a
        // pad there took clicks on the top of a browser's tabs.
        let pad = HoverZone.clickPad(open: island.presentation.state.isExpanded)
        var hot = screenRect.insetBy(dx: -pad, dy: -pad)
        // (The top edge of the screen itself: see `HoverZone.topSlack`.)
        hot.size.height += HoverZone.topSlack
        // A file drag reaches the window over the whole of the drop zone,
        // or it never sees the lip below the island.
        if fileDrag.isDraggingFiles, viewModel.acceptsDrops, island.presentation.scope.isMain, let zone = dropZone(for: island) {
            hot = hot.union(zone)
        }
        let ignores = !hot.contains(pointerLocation())
        // Only on a change. This runs on every pointer move on every island,
        // and the setter is a window-server round trip whether or not the
        // value moved.
        if island.window.ignoresMouseEvents != ignores {
            island.window.ignoresMouseEvents = ignores
        }
    }

    /// A drawn notch in screen coordinates (bottom-left origin), which is what
    /// `NSEvent.mouseLocation` speaks. Nil until SwiftUI reports a layout.
    private func drawnRectInScreen(_ island: Island) -> CGRect? {
        guard let rect = island.activeRectInView else { return nil }
        let frame = island.window.frame
        // `rect` is measured from the top of the window; the window's top edge
        // sits at `frame.maxY`.
        return CGRect(
            x: frame.minX + rect.minX,
            y: frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    // MARK: - Composing

    /// The island whose panel is key while a field on its Claude face takes
    /// a reply. Nil the rest of the time, which is nearly always.
    private var keyIsland: Island?

    /// The app that was frontmost when composing began. Isle never activates,
    /// so this is still the active app throughout; it only lost its keys.
    private var focusReturnApp: NSRunningApplication?

    private var resignKeyObserver: (any NSObjectProtocol)?

    /// Makes a panel key exactly while `composing` is set, and never longer.
    private func observeComposing() {
        // The keys go back first, while the field is still there and still
        // being typed in. This is told before `composing` changes, so before
        // SwiftUI takes the field away. A panel that stops being key with no
        // field in use has macOS start a text input session of its own and
        // wait for the input method; now and then no answer comes, and the
        // main thread waits three seconds, the island frozen (2026-12-26,
        // caught in a stack: `_TSMCheckActivateFallbackInputContext` under
        // `orderOut`; two of seven times). Letting go of the field first, as
        // 2.0.0 did, is what leaves it with no field.
        viewModel.$composing
            .filter { $0 == nil }
            .sink { [weak self] _ in self?.releaseField() }
            .store(in: &cancellables)
        viewModel.$composing
            .map { $0 != nil }
            .removeDuplicates()
            // `@Published` fires before the new value is stored; act once it
            // has, so the view's own focus change lands on a key window.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] composing in
                guard let self else { return }
                if !composing { giveKeysBack() }
                // Let go of again before this ran: there's no field to type in.
                else if viewModel.composing != nil { takeKeys() }
            }
            .store(in: &cancellables)
    }

    /// The panel becomes key without activating Isle — `.nonactivatingPanel`
    /// is what allows it — so the terminal stays the active app, and the
    /// text field gets the keyboard.
    private func takeKeys() {
        guard keyIsland == nil,
              let island = mainIslands.first(where: { $0.presentation.isHovering })
                ?? mainIslands.first(where: { $0.presentation.state.isExpanded })
        else {
            // Nowhere on screen to type into: don't leave the field claiming keys.
            viewModel.endCompose()
            return
        }
        focusReturnApp = NSWorkspace.shared.frontmostApplication
        keyIsland = island
        island.window.allowsKey = true
        island.window.makeKey()
        // A click in another app takes the keys back; composing ends with it,
        // and the text stays in the field.
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: island.window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.viewModel.endCompose() }
        }
    }

    /// Hands the keyboard back, then ends typing in the field: in that order,
    /// see `observeComposing`.
    private func releaseField() {
        guard let island = keyIsland else { return }
        handKeysBack(from: island)
        if island.window.firstResponder is NSText { island.window.makeFirstResponder(nil) }
    }

    /// The panel stops being key, and the app that had the keyboard has it
    /// again. The panel stops being able to take key first, so nothing can
    /// make it key again in between.
    private func handKeysBack(from island: Island) {
        // Before the panel stops being key: that is this, not a click away.
        if let resignKeyObserver {
            NotificationCenter.default.removeObserver(resignKeyObserver)
        }
        resignKeyObserver = nil
        island.window.allowsKey = false
        guard island.window.isKeyWindow else { return }
        // Off screen and straight back: a window that isn't on screen can't
        // be key, and one ordered back without `makeKey` doesn't become key.
        island.window.orderOut(nil)
        island.window.orderFrontRegardless()
        // The app is already active — Isle never took that from it — so
        // activating it only asks it to take its key window back.
        if let focusReturnApp, !focusReturnApp.isTerminated, !isUnseen {
            focusReturnApp.activate()
        }
    }

    /// Typing is over: the keys go back, if they haven't, and the panel may
    /// close again.
    private func giveKeysBack() {
        guard let island = keyIsland else { return }
        handKeysBack(from: island)
        keyIsland = nil
        focusReturnApp = nil
        // The pointer may have left while the keys held the panel open.
        if let zones = hoverZones(for: island), !zones.stayOpen.contains(pointerLocation()) {
            island.presentation.setHovering(false)
        }
        if island.window.firstResponder is NSText { island.window.makeFirstResponder(nil) }
    }

    // MARK: - Screen and settings changes

    /// Re-place the panels when displays change — plugging in a monitor can
    /// renumber screens and move the built-in display's coordinate origin,
    /// which would otherwise leave a notch floating in the wrong place. In
    /// `.all` scope it's also how a newly attached display gets its island.
    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncIslands()
            }
        }
    }

    /// Switching between built-in and all displays takes effect immediately —
    /// no relaunch. Delivered on the main queue rather than read inline because
    /// `@Published` fires *before* the new value is stored.
    private func observeDisplayScope() {
        settings.$displayScope
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncIslands()
            }
            .store(in: &cancellables)
    }
}

// MARK: - Keyboard shortcuts

extension NotchWindowController: ShortcutIslandHost {
    var shortcutsRunning: Bool {
        #if DEBUG
        if runsUnseen { return false }
        #endif
        return isRunning && !islands.isEmpty
    }

    var isAnyIslandExpanded: Bool {
        mainIslands.contains { $0.presentation.state.isExpanded && !$0.presentation.isDropTarget }
    }

    /// An open island is in front of the user if the pointer is in it (or a
    /// shortcut opened it — `isHovering` covers both) or on its display.
    /// One open only by an alert, on another display, isn't.
    var islandPresence: ShortcutIslandPresence {
        // (The shortcuts are about the main island: a torn face has nothing
        // to approve or page.)
        let open = mainIslands.filter { $0.presentation.state.isExpanded && !$0.presentation.isDropTarget }
        guard !open.isEmpty else { return .closed }
        if open.contains(where: { $0.presentation.isHovering }) { return .visited }
        if let here = mainIsland(containing: pointerLocation()), open.contains(where: { $0 === here }) {
            return .pointerScreen
        }
        return .elsewhere
    }

    /// The open island in front of the user — the pointer is on it, or the
    /// open shortcut is holding it — if it's on a face it could page from.
    private var pagingIsland: Island? {
        mainIslands.first {
            $0.presentation.isHovering && $0.presentation.state.isExpanded && !$0.presentation.isDropTarget
        }
    }

    func canStepFace(_ step: Int) -> Bool {
        guard pagingIsland != nil, viewModel.showsHome, let face = viewModel.expandedPlace.face else { return false }
        return viewModel.neighbor(of: face, step: step) != nil
    }

    func stepFaceFromShortcut(_ step: Int) {
        guard let island = pagingIsland else { return }
        _ = island.presentation.pager.step(step, content: viewModel, at: ProcessInfo.processInfo.systemUptime)
    }

    /// Open the island if none is open; otherwise put it away — whatever is
    /// holding it, as far as Settings allows: a hover or a shortcut's hold
    /// ends, a field's draft is kept, and an alert's auto-open is dismissed
    /// as a click on it would be (only when "Dismiss alert panel" is on).
    func toggleIslandFromShortcut() {
        guard isAnyIslandExpanded else {
            openIslandFromShortcut()
            return
        }
        viewModel.endCompose()
        for island in islands.values where island.presentation.isHovering {
            island.presentation.setHovering(false)
        }
        if viewModel.autoExpandsForActivity { viewModel.dismissAlert() }
        cancelSweepRecheck()
        runDeferredSync()
    }

    /// Opens, held, the island on the pointer's screen — else the built-in
    /// display's, else any. An island already open by hover stays as it is.
    func openIslandFromShortcut() {
        guard isRunning, !mainIslands.contains(where: { $0.presentation.isHovering }) else { return }
        let pointer = pointerLocation()
        let preferred = NotchMetrics.preferredScreen().flatMap(Self.displayID(of:))
        guard let target = mainIsland(containing: pointer)
                ?? preferred.flatMap({ mainIsland($0) })
                ?? mainIslands.first
        else { return }
        cancelSweepRecheck()
        target.presentation.openFromShortcut()
        // The pointer is already there: that's an arrival, not a hold.
        if let zones = hoverZones(for: target), zones.stayOpen.contains(pointer) {
            target.presentation.notePointerInside()
        }
    }

    /// A click in another app: put away an island a shortcut is holding.
    /// (There's no Esc for it — Esc is vim's and Claude Code's interrupt.)
    func closeHeldIsland() {
        var closed = false
        for island in islands.values where island.presentation.isHeldOpen && island !== keyIsland {
            island.presentation.setHovering(false)
            closed = true
        }
        if closed { runDeferredSync() }
    }
}

// MARK: - Settings preview

extension NotchWindowController {
    /// Settings is open in `window`: from now on a change made in it opens
    /// the island to show it (see `SettingsPreview.swift`), until the window
    /// closes or Isle stops being the active app. Called each time Settings
    /// is brought up; the same window again changes nothing.
    func watchSettingsWindow(_ window: NSWindow) {
        guard window !== settingsWindow else { return }
        for observer in settingsPreviewObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        settingsWindow = window
        let center = NotificationCenter.default
        settingsPreviewObservers = [
            center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.endSettingsPreview(.settingsClosed) }
            },
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.endSettingsPreview(.appResignedActive) }
            },
        ]
    }

    /// Every change to a setting the island shows. A turn later, like the
    /// other settings observers: `@Published` fires before the value lands,
    /// and the faces on offer (Pomodoro switched on) follow from it.
    private func observeSettingsChanges() {
        settings.previewChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] change in self?.settingChanged(change) }
            .store(in: &cancellables)
    }

    private func settingChanged(_ change: SettingsPreviewChange) {
        guard let window = settingsWindow else { return }
        var context = SettingsPreviewPlan.Context()
        context.running = isRunning && !islands.isEmpty
        // The window in front, or the colour panel the accent well opened
        // from it — read now, never polled.
        let colourPanelKey = NSColorPanel.sharedColorPanelExists && NSColorPanel.shared.isKeyWindow
        context.settingsInFront = NSApp.isActive && window.isVisible && (window.isKeyWindow || colourPanelKey)
        context.dropInProgress = fileDrag.isDraggingFiles || islands.values.contains { $0.presentation.isDropTarget }
        context.composing = viewModel.composing != nil || keyIsland != nil
        // Any live Claude alert on its face, not only one with a request
        // file: an approval without "Answer from the notch", a failure, a
        // limit waiting for Enter. Moving off it would mark the alert's
        // face as overridden until the alert cleared.
        context.requestShowing = viewModel.hasLiveActivity && viewModel.expandedPlace == .face(.claude)
        context.availableTabs = viewModel.availableTabs

        guard case .open(let face) = SettingsPreviewPlan.decide(change, context: context) else { return }
        if let face, viewModel.expandedPlace != .face(face) {
            viewModel.selectTab(face)
        }
        openIslandForSettingsPreview(near: window)
    }

    /// Opens, held, the built-in display's island — the one with the notch,
    /// else the one Settings is on, else any. An island already open by
    /// the pointer, or held by the shortcut, is left as it is and not
    /// claimed: it isn't the preview's to close.
    private func openIslandForSettingsPreview(near window: NSWindow) {
        guard !mainIslands.contains(where: { $0.presentation.isHovering }) else { return }
        let notched = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        let candidates = [notched, window.screen, NotchMetrics.preferredScreen()]
            .compactMap { $0.flatMap(Self.displayID(of:)) }
        guard let id = candidates.first(where: { mainIsland($0) != nil }) ?? islands.keys.first?.display,
              let target = mainIsland(id)
        else { return }
        cancelSweepRecheck()
        target.presentation.openFromShortcut()
        settingsPreview.opened(id)
        // The pointer is already there: that's a visit, not a hold.
        if let zones = hoverZones(for: target), zones.stayOpen.contains(pointerLocation()) {
            target.presentation.notePointerInside()
        }
    }

    /// Settings closed, or Isle went to the back: put away the island the
    /// preview is holding — and only that, only while it still holds it.
    private func endSettingsPreview(_ reason: SettingsPreviewEnd) {
        guard let id = settingsPreview.end(reason), let island = mainIsland(id),
              island.presentation.isHeldOpen, island !== keyIsland else { return }
        island.presentation.setHovering(false)
        runDeferredSync()
    }
}

// MARK: - Drop destination

extension NotchWindowController: NotchDropHandler {
    /// Every `draggingEntered` and `draggingUpdated`. Opens the drop face as
    /// the drag reaches the island, lights the target under the pointer, and
    /// lets the face go if the drag strays past the panel's pad. Says a drop
    /// is possible only over a target that would do something, so letting
    /// go anywhere else hands the files straight back.
    func dragUpdated(_ info: any NSDraggingInfo, in window: NotchWindow) -> NSDragOperation {
        guard let island = island(for: window) else { return [] }
        let presentation = island.presentation

        // A drag that started in Isle — an item leaving the shelf — isn't a
        // drop onto it. And nothing drops over a live alert.
        guard info.draggingSource == nil, viewModel.acceptsDrops else {
            presentation.endDrop(collapse: false)
            return []
        }
        guard let zone = dropZone(for: island) else { return [] }
        let pointer = window.convertPoint(toScreen: info.draggingLocation)

        if !presentation.isDropTarget {
            guard zone.contains(pointer),
                  let urls = DropPayload.fileURLs(on: info.draggingPasteboard)
            else { return [] }
            viewModel.setDropPayload(DropPayload(urls: urls))
            for other in islands.values where other !== island {
                other.presentation.endDrop(collapse: true)
            }
            cancelSweepRecheck()
            presentation.beginDrop()
            updateClickThrough(island)
        } else if !zone.contains(pointer) {
            presentation.endDrop(collapse: true)
            updateClickThrough(island)
            return []
        }

        guard let payload = viewModel.dropPayload else { return [] }
        presentation.lightDropTarget(at: island.hosting.topLeftPoint(fromWindow: info.draggingLocation)) {
            self.viewModel.canPerform($0, with: payload)
        }
        guard presentation.litDropTarget != nil else { return [] }
        return Self.dropOperation(allowedBy: info.draggingSourceOperationMask)
    }

    /// What every target tells the source it did: a copy, or failing that
    /// a link — never a move. The shelf keeps only a path, Start Claude
    /// only opens one, and AirDrop sends a copy of its own, so the source's
    /// file has to stay exactly where it was. `.generic` doesn't promise
    /// that: plenty of sources — another shelf, a file manager, a list in an
    /// app — read it as a move and take their copy away once the drop lands.
    ///
    /// Copy before link because every file source offers it, so the cursor
    /// shows the same badge whatever the drag came from. A source offering
    /// neither — Command held over a Finder drag asks for a move and nothing
    /// else — gets no drop, rather than one it would take for a move.
    static func dropOperation(allowedBy mask: NSDragOperation) -> NSDragOperation {
        if mask.contains(.copy) { return .copy }
        if mask.contains(.link) { return .link }
        return []
    }

    func dragExited(_ window: NotchWindow) {
        guard let island = island(for: window), island.presentation.isDropTarget else { return }
        island.presentation.endDrop(collapse: true)
        if !islands.values.contains(where: { $0.presentation.isDropTarget }) {
            viewModel.setDropPayload(nil)
        }
    }

    func performDrop(_ info: any NSDraggingInfo, in window: NotchWindow) -> Bool {
        guard let island = island(for: window) else { return false }
        let target = island.presentation.litDropTarget
        let payload = viewModel.dropPayload
        island.presentation.endDrop(collapse: false)
        viewModel.setDropPayload(nil)
        fileDrag.dragConcluded()
        guard island.presentation.state.isExpanded, let target, let payload,
              viewModel.canPerform(target, with: payload)
        else { return false }
        // After AppKit is done with the drop: Terminal and the share sheet
        // shouldn't come up from inside its callback.
        DispatchQueue.main.async { [viewModel] in
            viewModel.performDrop(target, with: payload)
        }
        return true
    }

    func dragEnded(_ window: NotchWindow) {
        guard let island = island(for: window) else { return }
        island.presentation.endDrop(collapse: false)
        if !islands.values.contains(where: { $0.presentation.isDropTarget }) {
            viewModel.setDropPayload(nil)
        }
    }
}
