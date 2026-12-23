// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Keeps count of failed attempts to bring the Dock back, so that each one
/// tries harder than the last and they stop after a few.
struct RetryPolicy {
    /// Failures in a row after which Doc Lock stops trying on its own.
    static let limit = 3
    /// How long the first attempt holds the pointer against the edge, in seconds.
    static let firstHold: TimeInterval = 0.3

    private(set) var failures = 0
    /// Goes up every time the count starts over. An attempt remembers the value
    /// it began under, so one that was already running when the count started
    /// over cannot be held against the new start.
    private(set) var generation = 0

    var hasGivenUp: Bool { failures >= Self.limit }

    /// How long the next attempt holds the pointer against the edge: twice as
    /// long after every failure.
    var hold: TimeInterval {
        Self.firstHold * pow(2, Double(min(failures, Self.limit - 1)))
    }

    /// Forgets the failures because something changed and trying is worthwhile again.
    mutating func startOver() {
        failures = 0
        generation += 1
    }

    /// Counts a failed attempt that began under `generation`.
    mutating func recordFailure(from generation: Int) {
        if generation == self.generation { failures += 1 }
    }
}
