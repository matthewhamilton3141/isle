//
//  lift-tests.swift
//
//  The island over the desktops while they slide (`IslandLift`), open or not: when
//  it's lifted, when it isn't, and that it is never off screen on the way.
//  The real controller's islands, unseen. Whether a window is lifted is read
//  from the window server's own order: it ranks above another unseen window
//  whose level is higher. A swipe itself isn't made here. Run with
//  scripts/test-lift.sh.
//

import AppKit
import SwiftUI

@MainActor var passes = 0
@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if ok { passes += 1; print("  ok    \(name)") } else { failures += 1; print("  FAIL  \(name)  \(detail())") }
}
@MainActor func spin(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.lift.\(UUID().uuidString)")!)
        settings.panelBackground = .prism
        settings.expandOnAlert = false
        let vm = NotchViewModel(settings: settings)
        let controller = NotchWindowController(viewModel: vm, settings: settings)
        controller.showUnseen()
        guard let main = controller.unseenIsland(.main) else { print("no island: skipped"); exit(0) }
        let island = main.presentation, window = main.window
        vm.applyPreviewFixture(ClaudePanelFixture.all.first { $0.name == "working_tool" }!)

        // A higher window level, on the desktops.
        let marker = NSPanel(contentRect: window.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        marker.alphaValue = 0; marker.ignoresMouseEvents = true; marker.isOpaque = false; marker.backgroundColor = .clear
        marker.level = .init(rawValue: 101); marker.collectionBehavior = window.collectionBehavior
        marker.orderFrontRegardless()

        func order() -> [Int] {
            (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { $0[kCGWindowNumber as String] as? Int }
        }
        func up(_ w: NSWindow) -> Bool? {
            let all = order()
            guard let a = all.firstIndex(of: w.windowNumber), let b = all.firstIndex(of: marker.windowNumber) else { return nil }
            return a < b
        }
        func expect(_ wanted: Bool, _ name: String) { check(up(window) == wanted, name, "\(String(describing: up(window)))") }

        spin(1.2)
        expect(true, "closed on the notch: lifted")
        if window.hasGlass {
            let all = order()
            check(up(window.glassWindow) == true, "its glass goes with it")
            check((all.firstIndex(of: window.windowNumber) ?? 0) < (all.firstIndex(of: window.glassWindow.windowNumber) ?? -1), "and stays under it")
        }

        island.openFromShortcut(); spin(0.05)
        expect(true, "opening: still up")
        spin(1); expect(true, "open: still up")

        let lift = IslandLift.shared
        for (yield, name) in [(IslandLift.Yield.drag, "files in hand"), (.menu, "a menu on it"), (.covered, "screen locked")] {
            lift.setYielding(yield, true); spin(0.1); expect(false, "\(name): down")
            lift.setYielding(yield, false); spin(0.1); expect(true, "and up again after")
        }
        lift.setYielding(.drag, true); lift.setYielding(.covered, true); lift.setYielding(.drag, false); spin(0.1)
        expect(false, "two at once: down until both are over")
        lift.setYielding(.covered, false); spin(0.1); expect(true, "then up")
        NotificationCenter.default.post(name: NSMenu.didBeginTrackingNotification, object: NSMenu()); spin(0.1)
        expect(false, "AppKit's own word for a menu does it")
        NotificationCenter.default.post(name: NSMenu.didEndTrackingNotification, object: NSMenu()); spin(0.1)
        expect(true, "and for its end")

        if let kind = NSClassFromString("NSToolTipPanel") as? NSPanel.Type {
            let tip = kind.init(contentRect: NSRect(x: 0, y: 0, width: 40, height: 14), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            tip.alphaValue = 0; tip.ignoresMouseEvents = true; tip.isReleasedWhenClosed = false; tip.level = .popUpMenu
            tip.setFrame(NSRect(x: 4, y: 4, width: 60, height: 16), display: false); tip.orderFrontRegardless(); spin(0.2)
            check(up(tip) == true, "a tooltip goes up too", "\(String(describing: up(tip)))")
            let all = order()
            check((all.firstIndex(of: tip.windowNumber) ?? 99) < (all.firstIndex(of: window.windowNumber) ?? -1), "over the island", "level \(tip.level.rawValue)")
            tip.orderOut(nil)
        } else { check(false, "AppKit's tooltip window has the name it had") }

        controller.closeHeldIsland(); spin(1); expect(true, "closed: still up")

        window.orderOut(nil); window.orderFrontRegardless(); spin(0.1)
        expect(true, "off screen and back: still lifted")

        island.placement = .floating(anchor: CGPoint(x: 600, y: 500)); spin(0.5)
        expect(true, "off the notch, on glass: up")
        controller.hide(); spin(0.2)
        check(up(window) == nil, "hidden: off screen")

        print("\(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
