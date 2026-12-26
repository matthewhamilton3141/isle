//
//  haptics-tests.swift
//
//  When the island taps the trackpad: for what the pointer did, and nothing
//  else. The real controller's islands, unseen, with the taps counted
//  instead of made. Run with scripts/test-haptics.sh.
//

import AppKit
import SwiftUI

@MainActor var passes = 0
@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if ok { passes += 1; print("  ok    \(name)") } else { failures += 1; print("  FAIL  \(name)  \(detail())") }
}
@MainActor func spin(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
@MainActor func fixture(_ name: String) -> ClaudePanelFixture { ClaudePanelFixture.all.first { $0.name == name }! }

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.haptics.\(UUID().uuidString)")!)
        settings.mode = .both
        var taps = 0
        func fresh() -> (NotchViewModel, NotchWindowController, IslandPresentation) {
            let vm = NotchViewModel(settings: settings)
            vm.tapTrackpad = { taps += 1 }
            let controller = NotchWindowController(viewModel: vm, settings: settings)
            controller.showUnseen()
            guard let main = controller.unseenIsland(.main) else { print("no island: skipped"); exit(0) }
            vm.applyPreviewFixture(fixture("working_tool")); spin(0.8)
            return (vm, controller, main.presentation)
        }
        var (vm, controller, island) = fresh()

        /// Taps while `change` happens and settles; past the throttle.
        func count(_ change: () -> Void) -> Int { spin(0.4); taps = 0; change(); spin(0.8); return taps }
        func expect(_ wanted: Int, open: Bool, _ name: String, _ change: () -> Void) {
            let n = count(change)
            check(n == wanted && island.state.isExpanded == open, name, "\(n) taps, \(island.state.isExpanded ? "open" : "closed")")
        }

        print("the pointer somewhere else on the screen")
        for alert in ["approval_short", "question_2", "failed"] {
            expect(0, open: true, "\(alert): the panel opens itself, no tap") { vm.applyPreviewFixture(fixture(alert)) }
            expect(0, open: false, "\(alert): dealt with elsewhere, it closes, no tap") { vm.applyPreviewFixture(fixture("working_tool")) }
        }
        expect(0, open: true, "a shortcut opens it: no tap") { island.openFromShortcut() }
        expect(0, open: false, "a click in another app puts it away: no tap") { controller.closeHeldIsland() }

        #if !OLD
        print("the pointer on the island")
        expect(1, open: true, "arriving opens it: a tap") { island.setHovering(true, byPointer: true) }
        expect(0, open: true, "an alert while it's open: none") { vm.applyPreviewFixture(fixture("approval_short")) }
        expect(0, open: true, "leaving: an alert that came meanwhile keeps it open, so none") { island.setHovering(false, byPointer: true) }
        expect(0, open: true, "back on it: none") { island.setHovering(true, byPointer: true) }
        expect(1, open: false, "leaving an alert that was looked at closes it: a tap") { island.setHovering(false, byPointer: true) }
        // Afresh: a fixture doesn't re-arm a dismissed alert, as a real one does.
        (vm, controller, island) = fresh()
        expect(0, open: true, "an alert opens it") { vm.applyPreviewFixture(fixture("question_2")) }
        expect(0, open: true, "going over to it changes nothing: none") { island.setHovering(true, byPointer: true) }
        expect(1, open: false, "a click that puts it away: a tap") { island.dismissAlert() }
        vm.applyPreviewFixture(fixture("working_tool")); spin(0.4)
        expect(1, open: true, "a click that opens it: a tap") { island.openFromClick() }
        expect(0, open: false, "closed because a display went, not by the pointer: none") { island.setHovering(false) }
        expect(1, open: true, "a file dragged onto it: a tap") { island.beginDrop() }
        expect(1, open: false, "and off it: a tap") { island.endDrop(collapse: true) }
        settings.haptics = false
        expect(0, open: true, "haptics off: none") { island.setHovering(true, byPointer: true) }
        #endif
        print("\(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
