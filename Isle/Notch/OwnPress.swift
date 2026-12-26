//
//  OwnPress.swift
//
//  The parts of the open panel where a press held still is the control's
//  own: the playbar and the volume slider, which people hold while they
//  decide where to go. Anywhere else a hold takes the island off its notch
//  or picks it up (`IslandHold`); on these it never starts (Matthew, 24 Dec:
//  "When i hold the playbar the dock tries to detach").
//

import SwiftUI

/// Where those controls are, in the hosting view's top-left space. Not
/// published: only a press reads it.
@MainActor
final class OwnPressAreas {
    private var frames: [String: CGRect] = [:]

    /// Slack above and below: the bars are thin, and a hold that just misses
    /// one was meant for it.
    static let slack: CGFloat = 4

    func set(_ frame: CGRect?, for id: String) { frames[id] = frame }

    func contains(_ point: CGPoint) -> Bool {
        frames.values.contains { $0.insetBy(dx: -Self.slack, dy: -Self.slack).contains(point) }
    }
}

private struct OwnPressKey: EnvironmentKey {
    static let defaultValue: OwnPressAreas? = nil
}

extension EnvironmentValues {
    var ownPressAreas: OwnPressAreas? {
        get { self[OwnPressKey.self] }
        set { self[OwnPressKey.self] = newValue }
    }
}

private struct OwnPress: ViewModifier {
    let id: String
    @Environment(\.ownPressAreas) private var areas

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { areas?.set($0, for: id) }
            .onDisappear { areas?.set(nil, for: id) }
    }
}

extension View {
    /// A press on this is its own, however long it's held.
    func ownsPress(_ id: String) -> some View { modifier(OwnPress(id: id)) }
}
