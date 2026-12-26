//
//  PromptStart.swift
//
//  Starting a Claude session from the island: which folders can be offered,
//  the command that does it, and what came of it.
//
//  The session is a background one (`claude --bg`): it needs no terminal,
//  Claude Code hosts it, and its approvals, questions and Done reach the
//  island through the same hooks as any other's. `claude attach` opens it in
//  a terminal, which is what the face's Attach does.
//
//  Only folders Claude Code already trusts are offered. Trust is the user's
//  to give, in Claude Code's own dialog, and Isle never gives it for them.
//
//  The command runs in the user's own login shell, interactive, because
//  that's where their PATH is: an app opened from the Dock has none, and a
//  session started without it couldn't find their tools either.
//

import Darwin
import Foundation

// MARK: - Where

/// A folder a session can be started in.
struct PromptProject: Equatable, Identifiable {
    var path: String
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    /// The folder it's in, for telling two of one name apart.
    var parent: String

    init(path: String, home: String = NSHomeDirectory()) {
        self.path = path
        let above = (path as NSString).deletingLastPathComponent
        parent = above == home ? "~" : above.hasPrefix(home + "/") ? "~" + above.dropFirst(home.count) : above
    }
}

enum PromptProjects {
    /// The trusted folders in Claude Code's own record (`~/.claude.json`),
    /// the one it last ran in first. Without the ones that are gone, and
    /// without temporary folders, which nobody means to come back to.
    static func parse(_ data: Data, home: String = NSHomeDirectory(), exists: (String) -> Bool) -> [PromptProject] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let projects = root["projects"] as? [String: Any] else { return [] }
        let offered = projects.compactMap { path, value -> (path: String, last: Double)? in
            guard let entry = value as? [String: Any], entry["hasTrustDialogAccepted"] as? Bool == true,
                  path.hasPrefix("/"), path != "/", !isTemporary(path),
                  ClaudeLauncher.canStart(in: URL(fileURLWithPath: path)), exists(path) else { return nil }
            return (path, (entry["lastStartTime"] as? NSNumber)?.doubleValue ?? 0)
        }
        return offered
            .sorted { $0.last != $1.last ? $0.last > $1.last : $0.path < $1.path }
            .map { PromptProject(path: $0.path, home: home) }
    }

    static func isTemporary(_ path: String) -> Bool {
        ["/tmp", "/private/tmp", "/var", "/private/var"].contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// Read afresh each time the prompt opens; nothing is watched.
    static func load() async -> [PromptProject] {
        await Task.detached(priority: .userInitiated) {
            let file = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude.json")
            guard let data = try? Data(contentsOf: file) else { return [] }
            return parse(data) { path in
                var isFolder: ObjCBool = false
                return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
            }
        }.value
    }
}

// MARK: - How

/// What the session may do without asking.
enum PromptMode: String, CaseIterable {
    /// Its permission prompts come to the island, as any session's do.
    case ask
    /// Claude Code's auto mode: it judges each call itself.
    case auto

    var title: String {
        switch self {
        case .ask: return "Asks first"
        case .auto: return "Auto"
        }
    }

    var symbolName: String {
        switch self {
        case .ask: return "hand.raised.fill"
        case .auto: return "bolt.fill"
        }
    }

    /// Always said, never left to the user's default: a session started
    /// from "Asks first" must ask whatever their settings make the default.
    var flag: String {
        switch self {
        case .ask: return "default"
        case .auto: return "auto"
        }
    }

    var other: PromptMode { self == .ask ? .auto : .ask }
}

// MARK: - Starting it

enum PromptStarter {
    enum Outcome: Equatable {
        /// Claude Code took it. The id is the one `claude attach` takes, the
        /// start of the session's own; nil if it printed none.
        case started(id: String?)
        case failed(String)
    }

    /// How long the CLI has to answer. It took under a second when measured,
    /// and a few when it had its background service to start.
    static let timeout: TimeInterval = 30

