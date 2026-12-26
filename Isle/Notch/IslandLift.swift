//
//  IslandLift.swift
//
//  Keeps the island where it is while the desktops slide past.
//
//  The island's window is on every desktop and over every full-screen app
//  (`.canJoinAllSpaces`, `.fullScreenAuxiliary`), which settles where it is
//  before and after a swipe between them but not during one: the window
//  belongs to the desktops, and macOS animates it with them. AppKit has
//  nothing for a window that belongs to none. The window server does: a
//  space of its own, a level above the desktops', which a swipe doesn't
//  move. Other notch apps do the same.
//
//  Those calls are private, so each is looked up by name, and without any
//  one of them the island is simply as it was.
//
//  Open or closed, on the notch or off it. It used to come down as the
//  panel opened, and that was a blink: the window had been moved off the
//  desktops, and on the way back it was on nothing for a frame, about three
//  opens in four. So now it's added to the space and stays on the desktops
//  as well, which filmed at 120 frames a second has no gap either way, and
//  it doesn't come down for an open at all. Glass reads what's behind it
//  from up there just the same (measured, 2026-12-25).
//
//  Everything in the raised space is above everything on the desktops,
//  whatever its window level. So it does come down for what has to be drawn
//  over it (`Yield`), and its own tooltips go up with it.
//

import AppKit

@MainActor
final class IslandLift {
    static let shared = IslandLift()

    /// What the islands come down for, for as long as it lasts.
    enum Yield {
        /// The screen is locked or the screen saver is running: the island
        /// says what Claude is doing, which is nobody else's business.
        case covered
        /// Files in the user's hand, on their way to the island or off its
        /// shelf: they're drawn on the desktops, and would go under it.
        case drag
        /// A menu of Isle's own, opened on the island.
        case menu
    }

    /// Above the desktops, which are at 0. The lowest there is.
    private static let level: Int32 = 1

    /// The windows that asked to be up, by number; they are while nothing
    /// is yielded to.
    private var lifted = Set<Int>()
    private var yields = Set<Yield>()

    private let server = WindowServer()
    private var space: UInt64?
    private var observers: [NSObjectProtocol] = []
    private var ownDrag: Timer?

    private init() {
        let distributed = DistributedNotificationCenter.default(), center = NotificationCenter.default
        func watch(_ center: NotificationCenter, _ name: Notification.Name, _ act: @escaping @MainActor (IslandLift, Any?) -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let object = note.object
                MainActor.assumeIsolated { if let self { act(self, object) } }
            })
        }
        for (name, covers) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false),
                               ("com.apple.screensaver.didstart", true), ("com.apple.screensaver.didstop", false)] {
            watch(distributed, .init(name)) { lift, _ in lift.setYielding(.covered, covers) }
        }
        watch(center, NSMenu.didBeginTrackingNotification) { lift, _ in lift.setYielding(.menu, true) }
        watch(center, NSMenu.didEndTrackingNotification) { lift, _ in lift.setYielding(.menu, false) }
        // A tooltip is a window AppKit makes, sizes and puts up itself.
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.didChangeOcclusionStateNotification] {
            watch(center, name) { lift, object in
                guard let window = object as? NSWindow, Self.isTooltip(window), !lift.lifted.isEmpty else { return }
                lift.set(window, lifted: true)
            }
        }
    }

    private static func isTooltip(_ window: NSWindow) -> Bool {
        NSStringFromClass(type(of: window)).contains("ToolTip")
    }

    /// The window's glass, a child window, goes where it goes.
    func set(_ window: NSWindow, lifted up: Bool) {
        let number = window.windowNumber
        guard number > 0, lifted.contains(number) != up else { return }
        if up { lifted.insert(number) } else { lifted.remove(number) }
        if yields.isEmpty { move([number], up: up) }
    }

    func setYielding(_ yield: Yield, _ now: Bool) {
        let was = yields.isEmpty
        if now { yields.insert(yield) } else { yields.remove(yield) }
        if yields.isEmpty != was { move(Array(lifted), up: yields.isEmpty) }
    }

    /// A file is being dragged off the island. Nothing says when that ends,
    /// so the button is looked at until it's up.
    func ownDragBegan() {
        setYielding(.drag, true)
        ownDrag?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            MainActor.assumeIsolated { self?.setYielding(.drag, false) }
        }
        ownDrag = timer
        // In every mode: a drag runs a loop of its own.
        RunLoop.main.add(timer, forMode: .common)
    }

    private func move(_ windows: [Int], up: Bool) {
        guard let server, !windows.isEmpty else { return }
        if up {
            let space = self.space ?? server.makeSpace(level: Self.level)
            self.space = space
            server.add(windows, to: space)
        } else if let space {
            server.remove(windows, from: space)
        }
    }
}

/// The window server's own calls, looked up by name.
private struct WindowServer {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Move = @convention(c) (Int32, CFArray, CFArray) -> Void

    private let connection: Int32
    private let create: Create
    private let setLevel: SetLevel
    private let show: Show
    private let putIn: Move
    private let takeOut: Move

    init?() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let connection = dlsym(library, "SLSMainConnectionID"),
              let create = dlsym(library, "SLSSpaceCreate"),
              let setLevel = dlsym(library, "SLSSpaceSetAbsoluteLevel"),
              let show = dlsym(library, "SLSShowSpaces"),
              let putIn = dlsym(library, "SLSAddWindowsToSpaces"),
              let takeOut = dlsym(library, "SLSRemoveWindowsFromSpaces")
        else { return nil }
        self.connection = unsafeBitCast(connection, to: Connection.self)()
        self.create = unsafeBitCast(create, to: Create.self)
        self.setLevel = unsafeBitCast(setLevel, to: SetLevel.self)
        self.show = unsafeBitCast(show, to: Show.self)
        self.putIn = unsafeBitCast(putIn, to: Move.self)
        self.takeOut = unsafeBitCast(takeOut, to: Move.self)
    }

    /// A space over the desktops, showing from now on. The window server
    /// takes it down with the process, however that ends.
    func makeSpace(level: Int32) -> UInt64 {
        let space = create(connection, 1, nil)   // 1: not a desktop, so the Finder draws no icons on it
        _ = setLevel(connection, space, level)
        _ = show(connection, [NSNumber(value: space)] as CFArray)
        return space
    }

    /// Into `space`, and still on every desktop: taken off those, a window
    /// is on nothing for a frame when it leaves `space` again.
    func add(_ windows: [Int], to space: UInt64) {
        putIn(connection, windows.map { NSNumber(value: $0) } as CFArray, [NSNumber(value: space)] as CFArray)
    }

    func remove(_ windows: [Int], from space: UInt64) {
        takeOut(connection, windows.map { NSNumber(value: $0) } as CFArray, [NSNumber(value: space)] as CFArray)
    }
}
