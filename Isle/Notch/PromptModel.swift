//
//  PromptModel.swift
//
//  The prompt being written on the island: its text, the folder and mode it
//  will start in, and how the start is going. `NotchViewModel` opens and
//  closes the page (`composing == .prompt`); this holds what's on it.
//

import Combine
import Foundation

@MainActor
final class PromptModel: ObservableObject {
    enum Phase: Equatable {
        case idle
        /// The CLI has been asked and hasn't answered.
        case starting(project: String)
        /// It said no. The text is still in the field.
        case failed(String)
    }

    /// Kept until it's started, however often the page is closed.
    @Published var draft = ""
    @Published private(set) var projects: [PromptProject] = []
    /// The folder it will start in.
    @Published private(set) var project: PromptProject?
    /// The folders are listed under the field.
    @Published var picking = false
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var mode: PromptMode

    /// The folders have been read once, so an empty list means none.
    @Published private(set) var hasLoaded = false

    /// Claude Code's hooks are Isle's to hear from: without them a session
    /// could be started but never seen, and its approvals would go
    /// unanswered. Nil until looked at.
    @Published private(set) var hooked: Bool?

    private let settings: AppSettings
    /// The folder was chosen for this draft, not just offered.
    private var chosen = false

    /// It started, in this folder, as this session.
    var onStarted: ((PromptProject, String?) -> Void)?
    var onFailed: ((PromptProject) -> Void)?

    /// Stood in for by tests, which start nothing.
    var load: () async -> [PromptProject] = { await PromptProjects.load() }
    var checkHook: () async -> Bool = {
        await Task.detached(priority: .userInitiated) { HookInstaller.isInstalled }.value
    }
    var start: (String, PromptProject, PromptMode) async -> PromptStarter.Outcome = {
        await PromptStarter.start(prompt: $0, project: $1, mode: $2)
    }

    init(settings: AppSettings) {
        self.settings = settings
        mode = settings.promptMode
    }

    var isStarting: Bool {
        if case .starting = phase { return true }
        return false
    }

    /// The page came up: what the folders are now, the last one Claude ran
    /// in first — unless this draft already has one chosen for it.
    func opened() {
        picking = false
        if !isStarting { phase = .idle }
        Task { [weak self] in
            guard let self else { return }
            await self.refreshHook()
            let found = await self.load()
            self.projects = found
            self.hasLoaded = true
            if !(self.chosen && found.contains { $0 == self.project }) {
                self.chosen = false
                self.project = found.first
            }
        }
    }

    func refreshHook() async {
        let now = await checkHook()
        if hooked != now { hooked = now }
    }

    func choose(_ project: PromptProject) {
        self.project = project
        chosen = true
        picking = false
    }

    /// Tab: the next folder down the list, round to the top.
    func nextProject() {
        guard !projects.isEmpty else { return }
        let at = projects.firstIndex { $0 == project } ?? -1
        project = projects[(at + 1) % projects.count]
        chosen = true
    }

    func toggleMode() {
        mode = mode.other
        settings.promptMode = mode
    }

    var canSubmit: Bool {
        !isStarting && hooked != false && project != nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Starts it. False when there's nothing to start or nowhere to.
    func submit() -> Bool {
        guard canSubmit, let project else { return false }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        picking = false
        phase = .starting(project: project.name)
        Task { [weak self] in
            guard let self else { return }
            switch await self.start(text, project, self.mode) {
            case .started(let id):
                // Text typed since is another prompt's.
                if self.draft.trimmingCharacters(in: .whitespacesAndNewlines) == text { self.draft = "" }
                self.chosen = false
                self.phase = .idle
                self.onStarted?(project, id)
            case .failed(let reason):
                self.phase = .failed(reason)
                self.onFailed?(project)
            }
        }
        return true
    }

    /// Lets a failure go, once it's been seen.
    func dismissFailure() {
        if case .failed = phase { phase = .idle }
    }

    #if DEBUG
    /// For renders and tests: the page as it would stand.
    func preview(draft: String = "", projects: [PromptProject], picking: Bool = false, phase: Phase = .idle) {
        self.draft = draft
        self.projects = projects
        self.project = projects.first
        self.picking = picking
        self.phase = phase
        hasLoaded = true
        load = { projects }
        checkHook = { true }
        hooked = true
    }
    #endif
}
