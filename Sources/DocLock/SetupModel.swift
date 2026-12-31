// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the window that asks for Accessibility access says.
struct SetupContent: Equatable {
    let heading: String
    /// Paragraphs.
    let body: [String]
    /// What the button says.
    let button: String
    /// Whether the button leads to the Accessibility settings. If not, it
    /// closes the window.
    let opensSettings: Bool
}

enum SetupModel {
    /// What to say to someone who has, or has not yet, given Doc Lock
    /// Accessibility access, or has and still sees it fail to start.
    static func content(trusted: Bool, tapFailed: Bool) -> SetupContent {
        guard trusted else {
            return SetupContent(
                heading: say("Doc Lock needs Accessibility access"),
                body: [
                    say("macOS lets an app watch the pointer and move other apps’ windows only if you allow it. Doc Lock uses that to keep the Dock on the display you choose and to snap windows into zones."),
                    say("It watches the mouse and the modifier keys, and never sees what you type."),
                    say("Click the button below, then turn on Doc Lock in the list that opens. Doc Lock carries on by itself as soon as you have."),
                ],
                button: say("Open Accessibility Settings…"), opensSettings: true)
        }
        guard !tapFailed else {
            return SetupContent(
                heading: say("Doc Lock could not start"),
                body: [
                    say("macOS says Doc Lock has Accessibility access, but would not let it watch the pointer. This happens when Doc Lock has been replaced by another copy of itself."),
                    say("Click the button below, then turn Doc Lock off and on again in the list that opens. If that does not help, remove it from the list with the − button and add it again."),
                ],
                button: say("Open Accessibility Settings…"), opensSettings: true)
        }
        return SetupContent(
            heading: say("Doc Lock is ready"),
            body: [say("Doc Lock has the access it needs. You can close this window.")],
            button: say("Done"), opensSettings: false)
    }
}
