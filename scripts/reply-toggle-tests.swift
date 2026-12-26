//
//  reply-toggle-tests.swift
//
//  The reply field clicked open and clicked away from, over and over, at
//  many speeds: the island goes on working, and the field always gives up
//  the keys while it's still on the island. (Taken away with the keys in it,
//  its text input session froze the main thread for three seconds.)
//
//  The real controller and real clicks through the window, unseen. The
//  window is key to AppKit only: the keyboard stays with whoever has it, so
//  the freeze itself can't happen here; the order it came from can. Run with
//  scripts/test-reply-toggle.sh.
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
        let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.replytoggle")!)
        settings.mode = .both; settings.panelBackground = .prism
        let vm = NotchViewModel(settings: settings)
        let controller = NotchWindowController(viewModel: vm, settings: settings)
        controller.showUnseen()
        guard let main = controller.unseenIsland(.main) else { print("no island: skipped"); exit(0) }
        let window = main.window, island = main.presentation
        // Without the style that takes the window server's key focus.
        window.styleMask.remove(.nonactivatingPanel)
        vm.applyPreviewFixture(ClaudePanelFixture.all.first { $0.name == "rp_working_empty" }!)

        var pointer = CGPoint(x: 5, y: 5), down = false
        controller.pointerLocation = { pointer }
        main.carry.pointer = { .init(location: pointer, buttonDown: down) }
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: pointer), modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                               eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
        }
        func move(_ point: CGPoint) { pointer = point; controller.unseenPointerMoved(event(.mouseMoved)) }
        func click(_ point: CGPoint, hold: Double = 0) {
            move(point)
            down = true; window.sendEvent(event(.leftMouseDown)); if hold > 0 { spin(hold) }
            down = false; window.sendEvent(event(.leftMouseUp))
        }
        var drawn: CGRect { controller.unseenIsland(.main)!.drawn! }

        spin(0.8)
        let closed = drawn
        func open() { move(CGPoint(x: closed.midX, y: closed.minY - 200)); spin(0.05); move(CGPoint(x: closed.midX, y: closed.maxY - 8)); spin(0.8) }
        open()
        check(island.state.isExpanded && vm.canReply, "open, with a reply to write")

        // The reply bar, up from the foot of the panel.
        var up: CGFloat = 0
        for dy in stride(from: CGFloat(8), through: 60, by: 6) where up == 0 {
            click(CGPoint(x: drawn.minX + drawn.width * 0.6, y: drawn.minY + dy)); spin(0.12)
            if vm.composing == .reply { up = dy }
        }
        check(up > 0, "a click on the reply bar opens the field")
        guard up > 0 else { exit(1) }
        vm.endCompose(); spin(0.6)
        var bar: CGPoint { CGPoint(x: drawn.minX + drawn.width * 0.6, y: drawn.minY + up) }
        var away: CGPoint { CGPoint(x: drawn.midX + 60, y: drawn.minY + drawn.height * 0.55) }

        // Straight after it's let go, before anything has been redrawn: is
        // the field still being typed in, and is it still there?
        var closes = 0, released = 0, there = 0
        for (i, gap) in [0.4, 0.25, 0.15, 0.4, 0.08, 0.3].enumerated() {
            click(bar, hold: 0.02); spin(gap)
            let typedIn = window.firstResponder is NSText
            if i % 2 == 0 { click(away, hold: 0.02) } else { vm.endCompose() }
            if typedIn {
                closes += 1
                if !(window.firstResponder is NSText) { released += 1 }
                if !window.composeFields.allObjects.isEmpty { there += 1 }
            }
            spin(0.4)
        }
        check(closes >= 4, "the field took the keys each time it had time to", "\(closes)")
        check(released == closes, "and gave them up before it was taken away", "\(released) of \(closes)")
        check(there == closes, "while it was still on the island", "\(there) of \(closes)")

        let budget = Date(timeIntervalSinceNow: 14)
        var rounds = 0, broken: [String] = []
        let gaps = [0.0, 0.004, 0.01, 0.02, 0.035, 0.05, 0.08, 0.12, 0.18, 0.25]
        while Date() < budget {
            let gap = gaps[rounds % gaps.count], hold = gaps[(rounds * 3 + 1) % 6]
            rounds += 1
            for _ in 0..<(1 + rounds % 5) { click(bar, hold: hold); spin(gap); click(away, hold: hold); spin(gap) }
            spin(0.6); vm.endCompose(); spin(0.3)
            if window.allowsKey || !window.isVisible { broken.append("gap \(gap): key or gone") }
            click(bar, hold: 0.02); spin(0.4)
            if vm.composing != .reply || !(window.firstResponder is NSText) { broken.append("gap \(gap): no field") }
            click(away, hold: 0.02); spin(0.35)
            if vm.composing != nil { broken.append("gap \(gap): stuck open") }
        }
        check(broken.isEmpty, "\(rounds) rounds of clicking on and off, fast and slow: it still opens and closes", "\(broken)")
        move(CGPoint(x: closed.midX, y: 100)); spin(0.8)
        check(!island.state.isExpanded, "and the panel still closes behind the pointer")

        print("\(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
