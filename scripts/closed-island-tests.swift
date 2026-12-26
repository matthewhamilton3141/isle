//
//  closed-island-tests.swift
//
//  What the closed island shows for Claude: the icon alone, or its status
//  word beside it (`AppSettings.showStatusWords`), on the notch and off it,
//  alone and with music, in every state. With a folder as its argument it
//  also writes a PNG of each there. The window is offscreen, transparent
//  and never activates; nothing is shown. Run with
//  scripts/test-closed-island.sh.
//

import AppKit
import SwiftUI

@MainActor var passes = 0
@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if ok { passes += 1; print("  ok    \(name)") } else { failures += 1; print("  FAIL  \(name)  \(detail())") }
}
@MainActor func spin(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

@MainActor final class Closed {
    let settings: AppSettings
    let vm: NotchViewModel
    let window: NotchWindow
    let hosting: NotchHostingView<NotchRootView>
    let metrics = NotchMetrics(screen: NotchMetrics.preferredScreen()!)
    private final class Box { var rect: CGRect? }
    private let box = Box()

    init(_ fixture: String, words: Bool, music: Bool, floating: Bool, timer: Bool = false, claude: Bool = true) {
        let defaults = UserDefaults(suiteName: "isle.closed.\(UUID().uuidString)")!
        defaults.set("black", forKey: "isle.panelBackground")
        settings = AppSettings(defaults: defaults)
        let f = ClaudePanelFixture.all.first { $0.name == fixture }!
        f.configure(settings)
        settings.mode = !claude ? .music : music ? .both : .claude
        if words { settings.showStatusWords = true }
        settings.expandOnAlert = false   // an alert waits in the closed island
        vm = NotchViewModel(settings: settings)
        vm.applyPreviewFixture(f)
        if music { vm.applyPreviewMedia(MediaPlaybackModel(title: "Midnight City", artist: "M83", playbackRate: 1, isPlaying: true)) }
        if timer { settings.pomodoroEnabled = true; vm.pomodoro.start() }
        let island = IslandPresentation(content: vm)
        island.metrics = metrics
        if floating { island.placement = .floating(anchor: CGPoint(x: 600, y: 500)) }
        let box = box
        window = NotchWindow(contentRect: metrics.maximumFrame)
        hosting = NotchHostingView(rootView: NotchRootView(viewModel: vm, island: island) { box.rect = $0 })
        hosting.sizingOptions = []
        window.attachContent(hosting)
        window.setFrame(NSRect(x: -20000, y: -20000, width: metrics.maximumFrame.width, height: metrics.maximumFrame.height), display: false)
        window.alphaValue = 0
        window.orderFrontRegardless()
        spin(0.45)
    }
    var drawn: CGRect { box.rect ?? .zero }

    /// Where a colour is drawn along the closed island, in points from the
    /// window's middle (the camera's): its first and last column.
    func span(_ match: (NSColor) -> Bool) -> ClosedRange<CGFloat>? {
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let k = CGFloat(rep.pixelsWide) / hosting.bounds.width
        var found: [CGFloat] = []
        for x in Int((hosting.bounds.midX - 260) * k)..<Int((hosting.bounds.midX + 260) * k) {
            for y in stride(from: 0, to: Int(38 * k), by: 2) {
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.9, match(c) {
                    found.append(CGFloat(x) / k - hosting.bounds.midX); break
                }
            }
        }
        guard let a = found.first, let b = found.last else { return nil }
        return a...b
    }
    /// The timer's clock.
    var lavender: ClosedRange<CGFloat>? { span { $0.blueComponent > 0.7 && $0.redComponent < 0.85 && $0.greenComponent > 0.4 } }
    /// The approval marker's amber, and the stand-in cover's and the bars' purple.
    var amber: ClosedRange<CGFloat>? { span { $0.redComponent > 0.75 && $0.greenComponent > 0.4 && $0.blueComponent < 0.35 } }
    var purple: ClosedRange<CGFloat>? { span { $0.blueComponent > 0.6 && $0.redComponent > 0.3 && $0.greenComponent < 0.35 } }

    func shoot(_ name: String) {
        guard CommandLine.arguments.count > 1, let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let h = hosting.bounds.height, c = CGRect(x: hosting.bounds.midX - 190, y: 0, width: 380, height: 60)
        let out = NSImage(size: c.size, flipped: false) { all in
            NSColor(white: 0.6, alpha: 1).setFill(); all.fill()
            let img = NSImage(size: self.hosting.bounds.size); img.addRepresentation(rep)
            img.draw(in: all, from: CGRect(x: c.minX, y: h - c.maxY, width: c.width, height: c.height), operation: .sourceOver, fraction: 1)
            return true
        }
        guard let tiff = out.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png"))
        window.orderOut(nil)
    }
}

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let states = ["working_thinking", "working_tool", "approval_short", "question_2", "waiting", "done", "failed", "limit_5h", "compacting"]
        check(!AppSettings(defaults: UserDefaults(suiteName: "isle.closed.\(UUID().uuidString)")!).showStatusWords, "a fresh install: the icon alone")
        for floating in [false, true] {
            for music in [false, true] {
                print("\(floating ? "off the notch" : "on the notch"), \(music ? "with music" : "Claude alone")")
                var widths = Set<CGFloat>()
                for state in states {
                    let icon = Closed(state, words: false, music: music, floating: floating)
                    let word = Closed(state, words: true, music: music, floating: floating)
                    check(icon.vm.collapsedStatusText.isEmpty && !icon.vm.collapsedStatusWord.isEmpty && !word.vm.collapsedStatusText.isEmpty,
                          "\(state): no word on it, still one to say aloud")
                    check(icon.drawn.width > 0 && icon.drawn.width < word.drawn.width, "\(state): narrower without",
                          "\(icon.drawn.width) \(word.drawn.width)")
                    widths.insert(icon.drawn.width)
                    if !floating && !music {
                        let sides = icon.vm.collapsedSideWidths
                        check(sides.leading == sides.trailing, "\(state): even about the camera")
                    }
                    let kind = "\(floating ? "float" : "notch")-\(music ? "music" : "alone")-\(state)"
                    icon.shoot(kind + "-icon"); word.shoot(kind + "-word")
                    word.settings.showStatusWords = false; spin(0.05)
                    check(word.vm.collapsedStatusText.isEmpty, "\(state): switched off, it goes at once")
                }
                check(widths.count == 1, "one width whatever Claude is doing", "\(widths.sorted())")
            }
        }
        print("The music, then Claude at the end")
        for floating in [false, true] {
            for (words, timer) in [(false, false), (true, false), (false, true)] {
                let with = Closed("approval_short", words: words, music: true, floating: floating, timer: timer)
                let name = "\(floating ? "off" : "on") the notch\(words ? ", with the word" : "")\(timer ? ", with the timer" : "")"
                let icon = with.amber, music = with.purple
                if let icon, let music {
                    check(music.upperBound < icon.lowerBound || words, "\(name): the music, then the icon", "\(icon) \(music)")
                    check(icon.lowerBound > 0 && music.lowerBound < 0, "\(name): Claude right, the cover left", "\(icon) \(music)")
                } else { check(false, "\(name): both are drawn", "\(String(describing: icon)) \(String(describing: music))") }
                if timer { check(with.vm.hasPomodoroActivity, "\(name): it is running") }
                with.shoot("order-\(floating ? "float" : "notch")\(words ? "-word" : "")\(timer ? "-timer" : "")")
                if !floating, !timer, !words, let music {
                    let alone = Closed("approval_short", words: false, music: true, floating: false, claude: false)
                    check(!alone.vm.hasClaudeActivity && alone.vm.collapsedSideWidths.leading == with.vm.collapsedSideWidths.leading, "Claude doesn't change the cover's side")
                    check(alone.purple.map { abs($0.lowerBound - music.lowerBound) < 1 } ?? false, "or move the cover", "\(String(describing: alone.purple)) \(music)")
                    alone.shoot("order-notch-musiconly")
                    let solo = Closed("approval_short", words: false, music: false, floating: false)
                    check((solo.amber?.lowerBound ?? -1) > 0, "by itself Claude is on the right too", "\(String(describing: solo.amber))")
                    let clock = Closed("approval_short", words: false, music: false, floating: false, timer: true)
                    check((clock.amber?.lowerBound ?? -1) > 0 && (clock.lavender?.lowerBound ?? 1) < 0, "with the timer across from it", "\(String(describing: clock.lavender))")
                    clock.shoot("order-notch-timeronly")
                }
            }
        }
        print("\(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
