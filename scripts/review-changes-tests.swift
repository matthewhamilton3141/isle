//
//  review-changes-tests.swift
//
//  The files a turn changed: read from what the helper wrote (the folder in
//  the first argument, from scripts/test-review-changes.sh), what each row
//  says, how a file is opened (never run), and the way there and back on the
//  real island, unseen, with real clicks. A second argument is a folder for
//  a PNG of each page.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor var passes = 0
@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if ok { passes += 1; print("  ok    \(name)") } else { failures += 1; print("  FAIL  \(name)  \(detail())") }
}
@MainActor func spin(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let isle = URL(fileURLWithPath: CommandLine.arguments[1]), sessions = isle.appendingPathComponent("sessions")
        let pictures = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil

        print("what the helper wrote")
        let files = ClaudeChanges.read(sessionId: "s1", sessions: sessions)
        check(files.map(\.name) == ["a.txt", "b.txt", "é \"q\".md", "nb.ipynb"], "each file once, in the order first touched", "\(files.map(\.name))")
        check(files.map(\.summary) == ["2 edits", "new · +2", "+2 −2", nil], "said by its edits, or its one edit's lines", "\(files.map(\.summary))")
        check(files.first?.folder == "isle/work", "with the two folders it's in", files.first?.folder ?? "nil")
        check(ClaudeChanges.read(sessionId: "nobody", sessions: sessions).isEmpty && ClaudeChanges.read(sessionId: "../sessions/s1", sessions: sessions).isEmpty, "another session: none")
        let torn = Data(#"{"path":"/a","add":1,"del":0,"new":false}"#.utf8) + Data("\n{\"path\":\"/b\",\"ad".utf8)
        check(ClaudeChanges.parse(torn).map(\.path) == ["/a"], "a half-written line is passed over")
        check(ClaudeChange(path: "/a", added: 0, removed: 0).summary == nil, "nothing added or removed: nothing said")

        print("the record")
        var seen: [ClaudeStatus] = []
        let watcher = ClaudeStatusWatcher(directoryURL: sessions)
        watcher.onStatuses = { seen = $0 }
        watcher.start(); spin(0.5); watcher.stop()
        check(seen.first { $0.sessionId == "s1" }?.changes == files, "a finished turn carries its files")
        check(seen.first { $0.sessionId == "busy" }.map { $0.state == .working && $0.changes.isEmpty } == true, "one still running doesn't yet")

        print("opening")
        func how(_ ext: String, x: Bool = false) -> ClaudeChanges.Opening { ClaudeChanges.opening(type: UTType(filenameExtension: ext), isExecutable: x) }
        check(["swift", "md", "txt", "json", "css"].allSatisfy { how($0) == .itsApp }, "text and code: in its own app")
        check(["sh", "py", "command", "rb", "pl"].allSatisfy { how($0) == .textEditor }, "a script: as text, never run", "\(["sh", "py", "command", "rb", "pl"].map { how($0) })")
        check(how("txt", x: true) == .textEditor && ClaudeChanges.opening(type: nil, isExecutable: true) != .itsApp, "anything marked executable: the same")
        check(["app", "dylib", "png", "pdf", "zip", "scpt", "workflow", "terminal", "webloc", "inetloc"].allSatisfy { how($0) != .itsApp }, "anything else: not opened",
              "\(["app", "dylib", "png", "pdf", "zip", "scpt", "workflow", "terminal", "webloc", "inetloc"].filter { how($0) == .itsApp })")

        print("on the island")
        let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.reviewchanges")!)
        settings.mode = .both; settings.panelBackground = .black
        let vm = NotchViewModel(settings: settings)
        let controller = NotchWindowController(viewModel: vm, settings: settings)
        controller.showUnseen()
        guard let main = controller.unseenIsland(.main) else { print("no island: skipped"); exit(failures == 0 ? 0 : 1) }
        let window = main.window
        window.styleMask.remove(.nonactivatingPanel)
        var pointer = CGPoint(x: 5, y: 5), down = false
        controller.pointerLocation = { pointer }
        main.carry.pointer = { .init(location: pointer, buttonDown: down) }
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: pointer), modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                               eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
        }
        func move(_ point: CGPoint) { pointer = point; controller.unseenPointerMoved(event(.mouseMoved)) }
        func click(_ point: CGPoint) {
            move(point); down = true; window.sendEvent(event(.leftMouseDown)); down = false; window.sendEvent(event(.leftMouseUp))
            spin(0.03)
        }
        var drawn: CGRect { controller.unseenIsland(.main)!.drawn! }
        /// Clicks its way over part of the panel until `done`.
        func hunt(x: ClosedRange<CGFloat>, y: ClosedRange<CGFloat>, step: CGFloat = 14, until done: () -> Bool) -> Bool {
            for dy in stride(from: y.lowerBound, through: y.upperBound, by: 7) {
                for dx in stride(from: x.lowerBound, through: x.upperBound, by: step) {
                    click(CGPoint(x: drawn.minX + dx, y: drawn.maxY - dy)); if done() { return true }
                }
            }
            return false
        }
        func shoot(_ name: String) {
            guard let pictures, let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            let d = window.convertFromScreen(drawn), s = CGFloat(rep.pixelsWide) / view.bounds.width
            let crop = CGRect(x: d.minX * s, y: (view.bounds.height - d.maxY) * s, width: d.width * s, height: d.height * s)
            if let image = rep.cgImage?.cropping(to: crop) {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
                    .write(to: URL(fileURLWithPath: pictures).appendingPathComponent("\(name).png"))
            }
        }
        func show(_ name: String) { vm.applyPreviewFixture(ClaudePanelFixture.all.first { $0.name == name }!); spin(0.35) }

        show("rv_done")
        let closed = drawn
        move(CGPoint(x: closed.midX, y: closed.minY - 200)); spin(0.05); move(CGPoint(x: closed.midX, y: closed.maxY - 8)); spin(0.8)
        for name in ClaudePanelFixture.changedFiles.map(\.name) { show(name); shoot(name) }
        show("rv_done")
        var opened: [String] = []
        vm.openChange = { if opened.last != $0.name { opened.append($0.name) } }
        check(!vm.changesShown && vm.reviewableChanges.count == 3, "Done: the face, with three files to see")
        check(hunt(x: 60...330, y: 66...100) { vm.changesShown }, "a click on “3 files changed” shows them")
        spin(0.35)
        check(hunt(x: 40...60, y: 40...110) { opened.count == 3 }, "a click on each opens it", "\(opened)")
        check(opened == ClaudePanelFixture.threeChanges.map(\.name), "that one", "\(opened)")
        check(hunt(x: 24...70, y: 10...24) { !vm.changesShown }, "and the way back is up in the corner")

        vm.showChanges(); spin(0.3)
        check(vm.changesShown, "open again")
        vm.showSessionList()
        check(!vm.changesShown && vm.sessionListShown, "the session list takes over from it")
        vm.closeSessionList()
        check(!vm.changesShown, "and doesn't go back to it")
        vm.showChanges(); spin(0.1)
        var asked = ClaudePanelFixture.all.first { $0.name == "approval_short" }!
        asked.changes = ClaudePanelFixture.threeChanges; asked.changesShown = true
        vm.applyPreviewFixture(asked); spin(0.1)
        check(!vm.changesShown && vm.reviewableChanges.isEmpty, "an approval comes before it")
        show("rv_list")
        check(vm.changesShown, "shown")
        move(CGPoint(x: closed.midX, y: 100)); spin(1)
        check(!vm.changesShown, "put away when the panel closes")

        print("\(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
