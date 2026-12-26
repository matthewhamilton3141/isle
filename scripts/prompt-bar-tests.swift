//
//  prompt-bar-tests.swift
//
//  Starting a Claude session from the island (`PromptStart`, `PromptModel`,
//  `PromptFace`): the folders offered, the command and what it says, run for
//  real in each shell against a stub `claude`; then the page itself in the
//  shipping window, typed into with real key events. Nothing is started and
//  nothing is shown. With a folder as its argument it also writes a PNG of
//  each state there. Run with scripts/test-prompt-bar.sh.
//
//  The prompt that checks the quoting would, if it ever got out of its
//  quotes, make an empty file in the scratch folder and nothing else. Keep
//  it harmless: it goes through real shells.
//

import AppKit
import SwiftUI

@MainActor var passes = 0
@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
    if ok { passes += 1; print("  ok    \(name)") } else { failures += 1; print("  FAIL  \(name)  \(detail())") }
}
@MainActor func spin(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

@MainActor func folders() {
    print("the folders")
    let json = """
    {"projects": {
      "/Users/me/code/old": {"hasTrustDialogAccepted": true, "lastStartTime": 100},
      "/Users/me/code/new": {"hasTrustDialogAccepted": true, "lastStartTime": 300},
      "/Users/me/untrusted": {"hasTrustDialogAccepted": false, "lastStartTime": 900},
      "/Users/me/unsaid": {"lastStartTime": 900},
      "/Users/me/gone": {"hasTrustDialogAccepted": true, "lastStartTime": 900},
      "/private/tmp/x": {"hasTrustDialogAccepted": true, "lastStartTime": 900},
      "/Users/me/never": {"hasTrustDialogAccepted": true},
      "/Users/me/two\\nlines": {"hasTrustDialogAccepted": true, "lastStartTime": 900}
    }}
    """
    let found = PromptProjects.parse(Data(json.utf8), home: "/Users/me") { !$0.contains("gone") }
    check(found.map(\.path) == ["/Users/me/code/new", "/Users/me/code/old", "/Users/me/never"],
          "trusted ones that are there, the last used first", "\(found.map(\.path))")
    check(found.map(\.parent) == ["~/code", "~/code", "~"], "and where each is", "\(found.map(\.parent))")
    check(PromptProjects.parse(Data("nonsense".utf8)) { _ in true }.isEmpty, "a file that can't be read: none")
}

@MainActor func command() {
    print("the command")
    let fm = FileManager.default
    let scratch = fm.temporaryDirectory.appendingPathComponent("isle-prompt-test-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: scratch) }
    let bin = scratch.appendingPathComponent("bin"), work = scratch.appendingPathComponent("it's \"a\" $HOME folder")
    for d in [bin, work] { try! fm.createDirectory(at: d, withIntermediateDirectories: true) }
    let stub = bin.appendingPathComponent("claude")
    func claude(_ body: String) {
        try! ("#!/bin/bash\n" + body).write(to: stub, atomically: true, encoding: .utf8)
        try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)
    }
    // A scratch home, so no startup file of the user's runs, and a PATH
    // with only the stub's claude on it.
    setenv("HOME", scratch.path, 1); setenv("ZDOTDIR", scratch.path, 1); setenv("XDG_CONFIG_HOME", scratch.path, 1)
    setenv("PATH", "\(bin.path):/usr/bin:/bin", 1); setenv("CLAUDECODE", "1", 1)
    let args = scratch.appendingPathComponent("args"), escaped = scratch.appendingPathComponent("escaped")
    claude("printf '%s\\0' \"$PWD\" \"CC=${CLAUDECODE-}\" \"$@\" > '\(args.path)'\n"
           + "echo 'Starting background service…' >&2\necho 'backgrounded · 26df65ee'\n"
           + "echo '  claude attach 26df65ee    open in this terminal'\n")
    let mark = "touch \(escaped.path)"
    let prompt = "--fix it's \"broken\" `\(mark)` $(\(mark)) $HOME !! \\n \\\nsecond line; \(mark) & é 🎧 '; \(mark); 'end\\"
    let shells = ["/bin/zsh", "/bin/bash", "/bin/sh", "/opt/homebrew/bin/fish", "/usr/local/bin/fish"].filter { fm.isExecutableFile(atPath: $0) }
    for shell in shells {
        try? fm.removeItem(at: args)
        let got = PromptStarter.run(PromptStarter.command(prompt: prompt, folder: work.path, mode: .ask), shell: shell, timeout: 20)
        let said = (try? Data(contentsOf: args)).map { String(decoding: $0, as: UTF8.self).components(separatedBy: "\0") } ?? []
        let ran = said.first.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
        check(got == .started(id: "26df65ee"), "\(shell): started, and its id", "\(got)")
        check(ran == work.resolvingSymlinksInPath().path && Array(said.dropFirst(2).dropLast()) == ["--bg", "--permission-mode", "default", "--", prompt],
              "\(shell): in that folder, the prompt to the letter", "\(said)")
        check(!fm.fileExists(atPath: escaped.path), "\(shell): and nothing in it ran")
        check(said.dropFirst().first == "CC=", "\(shell): not as part of another session", "\(said.dropFirst().first ?? "")")
    }
    claude("sleep 6 & \necho 'backgrounded · 26df65ee'\n")
    var t = Date()
    check(PromptStarter.run("claude", shell: "/bin/zsh", timeout: 20) == .started(id: "26df65ee") && Date().timeIntervalSince(t) < 4,
          "a service left running behind it doesn't hold it up", "\(Date().timeIntervalSince(t))s")
    claude("echo $'\\e[31mWorkspace not trusted. Run claude there first.\\e[0m' >&2; exit 1\n")
    let refused = PromptStarter.run("claude", shell: "/bin/bash", timeout: 20)
    check(refused == .failed("Workspace not trusted. Run claude there first."), "a refusal is said in its own words", "\(refused)")
    try! "echo from-a-startup-file >&2".write(to: scratch.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
    try! "echo bye >&2".write(to: scratch.appendingPathComponent(".zlogout"), atomically: true, encoding: .utf8)
    let chatty = PromptStarter.run("claude", shell: "/bin/zsh", timeout: 20)
    check(chatty == refused, "and not in the shell's, whatever its startup files print", "\(chatty)")
    for f in [".zshrc", ".zlogout"] { try? fm.removeItem(at: scratch.appendingPathComponent(f)) }
    claude("sleep 5\n")
    t = Date()
    let late = PromptStarter.run("claude", shell: "/bin/zsh", timeout: 1)
    if case .failed(let why) = late {
        check(why.contains("No answer") && Date().timeIntervalSince(t) < 4, "no answer: given up on, and said")
    } else {
        check(false, "no answer: given up on, and said", "\(late)")
    }
    try! fm.removeItem(at: stub)
    let missing = PromptStarter.run("claude", shell: "/bin/zsh", timeout: 20)
    check(missing == .failed("Isle couldn’t find the claude command"), "no claude: said", "\(missing)")
    check(PromptStarter.shell("/usr/local/bin/nu") == "/bin/zsh" && PromptStarter.shell("/bin/bash") == "/bin/bash" && PromptStarter.shell(nil) == "/bin/zsh",
          "a shell it can't be sure of: zsh")
    check(PromptStarter.command(prompt: "x", folder: "/a", mode: .auto).contains("--permission-mode auto "), "auto says so")
    var gone: PromptStarter.Outcome?
    Task { gone = await PromptStarter.start(prompt: "x", project: PromptProject(path: scratch.path + "/gone"), mode: .ask) }
    spin(0.5)
    check(gone == .failed("gone isn’t there any more"), "a folder gone since: said, and nothing run", "\(String(describing: gone))")
}

@MainActor final class Island {
    let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.prompt.\(UUID().uuidString)")!)
    let vm: NotchViewModel
    let presentation: IslandPresentation
    let window: NotchWindow
    let hosting: NotchHostingView<NotchRootView>
    private final class Box { var rect: CGRect? }
    private let box = Box()

    init(_ fixture: String) {
        let f = ClaudePanelFixture.all.first { $0.name == fixture }!
        f.configure(settings)
        vm = NotchViewModel(settings: settings)
        vm.applyPreviewFixture(f)
        presentation = IslandPresentation(content: vm)
        let metrics = NotchMetrics(screen: NotchMetrics.preferredScreen()!)
        presentation.metrics = metrics
        let box = box
        window = NotchWindow(contentRect: metrics.maximumFrame)
        hosting = NotchHostingView(rootView: NotchRootView(viewModel: vm, island: presentation) { box.rect = $0 })
        hosting.sizingOptions = []
        window.attachContent(hosting)
        window.setFrame(NSRect(x: -20000, y: -20000, width: metrics.maximumFrame.width, height: metrics.maximumFrame.height), display: false)
        window.alphaValue = 0
        window.allowsKey = true
        window.watchClicksOutsideComposeFields(vm)
        // As compose-freeze-tests: key to AppKit, never to the window server.
        window.styleMask.remove(.nonactivatingPanel)
        window.orderFrontRegardless()
        window.makeKey()
        presentation.setHovering(true)
        spin(1.0)
    }
    var drawn: CGRect { box.rect ?? .zero }
    func key(_ code: UInt16, _ chars: String, _ flags: NSEvent.ModifierFlags = []) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            window.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!)
        }
        spin(0.05)
    }
    func click(_ x: CGFloat, _ y: CGFloat) {
        let p = NSPoint(x: drawn.minX + x, y: hosting.bounds.height - drawn.minY - y)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            spin(0.03)
        }
        spin(0.4)
    }
    func shoot(_ name: String) {
        guard CommandLine.arguments.count > 1, let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        let c = drawn.insetBy(dx: -10, dy: -10), h = hosting.bounds.height
        let out = NSImage(size: c.size, flipped: false) { all in
            NSColor(white: 0.55, alpha: 1).setFill(); all.fill()
            let img = NSImage(size: self.hosting.bounds.size); img.addRepresentation(rep)
            img.draw(in: all, from: CGRect(x: c.minX, y: h - c.maxY, width: c.width, height: c.height), operation: .sourceOver, fraction: 1)
            return true
        }
        guard let tiff = out.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png"))
    }
}