    /// The shell line. The prompt is one quoted word in any of the shells
    /// (`ClaudeLauncher.shellQuoted`), after `--` so one that starts with a
    /// dash isn't read as a flag.
    static func command(prompt: String, folder: String, mode: PromptMode) -> String {
        let text = prompt.replacingOccurrences(of: "\0", with: "")
        return "cd -- \(ClaudeLauncher.shellQuoted(folder)) && "
            + "claude --bg --permission-mode \(mode.flag) -- \(ClaudeLauncher.shellQuoted(text))"
    }

    /// The user's login shell, if it's one the line above is good in.
    static func shell(_ login: String?) -> String {
        guard let login, ["zsh", "bash", "sh", "fish"].contains((login as NSString).lastPathComponent) else { return "/bin/zsh" }
        return login
    }

    /// From what the CLI said; `shell` is what the shell itself did, for
    /// when it never got to the CLI.
    static func outcome(status: Int32, output: String, errors: String, shell: String = "") -> Outcome {
        let out = plain(output), err = plain(errors)
        guard status == 0 else {
            if status == 127 { return .failed("Isle couldn’t find the claude command") }
            let said = lines(err).last ?? lines(out).last ?? lines(plain(shell)).last ?? ""
            return .failed(said.isEmpty ? "Claude didn’t start (exit \(status))" : said)
        }
        let id = out.range(of: #"backgrounded\W+[0-9a-f]{8}\b"#, options: .regularExpression)
            .map { String(out[$0].suffix(8)) }
        return .started(id: id)
    }

    private static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Without the colours and cursor moves a terminal would take.
    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
    }

    static func start(prompt: String, project: PromptProject, mode: PromptMode) async -> Outcome {
        await Task.detached(priority: .userInitiated) {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: project.path, isDirectory: &isFolder), isFolder.boolValue else {
                return .failed("\(project.name) isn’t there any more")
            }
            return run(command(prompt: prompt, folder: project.path, mode: mode),
                shell: shell(getpwuid(getuid()).flatMap { $0.pointee.pw_shell }.map { String(cString: $0) }),
                timeout: timeout)
        }.value
    }

    /// Runs the line and reads what it said. Into files rather than pipes:
    /// the background service the CLI may start inherits its output, and a
    /// pipe would then never end. The CLI's own output apart from the
    /// shell's, which can have things to say before it (a startup file) and
    /// after (macOS's bash saving its session).
    static func run(_ line: String, shell: String, timeout: TimeInterval) -> Outcome {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("isle-prompt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let out = folder.appendingPathComponent("out"), err = folder.appendingPathComponent("err")
        let shellSaid = folder.appendingPathComponent("shell")
        let process = Process()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            for file in [out, err, shellSaid] { FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
            process.standardOutput = FileHandle.nullDevice
            process.standardError = try FileHandle(forWritingTo: shellSaid)
        } catch {
            return .failed("Claude didn’t start")
        }
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-l", "-i", "-c", line
            + " > \(ClaudeLauncher.shellQuoted(out.path)) 2> \(ClaudeLauncher.shellQuoted(err.path))"]
        process.standardInput = FileHandle.nullDevice
        // Nothing of a Claude session Isle might itself have been opened from.
        process.environment = ProcessInfo.processInfo.environment.filter {
            $0.key != "CLAUDECODE" && !$0.key.hasPrefix("CLAUDE_CODE_") && !$0.key.hasPrefix("TERM_")
        }
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do {
            try process.run()
        } catch {
            return .failed("Claude didn’t start")
        }
        guard ended.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            // It may have got as far as starting one: said, not guessed at.
            return .failed("No answer from claude in \(Int(timeout)) seconds. Check your sessions before trying again")
        }
        func read(_ file: URL) -> String { (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        return outcome(status: process.terminationStatus, output: read(out), errors: read(err), shell: read(shellSaid))
    }
}
