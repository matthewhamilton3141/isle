//
//  ClaudeChanges.swift
//
//  What Claude changed in its last turn, for the Done face: the files, from
//  the lines `isle-cli` adds to ~/.isle/changed/<session>.jsonl as each edit
//  finishes (helper v21).
//
//  Only what Claude Code's own edit tools changed. A file a command changed
//  (`sed -i`, a formatter, `git checkout`) goes by no hook that names it, so
//  the face never says "all", and its tooltip says which these are.
//
//  Line counts are the edit's own patch. A file edited more than once says
//  how many times instead: the same line rewritten twice would add up to two
//  lines added, which no diff would show.
//
//  Clicking a file opens it, never runs it (`opening`): the app a script
//  opens in by default may be the one that runs it.
//
//  Pure but for `open`, and tested with the helper (scripts/test-review-changes.sh).
//

import AppKit
import UniformTypeIdentifiers

struct ClaudeChange: Equatable, Identifiable {
    var path: String
    var edits = 1
    /// The edit's lines, when there was one edit and its patch was given.
    var added: Int?
    var removed: Int?
    /// The turn made it.
    var isNew = false

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }

    /// The two folders it's in, which is what tells two files of a name apart.
    var folder: String {
        let folders = ((path as NSString).deletingLastPathComponent as NSString).pathComponents.filter { $0 != "/" }
        return folders.suffix(2).joined(separator: "/")
    }

    /// The row's end: "new · +12", "+3 −1", "4 edits". Nil when nothing gave
    /// a count.
    var summary: String? {
        let count: String?
        if edits > 1 {
            count = "\(edits) edits"
        } else if let added, let removed {
            let parts = [added > 0 ? "+\(added)" : nil, removed > 0 ? "−\(removed)" : nil].compactMap { $0 }
            count = parts.isEmpty ? nil : parts.joined(separator: " ")
        } else {
            count = nil
        }
        let line = [isNew ? "new" : nil, count].compactMap { $0 }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }
}

enum ClaudeChanges {
    /// The files of a turn, in the order it first touched them. A line that
    /// doesn't read (one still being written) is passed over.
    static func parse(_ data: Data) -> [ClaudeChange] {
        struct Line: Decodable {
            let path: String
            let add: Int?
            let del: Int?
            let new: Bool?
        }
        var files: [ClaudeChange] = [], at: [String: Int] = [:]
        let decoder = JSONDecoder()
        for raw in data.split(separator: UInt8(ascii: "\n")) {
            guard let line = try? decoder.decode(Line.self, from: raw), line.path.hasPrefix("/") else { continue }
            if let index = at[line.path] {
                files[index].edits += 1
                files[index].added = nil
                files[index].removed = nil
            } else {
                at[line.path] = files.count
                files.append(ClaudeChange(path: line.path, added: line.add, removed: line.del, isNew: line.new ?? false))
            }
        }
        return files
    }

    /// The session's, from beside its record. Empty with no file.
    static func read(sessionId: String, sessions directory: URL) -> [ClaudeChange] {
        let id = sessionId.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        guard !id.isEmpty else { return [] }
        let url = directory.standardizedFileURL.deletingLastPathComponent().appendingPathComponent("changed/\(id).jsonl")
        return (try? Data(contentsOf: url)).map(parse) ?? []
    }

    static func count(_ files: Int) -> String { files == 1 ? "1 file" : "\(files) files" }

    // MARK: - Opening one

    enum Opening: Equatable {
        /// The app the user has for it.
        case itsApp
        /// The app for plain text, which only shows it.
        case textEditor
        /// Shown in Finder: not text, or it's gone (its folder then).
        case finder
    }

    /// Text opens in its own app. Anything that could run opens as text:
    /// Terminal is the default for `.command`, and Python's launcher can be
    /// for `.py`. Whatever isn't text is only pointed out.
    static func opening(type: UTType?, isExecutable: Bool) -> Opening {
        guard let type else { return isExecutable ? .textEditor : .finder }
        let text = type.conforms(to: .text) || type.conforms(to: .propertyList)
        if type.conforms(to: .script) || type.conforms(to: .executable) || isExecutable {
            return text ? .textEditor : .finder
        }
        return text ? .itsApp : .finder
    }

    @MainActor
    static func open(_ change: ClaudeChange) {
        let url = URL(fileURLWithPath: change.path), workspace = NSWorkspace.shared
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isExecutableKey, .isRegularFileKey])
        guard let values, values.isRegularFile == true else {
            let folder = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: folder.path) { workspace.activateFileViewerSelecting([folder]) }
            return
        }
        switch opening(type: values.contentType, isExecutable: values.isExecutable ?? false) {
        case .itsApp:
            workspace.open(url)
        case .textEditor:
            if let editor = workspace.urlForApplication(toOpen: .plainText) {
                workspace.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
            } else {
                workspace.activateFileViewerSelecting([url])
            }
        case .finder:
            workspace.activateFileViewerSelecting([url])
        }
    }
}