@MainActor func page() {
    let projects = ["code/isle", "code/coop", "Documents/portfolio/one-pager", "Documents/warp-on-metal", "Documents/spike", "Documents/a-folder-with-quite-a-long-name-for-a-chip"]
        .map { PromptProject(path: "/Users/me/" + $0, home: "/Users/me") }

    print("the page")
    let i = Island("rd_done"), vm = i.vm, m = vm.promptModel
    i.shoot("0-done-with-plus")
    m.load = { projects }
    m.checkHook = { true }
    var asked: [(String, PromptProject, PromptMode)] = []
    var answer = PromptStarter.Outcome.started(id: "26df65ee")
    var hold = false
    m.start = { text, project, mode in
        asked.append((text, project, mode))
        while hold { try? await Task.sleep(for: .milliseconds(20)) }
        return answer
    }
    check(vm.canPrompt && !vm.promptShown, "with Claude on the island it can be opened, and isn't")
    vm.openPrompt(); spin(0.9)
    check(vm.composing == .prompt && vm.promptShown && vm.expandedPlace == .face(.claude), "opened, on the Claude face, with the keyboard")
    check(m.project == projects[0], "in the folder last used")
    check(vm.claudeFaceFrozen, "what other sessions do waits for it")
    i.shoot("1-empty")
    for (c, k) in [("h", 4), ("i", 34)] as [(String, UInt16)] { i.key(k, c) }
    check(m.draft == "hi", "typing goes in the field", m.draft)
    i.key(48, "\t")
    check(m.project == projects[1] && vm.composing == .prompt, "Tab: the next folder")
    i.key(48, "\t", .shift)
    check(m.mode == .auto && i.settings.promptMode == .auto && vm.composing == .prompt, "Shift-Tab: auto, and kept")
    i.key(48, "\t", .shift)
    check(m.mode == .ask, "and back to asking first")
    i.key(4, "h")
    check(m.draft == "hih", "the field has the keyboard all the while", m.draft)
    m.draft = "Add a test for the request watcher's rename path"
    spin(0.3); i.shoot("2-written")

    m.picking = true; spin(0.5)
    i.shoot("3-folders")
    check(vm.composing == .prompt, "the folders open without closing the field")
    m.choose(projects[2]); spin(0.4)
    i.key(4, "h")
    check(m.project == projects[2] && !m.picking && m.draft.hasSuffix("h") && m.draft.count == 49, "one chosen, and typing goes on", m.draft)

    m.draft = "Line one of it\nline two\nline three\nline four"; spin(0.7)
    i.shoot("4-four-lines")
    m.picking = true; spin(0.6); i.shoot("5-four-lines-folders"); m.picking = false; spin(0.4)

    i.key(53, "\u{1B}"); spin(0.6)
    check(vm.composing == nil && !vm.promptShown && m.draft.hasPrefix("Line one"), "Esc closes it and keeps the text")
    vm.openPrompt(); spin(0.7)
    check(m.draft.hasPrefix("Line one") && m.project == projects[2], "opened again: the text and its folder")

    print("starting")
    m.draft = "  Do the thing  "; spin(0.2); hold = true
    i.key(36, "\r"); spin(0.6)
    check(asked.count == 1 && asked[0].0 == "Do the thing" && asked[0].1 == projects[2] && asked[0].2 == .ask, "Return starts it, once, as shown", "\(asked)")
    check(vm.composing == nil && vm.promptShown && m.isStarting, "the keyboard is given back while it starts")
    i.shoot("6-starting")
    vm.openPrompt(); spin(0.1)
    check(asked.count == 1 && vm.composing == nil, "a second can't be begun on top of it")
    hold = false; spin(0.8)
    check(!vm.promptShown && m.draft.isEmpty && vm.shortcutNotice != nil, "started: said, and the page and the text go")
    i.shoot("7-started")

    print("not starting")
    vm.openPrompt(); spin(0.6)
    check(m.project == projects[0], "a new prompt: the folder last used again")
    m.draft = "   "; i.key(36, "\r"); spin(0.2)
    check(asked.count == 1 && vm.composing == .prompt, "nothing written: nothing started")
    m.draft = "Try this"; answer = .failed("Workspace not trusted. Run claude there first."); spin(0.3); i.key(36, "\r"); spin(0.9)
    check(vm.promptShown && vm.composing == nil && m.draft == "Try this", "refused: the page stays, with the text")
    i.shoot("8-failed")
    vm.openPrompt(); spin(0.6)
    check(vm.composing == .prompt && m.phase == .idle, "and it can be tried again")
    vm.closePrompt(); spin(0.5)
    check(!vm.promptShown, "the chevron: back to the face")
    vm.openPrompt(); spin(0.6)
    i.click(130, i.drawn.height - 40)
    check(vm.composing == .prompt, "a click on the page keeps it")
    vm.closePrompt(); spin(0.3)

    print("with nothing running, and with something to answer")
    let none = Island("disconnected")
    none.shoot("9-no-session")
    none.vm.promptModel.checkHook = { true }
    Task { await none.vm.promptModel.refreshHook() }
    spin(0.4); none.shoot("9b-no-session-hooked")
    none.vm.promptModel.load = { [] }
    none.vm.openPrompt(); spin(0.8)
    none.shoot("10-no-folders")
    none.vm.promptModel.draft = "x"; none.key(36, "\r"); spin(0.2)
    check(none.vm.composing == .prompt && !none.vm.promptModel.isStarting, "no folder: nothing to start it in")
    none.vm.promptModel.load = { projects }; none.vm.promptModel.checkHook = { false }
    none.vm.closePrompt(); spin(0.3); none.vm.openPrompt(); spin(0.7)
    none.key(36, "\r"); spin(0.2)
    check(none.vm.composing == .prompt && !none.vm.promptModel.isStarting, "no hook: not started where Isle couldn't see it")
    none.shoot("10b-no-hook")
    let ask = Island("approval_short")
    ask.vm.promptModel.checkHook = { true }
    ask.vm.promptModel.load = { projects }
    ask.vm.openPrompt(); spin(0.8)
    check(ask.vm.promptShown && !ask.vm.showsPendingRequestFace, "over an approval, the approval's keys don't act on it unseen")
    ask.shoot("11-over-approval")
    ask.vm.closePrompt(); spin(0.6)
    check(!ask.vm.promptShown && ask.vm.pendingRequest != nil, "closed: the approval is there")
}

