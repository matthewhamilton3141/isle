//
//  tear-off-tests.swift
//
//  A face torn off its tile, end to end short of the controller: two islands
//  built the way Isle builds them, the press on Home's Music tile driven
//  through the real window's `sendEvent`, the drag carried on by the new
//  island, the put-down, and going back. And what each island then shows.
//
//  The windows are at alpha 0 and ignore the mouse: nothing is shown and
//  nothing takes keys. With a folder as its argument it also writes a PNG of
//  each state there. Run with scripts/test-tear-off.sh.
//

import SwiftUI
import AppKit

@MainActor var passes = 0
@MainActor var failures = 0

@MainActor func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if ok { passes += 1; print("  ok    \(name)") } else { failures += 1; print("  FAIL  \(name)  \(detail())") }
}
@MainActor func spin(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

/// One island, wired as the controller wires it, with a pointer of the test's.
@MainActor final class Rig {
    let island: IslandPresentation
    let window: NotchWindow
    let hosting: NotchHostingView<NotchRootView>
    let carry: IslandCarry
    var placed: [IslandPlacement] = []
    private final class Box { var rect: CGRect? }
    private let box = Box()

    init(_ vm: NotchViewModel, _ scope: IslandScope, _ metrics: NotchMetrics, pointer: @escaping () -> IslandCarry.Pointer) {
        island = IslandPresentation(content: vm, scope: scope)
        island.metrics = metrics
        let box = box
        (window, hosting) = NotchWindowController.makePanel(viewModel: vm, presentation: island, metrics: metrics) { box.rect = $0 }
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.attachContent(hosting)
        let carry = IslandCarry(presentation: island, window: window)
        self.carry = carry
        carry.pointer = pointer
        carry.reduceMotion = { false }
        carry.drawnRect = { [weak self] in self?.drawn }
        carry.onPlaced = { [weak self] in self?.placed.append($0) }
        carry.closedWidth = { FloatingPillLayout.pill(for: vm, scope: scope).size.width }
        window.pressInterceptor = { [weak carry] in carry?.handle($0) ?? .pass }
    }
    var drawn: CGRect? {
        box.rect.map { CGRect(x: window.frame.minX + $0.minX, y: window.frame.maxY - $0.maxY, width: $0.width, height: $0.height) }
    }
    func shoot(_ name: String) {
        guard CommandLine.arguments.count > 1, let r = box.rect else { return }
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let k = CGFloat(rep.pixelsWide) / hosting.bounds.width, c = r.insetBy(dx: -14, dy: -14)
        let out = NSImage(size: c.size, flipped: false) { all in
            NSColor(white: 0.55, alpha: 1).setFill(); all.fill()
            let img = NSImage(size: self.hosting.bounds.size); img.addRepresentation(rep)
            img.draw(in: all, from: CGRect(x: c.minX, y: self.hosting.bounds.height - c.maxY, width: c.width, height: c.height), operation: .sourceOver, fraction: 1)
            return true
        }
        _ = k
        guard let tiff = out.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png"))
    }
}

@MainActor func run() {
    NSApplication.shared.setActivationPolicy(.prohibited)
    guard let screen = NSScreen.main else { print("no screen: skipped"); exit(0) }
    let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.tearoff.\(UUID().uuidString)")!)
    settings.mode = .both
    settings.panelBackground = .black
    let vm = NotchViewModel(settings: settings)
    func fixture(_ name: String) -> ClaudePanelFixture { ClaudePanelFixture.all.first { $0.name == name }! }
    vm.applyPreviewFixture(fixture("working_tool"))
    var track = MediaPlaybackModel()
    track.title = "Weird Fishes"; track.artist = "Radiohead"; track.duration = 318; track.isPlaying = true; track.playbackRate = 1
    track.bundleIdentifier = "com.spotify.client"; track.timestamp = Date()
    track.artwork = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in
        NSGradient(starting: .systemOrange, ending: .systemPurple)!.draw(in: r, angle: 60); return true
    }
    vm.applyPreviewMedia(track)

    let metrics = NotchMetrics(screen: screen), bounds = metrics.placementBounds
    var pointer = IslandCarry.Pointer(location: .zero, buttonDown: false)
    let main = Rig(vm, .main, metrics) { pointer }
    var torn: Rig?
    var merges = 0
    main.carry.tearableTile = { point in
        guard main.island.place == .home else { return nil }
        let local = main.hosting.topLeftPoint(fromWindow: main.window.convertPoint(fromScreen: point))
        return main.island.tileFrames.first { $0.value.contains(local) && IslandScope.canTear($0.key, offered: vm.offeredTabs) }?.key
    }
    main.carry.onTear = { tab, point in
        let rig = Rig(vm, .face(tab), metrics) { pointer }
        rig.carry.merges = { _, top in bounds.captures(top) }
        rig.carry.onMerge = { merges += 1; vm.setTornFaces([]) }
        rig.carry.place(.floating(anchor: CGPoint(x: point.x, y: point.y + IslandFloat.pillHeight / 2)))
        rig.window.orderFrontRegardless()
        torn = rig
        vm.setTornFaces([tab])
        main.island.setHovering(false)
        return rig.carry
    }
    main.carry.place(.docked)
    main.window.orderFrontRegardless()
    spin(0.5)
    main.shoot("1-main-closed")
    let before = main.drawn?.width ?? 0
    vm.selectHome()
    main.island.setHovering(true)
    spin(1.2)
    main.shoot("2-main-home")

    print("the tile")
    let tile = main.island.tileFrames[.music]
    check(main.island.place == .home && tile != nil && main.island.tileFrames[.claude] != nil, "Home says where its tiles are", "\(main.island.tileFrames)")
    guard let tile else { exit(1) }
    let start = main.window.convertPoint(toScreen: main.hosting.convert(CGPoint(x: tile.midX, y: main.hosting.isFlipped ? tile.midY : main.hosting.bounds.height - tile.midY), to: nil))
    check(main.carry.tearableTile(start) == .music, "and the press is on Music's", "\(start)")

    func send(_ type: NSEvent.EventType, _ p: CGPoint) {
        pointer = .init(location: p, buttonDown: type != .leftMouseUp)
        main.window.sendEvent(NSEvent.mouseEvent(with: type, location: main.window.convertPoint(fromScreen: p), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: main.window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
    }

    print("dragged off")
    send(.leftMouseDown, start)
    send(.leftMouseDragged, CGPoint(x: start.x - 8, y: start.y))
    check(torn == nil, "8pt: nothing yet")
    send(.leftMouseDragged, CGPoint(x: start.x - 20, y: start.y - 10))
    guard let pill = torn else { check(false, "20pt: Music comes off"); exit(1) }
    check(vm.tornFaces == [.music] && !vm.availableTabs.contains(.music), "20pt: Music comes off, and off the main island")
    check(main.carry.isTearing && pill.carry.isBusy, "both know it's in the hand")
    for i in 1...30 {
        send(.leftMouseDragged, CGPoint(x: start.x - CGFloat(i) * 8, y: start.y - CGFloat(i) * 12)); spin(0.01)
    }
    spin(0.5)
    let end = pointer.location
    if let d = pill.drawn { check(abs(d.midX - end.x) <= 1.5 && abs(d.midY - end.y) <= 1.5, "the capsule is centred under the pointer", "\(d) \(end)") } else { check(false, "the capsule is drawn") }
    send(.leftMouseUp, end)
    spin(0.8)
    check(!main.carry.isTearing && !pill.carry.isBusy, "let go: neither is busy")
    check(pill.placed.count == 1 && pill.placed[0].isFloating && merges == 0, "put down once, off the notch", "\(pill.placed)")
    check(vm.isHome && main.island.placement == .docked, "the tile wasn't clicked, and the main island hasn't moved")

    print("what each shows")
    let p = FloatingPillLayout.pill(for: vm, scope: .face(.music)), m = FloatingPillLayout.pill(for: vm)
    check(p.music != nil && p.claude == nil, "the torn capsule: Music alone")
    check(m.music == nil && m.claude != nil, "the main island: Claude, without Music")
    check(pill.drawn?.size == p.size, "drawn at its own size", "\(String(describing: pill.drawn)) \(p.size)")
    check((main.drawn?.width ?? 0) != before, "the closed island on the notch has let Music's side go")
    main.shoot("3-main-without-music"); pill.shoot("4-torn-closed")

    print("an alert is the main island's")
    vm.applyPreviewFixture(fixture("approval_websearch"))
    spin(1.2)
    check(main.island.state.isExpanded && !pill.island.state.isExpanded, "an approval opens the main island and not Music")
    pill.island.setHovering(true); spin(1.0)
    check(pill.island.place == .face(.music) && pill.island.state.isExpanded, "hovered, Music opens on Music, alert or not")
    pill.shoot("5-torn-open"); main.shoot("6-main-approval")
    pill.island.setHovering(false); spin(0.6)
    check(main.island.state.isExpanded, "leaving it doesn't dismiss the alert")
    vm.applyPreviewFixture(fixture("working_tool"))
    vm.pinPreviewToast(NotchViewModel.previewToasts()[0]); spin(0.6)
    check(FloatingPillLayout.pill(for: vm, scope: .face(.music)).toast == nil, "a toast is the main island's too")

    print("carried home")
    guard let d = pill.drawn else { exit(1) }
    func sendPill(_ type: NSEvent.EventType, _ p: CGPoint) {
        pointer = .init(location: p, buttonDown: type != .leftMouseUp)
        pill.window.sendEvent(NSEvent.mouseEvent(with: type, location: pill.window.convertPoint(fromScreen: p), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: pill.window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
    }
    let grab = CGPoint(x: d.midX, y: d.midY)
    sendPill(.leftMouseDown, grab)
    sendPill(.leftMouseDragged, CGPoint(x: grab.x + 10, y: grab.y + 10))
    sendPill(.leftMouseDragged, CGPoint(x: bounds.dock.x, y: bounds.dock.y - 24))
    check(pill.island.placement.isFloating && merges == 0, "at the notch, still in the hand: not merged, nor drawn docked")
    sendPill(.leftMouseUp, CGPoint(x: bounds.dock.x, y: bounds.dock.y - 24))
    check(merges == 1 && vm.availableTabs.contains(.music), "let go there: Music is back on the main island")

    main.window.orderOut(nil); pill.window.orderOut(nil)
    controllerChecks()
    print("\n\(passes) passed, \(failures) failed")
    exit(failures == 0 ? 0 : 1)
}

/// The same through `NotchWindowController` itself, with its own wiring:
/// what the islands above stand in for. The first build crashed here, in the
/// fade as a face went back (24 Dec).
@MainActor func controllerChecks() {
    let suite = "isle.tearoff.controller.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var pointer = IslandCarry.Pointer(location: .zero, buttonDown: false)

    func launch() -> (NotchWindowController, NotchViewModel, AppSettings) {
        let settings = AppSettings(defaults: defaults)
        settings.displayScope = .builtIn
        if settings.mode == nil { settings.mode = .both }
        let vm = NotchViewModel(settings: settings)
        vm.applyPreviewFixture(ClaudePanelFixture.all.first { $0.name == "working_tool" }!)
        var track = MediaPlaybackModel()
        track.title = "Weird Fishes"; track.artist = "Radiohead"; track.duration = 318; track.isPlaying = true
        vm.applyPreviewMedia(track)
        let controller = NotchWindowController(viewModel: vm, settings: settings)
        controller.showUnseen()
        controller.unseenIsland(.main)?.carry.pointer = { pointer }
        spin(0.5)
        return (controller, vm, settings)
    }
    func send(_ type: NSEvent.EventType, _ p: CGPoint, to window: NotchWindow) {
        pointer = .init(location: p, buttonDown: type != .leftMouseUp)
        window.sendEvent(NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: p), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
    }
    func tearOff(_ c: NotchWindowController, _ vm: NotchViewModel, to end: CGPoint) {
        guard let main = c.unseenIsland(.main) else { return }
        vm.selectHome(); main.presentation.setHovering(true); spin(1.0)
        guard let tile = main.presentation.tileFrames[.music] else { return }
        let h = main.hosting, y = h.isFlipped ? tile.midY : h.bounds.height - tile.midY
        let start = main.window.convertPoint(toScreen: h.convert(CGPoint(x: tile.midX, y: y), to: nil))
        send(.leftMouseDown, start, to: main.window)
        send(.leftMouseDragged, CGPoint(x: start.x - 25, y: start.y - 5), to: main.window)
        for i in 1...10 {
            let k = CGFloat(i) / 10
            send(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * k, y: start.y + (end.y - start.y) * k), to: main.window)
            spin(0.01)
        }
        send(.leftMouseUp, end, to: main.window)
        spin(0.7)
    }
    func putBack(_ c: NotchWindowController, dock: CGPoint) {
        guard let pill = c.unseenIsland(.face(.music)), let d = pill.drawn else { return }
        pill.carry.pointer = { pointer }
        let grab = CGPoint(x: d.midX, y: d.midY)
        send(.leftMouseDown, grab, to: pill.window)
        send(.leftMouseDragged, CGPoint(x: grab.x + 12, y: grab.y + 12), to: pill.window)
        send(.leftMouseDragged, CGPoint(x: dock.x, y: dock.y - 24), to: pill.window)
        send(.leftMouseUp, CGPoint(x: dock.x, y: dock.y - 24), to: pill.window)
    }

    print("the real controller")
    var (c, vm, settings) = launch()
    settings.mode = .both
    guard let bounds = c.unseenIsland(.main)?.presentation.metrics?.placementBounds else { check(false, "a main island"); return }
    check(c.unseenIsland(.face(.music)) == nil, "nothing torn to begin with")
    let spot = CGPoint(x: bounds.screen.midX - 200, y: bounds.screen.midY)
    tearOff(c, vm, to: spot)
    check(c.unseenIsland(.face(.music))?.presentation.placement.isFloating == true && vm.tornFaces == [.music], "Music comes off onto an island of its own")
    check(settings.islandOffsets.keys.contains { $0.hasSuffix("|music") } && settings.islandOffsets.count == 1, "its place is remembered, and nothing else's", "\(settings.islandOffsets)")
    check(c.hasFloatingIsland, "Return Island to Notch is offered")

    print("relaunched")
    let was = c.unseenIsland(.face(.music))?.drawn
    c.hide()
    (c, vm, settings) = launch()
    let now = c.unseenIsland(.face(.music))?.drawn
    check(vm.tornFaces == [.music] && now != nil, "Music is still off")
    check(was != nil && now.map { abs($0.midX - was!.midX) <= 1 && abs($0.midY - was!.midY) <= 1 } == true, "where it was left", "\(String(describing: was)) \(String(describing: now))")

    print("the mode changes")
    settings.mode = .music; spin(0.4)
    check(c.unseenIsland(.face(.music)) == nil && vm.availableTabs == [.music], "Music only: it's back on the main island")
    settings.mode = .both; spin(0.4)
    check(c.unseenIsland(.face(.music)) != nil && vm.tornFaces == [.music], "Both again: off again")

    print("the playbar")
    var seeks: [Double] = []
    vm.previewSeek = { seeks.append($0) }
    if let pill = c.unseenIsland(.face(.music)) {
        pill.carry.pointer = { pointer }
        pill.presentation.setHovering(true); spin(1.2)
        func press(_ from: CGPoint, _ moves: [CGPoint], hold: Double = 0) {
            send(.leftMouseDown, from, to: pill.window); spin(0.02 + hold)
            for m in moves { send(.leftMouseDragged, m, to: pill.window); spin(0.02) }
            send(.leftMouseUp, moves.last ?? from, to: pill.window); spin(0.05)
        }
        // Where the bar is: the first height a sideways drag scrubs at.
        let d = c.unseenIsland(.face(.music))!.drawn!
        var bar: CGPoint?
        for down in stride(from: 70.0, through: 115, by: 3) where bar == nil {
            let p = CGPoint(x: d.minX + 312, y: d.maxY - down)
            press(p, [CGPoint(x: p.x + 8, y: p.y), CGPoint(x: p.x + 30, y: p.y)])
            if !seeks.isEmpty { bar = p }
        }
        check(bar != nil && seeks.count == 1 && seeks[0] > 0 && seeks[0] < 1, "dragged along, it seeks once, on release", "\(seeks)")
        if let bar {
            seeks = []
            press(bar, [])
            check(seeks.isEmpty && vm.scrubTarget == nil, "clicked, it doesn't", "\(seeks)")
            let placed = pill.presentation.placement
            press(bar, [CGPoint(x: bar.x - 60, y: bar.y + 40)], hold: 0.7)
            check(pill.presentation.placement == placed && !pill.carry.isBusy, "held there, the island stays where it is")
            seeks = []
            press(bar, [CGPoint(x: bar.x + 9, y: bar.y), CGPoint(x: bar.x + 60, y: bar.y)], hold: 1.6)
            check(seeks.count == 1 && pill.presentation.placement == placed, "held, then dragged along it: it scrubs", "\(seeks)")
            seeks = []
            // On the cover, a hold still picks it up.
            let cover = CGPoint(x: d.minX + 70, y: d.midY)
            press(cover, [CGPoint(x: cover.x - 60, y: cover.y + 40)], hold: 0.7)
            check(pill.presentation.placement != placed && seeks.isEmpty, "held on the cover, it's picked up, and the song stays put")
        }
        pill.presentation.setHovering(false); spin(0.8)
    }
    // On the notch, where the same hold took the whole island off.
    tearOffPutBackThenHoldBar()
    func tearOffPutBackThenHoldBar() {
        putBack(c, dock: bounds.dock); spin(0.3)
        guard let main = c.unseenIsland(.main) else { return }
        vm.selectTab(.music); main.presentation.setHovering(true); spin(1.2)
        let d = c.unseenIsland(.main)!.drawn!
        var bar: CGPoint?
        seeks = []
        for down in stride(from: 70.0, through: 115, by: 3) where bar == nil {
            let p = CGPoint(x: d.minX + 330, y: d.maxY - down)
            send(.leftMouseDown, p, to: main.window); spin(0.02)
            for dx in [8.0, 30] { send(.leftMouseDragged, CGPoint(x: p.x + dx, y: p.y), to: main.window); spin(0.02) }
            send(.leftMouseUp, CGPoint(x: p.x + 30, y: p.y), to: main.window); spin(0.05)
            if !seeks.isEmpty { bar = p }
        }
        guard let bar else { check(false, "the bar on the notch"); return }
        send(.leftMouseDown, bar, to: main.window); spin(1.7)
        check(main.presentation.placement == .docked && !main.carry.isBusy, "on the notch, 1.7s on the bar takes nothing off")
        send(.leftMouseUp, bar, to: main.window); spin(0.1)
        let cover = CGPoint(x: d.minX + 80, y: d.midY)
        send(.leftMouseDown, cover, to: main.window); spin(1.7)
        check(main.presentation.placement.isFloating, "the same on the cover does")
        send(.leftMouseUp, cover, to: main.window); spin(0.6)
        c.returnIslandsToNotch(); main.presentation.setHovering(false); spin(1)
        tearOff(c, vm, to: spot)
    }

    print("put back, for real")
    weak var window = c.unseenIsland(.face(.music))?.window
    putBack(c, dock: bounds.dock)
    check(c.unseenIsland(.face(.music)) == nil && vm.tornFaces.isEmpty && settings.islandOffsets.isEmpty, "dropped on the notch: merged and forgotten")
    spin(0.6)
    check(window?.isVisible != true, "its window is gone")
    for i in 1...5 { tearOff(c, vm, to: CGPoint(x: spot.x + CGFloat(i) * 30, y: spot.y)); putBack(c, dock: bounds.dock); spin(0.1) }
    check(vm.tornFaces.isEmpty && c.unseenIsland(.main) != nil, "five more times, quickly")
    tearOff(c, vm, to: spot)
    c.returnIslandsToNotch(); spin(0.5)
    check(vm.tornFaces.isEmpty && !c.hasFloatingIsland, "and from the menu bar")

    print("the fade")
    let w = NotchWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40))
    w.ignoresMouseEvents = true; w.alphaValue = 0.02; w.orderFrontRegardless()
    var done = false
    w.fadeOut(over: 0.3) { done = true }
    spin(0.12)
    let mid = w.alphaValue
    spin(0.5)
    check(mid > 0 && mid < 0.02 && w.alphaValue == 0 && done && !w.isVisible, "goes by steps, then off screen", "\(mid) \(w.alphaValue) \(done)")
    c.hide()
}

@main struct Main { @MainActor static func main() { run() } }
