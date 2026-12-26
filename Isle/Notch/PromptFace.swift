//
//  PromptFace.swift
//
//  The Claude face's prompt page: write what you want done, see where it
//  will run and whether it asks first, and start it. The field keeps the
//  keyboard throughout; the folder and the mode are a click or a Tab away
//  and the folders open under it, so choosing one never closes it.
//

import SwiftUI

private typealias L = ClaudePanelLayout

struct PromptFace: View {
    @ObservedObject var viewModel: NotchViewModel
    @ObservedObject var model: PromptModel

    /// Field → the row under it.
    private static let gap: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            bar
            Spacer().frame(height: Self.gap)
            if model.picking {
                folders
            } else {
                if case .starting = model.phase {} else {
                    choices
                        .frame(height: L.actionHeight)
                }
                Spacer(minLength: 0)
                foot
                    .padding(.bottom, L.bottomInset)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // A click anywhere on the page is the page's: only one off it lets
        // the field go (`ComposeClickOut`).
        .background(ComposeFieldRegion())
        .animation(.easeInOut(duration: 0.18), value: model.picking)
        .animation(.easeInOut(duration: 0.18), value: model.phase)
    }

    // MARK: - The field

    @ViewBuilder
    private var bar: some View {
        if case .starting(let project) = model.phase {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Starting in \(project)…")
                    .font(IsleType.body)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: L.actionHeight)
        } else if viewModel.composing == .prompt {
            ComposeField(
                text: $model.draft,
                prompt: "What should Claude do?",
                sendTitle: "Start",
                sendFill: .white,
                sendForeground: .black,
                maxLines: L.replyMaxLines,
                onHeight: { viewModel.setReplyFieldExtra($0 - L.actionHeight) },
                onSend: { viewModel.sendCompose() },
                onCancel: { viewModel.endCompose() },
                onTab: { back in back ? model.toggleMode() : model.nextProject() }
            )
        } else {
            // It didn't start: the text, and the way back into it.
            PromptBar(text: model.draft) { viewModel.openPrompt() }
                .frame(height: L.actionHeight)
        }
    }

    // MARK: - Where, and how

    private var choices: some View {
        HStack(spacing: 6) {
            chip(model.project?.name ?? (model.hasLoaded ? "No trusted folder" : "…"), symbol: "folder.fill",
                 trailing: model.projects.count > 1 ? "chevron.down" : nil) {
                if model.projects.count > 1 { model.picking = true }
            }
            .help(model.project.map { "Starts in \($0.parent)/\($0.name)" } ?? "")
            .accessibilityLabel("Folder: \(model.project?.name ?? "none")")
            chip(model.mode.title, symbol: model.mode.symbolName) { model.toggleMode() }
                .help(modeHelp)
                .accessibilityLabel("Permissions: \(model.mode.title)")
            Spacer(minLength: 0)
        }
    }

    private var modeHelp: String {
        switch model.mode {
        case .ask: return "Claude asks before it runs commands or edits files. Click for auto mode."
        case .auto: return "Claude decides what’s safe to run without asking. Click to be asked first."
        }
    }

    private func chip(_ title: String, symbol: String, trailing: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.islandSecondary(IsleType.Tone.meta))
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let trailing {
                    Image(systemName: trailing)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.islandSecondary(IsleType.Tone.meta))
                }
            }
            .font(L.pillFont)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(Capsule().fill(.white.opacity(0.14)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 220, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .hoverGrow()
    }

    /// Why it can't start, or the keys.
    @ViewBuilder
    private var foot: some View {
        if case .failed(let reason) = model.phase {
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .font(L.metaFont)
                .foregroundStyle(.orange)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        } else if model.hooked == false {
            Text("Install the Claude Code hook in Settings first, so the session shows here.")
                .font(L.metaFont)
                .foregroundStyle(.orange)
        } else if model.hasLoaded, model.projects.isEmpty {
            Text("Run claude in a folder once, and it’s offered here.")
                .font(L.metaFont)
                .foregroundStyle(.islandSecondary(IsleType.Tone.meta))
        } else if model.mode == .ask, !viewModel.answersFromNotch, model.phase == .idle {
            Text("Answering from the notch is off: attach in Terminal to approve.")
                .font(L.metaFont)
                .foregroundStyle(.islandSecondary(IsleType.Tone.meta))
        } else if model.phase == .idle {
            Text("⇥ folder   ⇧⇥ permissions   esc to close")
                .font(L.keyHintFont)
                .foregroundStyle(.islandSecondary(IsleType.Tone.meta))
                .accessibilityHidden(true)
        }
    }

    // MARK: - The folders

    private var folders: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: L.sessionRowGap) {
                ForEach(model.projects) { project in
                    PromptFolderRow(project: project, isChosen: project == model.project) { model.choose(project) }
                }
            }
            .padding(.bottom, 10)
        }
        .scrollIndicators(.never)
        .mask(
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 12)
            }
        )
    }
}

private struct PromptFolderRow: View {
    let project: PromptProject
    let isChosen: Bool
    let choose: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 7) {
                Image(systemName: isChosen ? "checkmark" : "folder.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.islandSecondary(isChosen ? 0.9 : IsleType.Tone.meta))
                    .frame(width: L.sessionGlyphSize)
                Text(project.name)
                    .font(L.sessionProjectFont)
                    .foregroundStyle(.white.opacity(0.92))
                    .layoutPriority(1)
                Text(project.parent)
                    .font(L.sessionDetailFont)
                    .foregroundStyle(.islandSecondary(IsleType.Tone.meta))
                    .truncationMode(.head)
                Spacer(minLength: 0)
            }
            .lineLimit(1)
            .padding(.horizontal, L.sessionRowPadding)
            .frame(height: L.sessionRowHeight)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(hovering ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(project.name), in \(project.parent)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The prompt at rest, shaped like the field it opens into: on the face
/// with no session, and on the page after a start that failed.
struct PromptBar: View {
    var text: String
    var open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.islandSecondary(IsleType.Tone.meta))
                Text(text.isEmpty ? "Start a session…" : text.replacingOccurrences(of: "\n", with: " ⏎ "))
                    .foregroundStyle(.white.opacity(text.isEmpty ? 0.55 : 0.9))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .font(L.pillFont)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Capsule().fill(.white.opacity(0.06)))
            .overlay(Capsule().inset(by: 0.5).stroke(.white.opacity(0.22), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text.isEmpty ? "Start a Claude session" : "Start a Claude session: \(text)")
    }
}