/// The session it started, once Claude Code's own records have it.
@MainActor func shown() {
    print("the session it started")
    let settings = AppSettings(defaults: UserDefaults(suiteName: "isle.prompt.\(UUID().uuidString)")!)
    settings.mode = .claude
    let vm = NotchViewModel(settings: settings), m = vm.promptModel
    let new = "26df65ee-7e3a-4287-9441-e590c704a777", busy = "11111111-7e3a-4287-9441-e590c704a777"
    func status(_ id: String, _ state: ClaudeCodeState, ago: Double) -> ClaudeStatus {
        ClaudeStatus(state: state, project: "isle", sessionId: id, updatedAt: Date(timeIntervalSinceNow: -ago))
    }
    func session(_ id: String) -> ClaudeSession {
        ClaudeSession(pid: getpid(), sessionId: id, cwd: "/Users/me/code/isle", name: nil, kind: "interactive", status: .busy,
                      waitingFor: nil, statusUpdatedAt: nil, startedAt: nil, cliVersion: "2.1.358", jobId: nil)
    }
    m.preview(draft: "Go", projects: [PromptProject(path: "/Users/me/code/isle")])
    m.start = { _, _, _ in .started(id: "26df65ee") }
    vm.applyTestReading(statuses: [status(busy, .working, ago: 1)], sessions: [session(busy)])
    check(vm.claudeSessionId == busy, "another session has the island")
    vm.openPrompt(); spin(0.2); vm.sendCompose(); spin(0.3)
    check(vm.claudeSessionId == busy, "started, and not known of yet: nothing is claimed")
    vm.applyTestReading(statuses: [status(busy, .working, ago: 0), status(new, .working, ago: 0)], sessions: [session(busy), session(new)])
    spin(0.2)
    check(vm.claudeSessionId == new && vm.pinnedSessionId == new, "known: it takes the island, though the other is working too", vm.claudeSessionId ?? "nil")
    vm.applyTestReading(statuses: [status(busy, .needsApproval, ago: 0), status(new, .working, ago: 0)], sessions: [session(busy), session(new)])
    spin(0.2)
    check(vm.claudeSessionId == busy, "and gives it up to one that needs you")
}

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        folders()
        page()
        shown()
        command()   // last: it changes this process's HOME and PATH
        print("\(passes) passed, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
