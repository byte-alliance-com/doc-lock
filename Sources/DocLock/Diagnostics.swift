// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation

/// A short record of what Doc Lock has done, for the person to copy and send
/// when something goes wrong.
///
/// It is kept in memory only: nothing is written to disk or to the system
/// log, and it is gone when Doc Lock quits. It never holds the name of a
/// display, an app or a window, nor a serial number or any other thing that
/// would tell one Mac or one person from another: displays are named by
/// their place in the list and their size.
final class Diagnostics {
    /// How many lines are kept. The oldest go first.
    static let capacity = 200
    /// The longest a line may be, in characters. The rest is cut off.
    static let longest = 200

    struct Line: Equatable {
        let time: Date
        let text: String
    }

    private(set) var lines: [Line] = []
    /// The last line noted on each subject, so that it is not said twice.
    private var last: [String: String] = [:]
    private let now: () -> Date

    init(now: @escaping () -> Date) {
        self.now = now
    }

    /// Adds a line. One with a `subject` is left out if it says the same as
    /// the last line on that subject: how things stand is noted when it
    /// changes, not every time it is looked at.
    func note(_ text: String, subject: String? = nil) {
        if let subject {
            if last[subject] == text { return }
            last[subject] = text
        }
        // A line is one line, whatever it was given.
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        lines.append(Line(time: now(), text: String(line.prefix(Self.longest))))
        lines.removeFirst(max(lines.count - Self.capacity, 0))
    }

    /// Everything, as text: `heading` first, then the lines with their times.
    func report(heading: [String]) -> String {
        let stamp = ISO8601DateFormatter()
        stamp.formatOptions = [.withInternetDateTime]
        stamp.timeZone = TimeZone(identifier: "UTC")
        let body = lines.map { "\(stamp.string(from: $0.time))  \($0.text)" }
        return (heading + ["---"] + (body.isEmpty ? ["Nothing has been noted yet."] : body)).joined(separator: "\n") + "\n"
    }

    /// The displays, by their place in the list, their size and where they
    /// are, and nothing more.
    static func describe(_ displays: [Display]) -> String {
        guard !displays.isEmpty else { return "Displays: none" }
        let each = displays.enumerated().map { index, display in
            "\(index + 1): \(whole(display.bounds.width)) × \(whole(display.bounds.height)) at "
                + "(\(whole(display.bounds.minX)), \(whole(display.bounds.minY)))" + (display.isMain ? ", main" : "")
        }
        return "Displays: " + each.joined(separator: "; ")
    }

    private static func whole(_ number: CGFloat) -> String {
        String(Int(number.rounded()))
    }

    /// How Doc Lock is set up. Of the apps whose windows are left alone and
    /// the layouts the person made, only how many.
    static func describe(_ preferences: Preferences, layoutsMade: Int) -> String {
        func onOff(_ on: Bool) -> String { on ? "on" : "off" }
        let spacing = preferences.zoneSpacing
        return "Settings: " + [
            "lock \(onOff(preferences.lockEnabled))",
            "snap \(onOff(preferences.snapEnabled)) with \(preferences.snapModifier.rawValue)",
            "other buttons \(onOff(preferences.otherButtonToggles))",
            "zones on \(preferences.pointerDisplayOnly ? "the pointer’s display" : "every display")",
            "gap \(whole(spacing.gap))",
            "margin \(whole(spacing.margin))",
            "restore size \(onOff(preferences.restoresSize))",
            "put back \(onOff(preferences.putsWindowsBack))",
            "apps left alone \(preferences.snapExclusions.count)",
            "layouts made \(layoutsMade)",
            "update checks \(preferences.updateFrequency.rawValue)",
        ].joined(separator: ", ")
    }
}
