//
//  wings-clear-tests.swift
//
//  Nothing the open island draws is under the camera, where nobody could see
//  or click it: every fixture, open on the notch, on its own face and on the
//  session list. Read from the pixels: the panel is black there and has to
//  stay black. (The + for a new session pushed the session chip under it.)
//  And the faces go round: past the last is the first, and back.
//
//  The shipping NotchRootView in the real NotchWindow, invisible. Run with
//  scripts/test-wings-clear.sh, which shares the fixtures out over a few
//  processes: `<n> <of>`, and a folder for a PNG of each failure.
//

import SwiftUI
import AppKit

@MainActor var passes = 0
@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if ok { passes += 1 } else { failures += 1; print("  FAIL  \(name)  \(detail())") }
}
@MainActor func spin(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

/// Swiping goes round the faces there are.
@MainActor func loops() {
    let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.wingsclear.loops")!)
    settings.mode = .both
    let vm = NotchViewModel(settings: settings), tabs = vm.availableTabs
    guard tabs.count > 1, let first = tabs.first, let last = tabs.last else { return check(false, "faces to go round", "\(tabs)") }
    check(vm.neighbor(of: last, step: 1) == first, "past the last is the first")
    check(vm.neighbor(of: first, step: -1) == last, "before the first is the last")
    check(zip(tabs, tabs.dropFirst()).allSatisfy { vm.neighbor(of: $0, step: 1) == $1 && vm.neighbor(of: $1, step: -1) == $0 }, "and between them as ever")
    settings.pomodoroEnabled = false; settings.showCalendarEvents = false; settings.showReminders = false
    let two = vm.availableTabs
    check(two.count == 2 && [-1, 1].allSatisfy { vm.neighbor(of: two[0], step: $0) == two[1] && vm.neighbor(of: two[1], step: $0) == two[0] },
          "two faces: either way is the other", "\(two)")
    settings.mode = .claude
    let one = vm.availableTabs
    check(one.count == 1 && vm.neighbor(of: one[0], step: 1) == nil && vm.neighbor(of: one[0], step: -1) == nil, "one face has nowhere to go", "\(one)")
}

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let args = CommandLine.arguments
        let shard = args.count > 2 ? Int(args[1])! : 0, shards = args.count > 2 ? Int(args[2])! : 1
        let folder = args.count > 3 ? args[3] : nil
        guard let screen = NotchMetrics.preferredScreen(), screen.safeAreaInsets.top > 0 else {
            print("no camera on this screen: skipped"); exit(0)
        }
        let metrics = NotchMetrics(screen: screen), notch = metrics.notchSize

        if shard == 0 { loops() }
        for (index, fixture) in ClaudePanelFixture.all.enumerated() where index % shards == shard {
            do {
                let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.wingsclear")!)
                settings.mode = .both
                fixture.configure(settings)
                settings.panelBackground = .black
                let vm = NotchViewModel(settings: settings)
                vm.applyPreviewFixture(fixture)
                let island = IslandPresentation(content: vm)
                island.metrics = metrics
                let (window, hosting) = NotchWindowController.makePanel(viewModel: vm, presentation: island, metrics: metrics) { _ in }
                window.alphaValue = 0
                window.ignoresMouseEvents = true
                window.attachContent(hosting)
                window.place(metrics.maximumFrame)
                window.orderFrontRegardless()
                island.setHovering(true)
                spin(0.45)

                /// Points lit under the camera, a point in from its edges.
                @MainActor func lit(_ what: String) {
                    let w = Int(hosting.bounds.width), h = Int(hosting.bounds.height)
                    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
                    hosting.layoutSubtreeIfNeeded(); hosting.display()
                    hosting.layer!.render(in: ctx)
                    let px = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
                    var count = 0, left = w, right = 0
                    for y in 1..<Int(notch.height) - 1 {
                        for x in Int(CGFloat(w) / 2 - notch.width / 2) + 1..<Int(CGFloat(w) / 2 + notch.width / 2) - 1 {
                            let i = (y * w + x) * 4
                            if max(px[i], px[i + 1], px[i + 2]) > 8 { count += 1; left = min(left, x); right = max(right, x) }
                        }
                    }
                    check(count == 0, "\(fixture.name)\(what): nothing under the camera", "\(count) points lit, x \(left - w / 2)...\(right - w / 2) from its middle")
                    if count > 0, let folder, let image = ctx.makeImage() {
                        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
                            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(fixture.name)\(what).png"))
                    }
                }
                check(island.state.isExpanded, "\(fixture.name): open")
                lit("")
                if vm.expandedPlace == .face(.claude), !vm.sessionList.isEmpty, vm.pendingRequest == nil {
                    vm.showSessionList()
                    spin(0.45)
                    if vm.sessionListShown { lit(" list") }
                }
                window.orderOut(nil)
            }
        }
        print("wings-clear \(shard + 1)/\(shards): \(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
