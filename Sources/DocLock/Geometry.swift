// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Display arithmetic with no dependency on the live system, so it can be
// tested against made-up display layouts (see Tests/main.swift).

import CoreGraphics

/// A connected display, described in global Core Graphics coordinates
/// (origin at the top-left of the main display, y increasing downwards).
/// That is the coordinate space mouse events and the Accessibility API use.
struct Display: Equatable {
    let id: CGDirectDisplayID
    /// Stable across reboots and re-plugging, unlike `id`.
    let uuid: String
    let name: String
    let bounds: CGRect
    let isMain: Bool
}

/// Works out which display a bottom Dock belongs to from the frame the
/// Accessibility API reports for it.
enum DockPlacement {
    /// The Dock is drawn against the bottom edge of its display: just above the
    /// edge when shown, across it while it slides, and just below it when
    /// hidden. So the frame is matched to the display whose bottom edge it sits
    /// on, not to the display it overlaps. A hidden Dock overlaps nothing on its
    /// own display, and lies wholly inside any display arranged below.
    static func display(holding frame: CGRect, among displays: [Display]) -> Display? {
        displays.min { misfit(of: frame, on: $0) < misfit(of: frame, on: $1) }
    }

    /// How far `frame` is from where a Dock on `display` could be. The second
    /// value settles ties: a Dock is centred on its display.
    private static func misfit(of frame: CGRect, on display: Display) -> (CGFloat, CGFloat) {
        let b = display.bounds
        // Distance between the display's bottom edge and the frame's rows.
        let vertical = max(frame.minY - b.maxY, 0, b.maxY - frame.maxY)
        // Distance between the frame's centre and the display's columns.
        let horizontal = max(b.minX - frame.midX, 0, frame.midX - b.maxX)
        return (vertical + horizontal, abs(frame.midX - b.midX))
    }
}

/// A strip along the bottom of a display where pointer movement is withheld
/// from the Dock so it cannot be summoned there.
struct GuardZone: Equatable, Sendable {
    /// Height of the strip, in points.
    static let thickness: CGFloat = 10
    /// How close to the bottom edge a drag has to be before the Dock takes it
    /// for one that wants the Dock, in points.
    static let dragReach: CGFloat = 2

    let rect: CGRect
    /// The y coordinate of the display's bottom edge.
    let bottom: CGFloat
    let hasLeftCorner: Bool
    let hasRightCorner: Bool

    /// The bottom corner of the display that `point` is in, if any. Only the
    /// single point in a real corner counts, which is where macOS hot corners
    /// live. The result is where the display's edges meet, so the corners of
    /// two displays that touch come out as the same place.
    func corner(at point: CGPoint) -> CGPoint? {
        guard point.y >= bottom - 1 else { return nil }
        if hasLeftCorner && point.x < rect.minX + 1 { return CGPoint(x: rect.minX, y: bottom) }
        if hasRightCorner && point.x >= rect.maxX - 1 { return CGPoint(x: rect.maxX, y: bottom) }
        return nil
    }

    /// Where a drag at `point` is reported instead, if it is against the bottom
    /// edge of this strip: at the same place along the edge, just above it.
    func offEdge(_ point: CGPoint) -> CGPoint? {
        guard rect.contains(point), point.y >= bottom - Self.dragReach else { return nil }
        return CGPoint(x: point.x, y: bottom - Self.dragReach - 1)
    }

    /// The parts of a display's bottom edge that are a dead end, meaning no
    /// other display sits directly below them. Only there can the Dock be
    /// summoned; elsewhere the pointer simply crosses onto the lower display.
    static func exposedBottomSegments(of display: Display, among all: [Display]) -> [(start: CGFloat, end: CGFloat)] {
        let edge = display.bounds.maxY
        var segments: [(start: CGFloat, end: CGFloat)] = [(display.bounds.minX, display.bounds.maxX)]
        for other in all where other.id != display.id {
            let b = other.bounds
            guard b.minY <= edge, b.maxY > edge else { continue }
            var next: [(start: CGFloat, end: CGFloat)] = []
            for s in segments {
                if b.maxX <= s.start || b.minX >= s.end {
                    next.append(s)
                    continue
                }
                if b.minX > s.start { next.append((s.start, b.minX)) }
                if b.maxX < s.end { next.append((b.maxX, s.end)) }
            }
            segments = next
        }
        return segments.filter { $0.end - $0.start >= 1 }
    }

    static func zones(for displays: [Display], exempt: Set<CGDirectDisplayID>) -> [GuardZone] {
        var zones: [GuardZone] = []
        for display in displays where !exempt.contains(display.id) {
            let b = display.bounds
            for s in exposedBottomSegments(of: display, among: displays) {
                // Extends a little past the edge; nothing is below it there.
                let rect = CGRect(x: s.start, y: b.maxY - thickness,
                                  width: s.end - s.start, height: thickness + 2)
                zones.append(GuardZone(rect: rect, bottom: b.maxY,
                                       hasLeftCorner: s.start == b.minX,
                                       hasRightCorner: s.end == b.maxX))
            }
        }
        return zones
    }
}

/// Decides which pointer movements inside the guard strips are delivered.
///
/// Everything in a strip is withheld except one movement into each bottom
/// corner, so hot corners keep working; a single movement is not the sustained
/// push the Dock waits for.
///
/// Drags are never withheld, or whatever is being dragged would stop following
/// the pointer. The Dock comes to a display when an item is dragged against its
/// bottom edge, so that the item can be dropped on it, and it goes by where the
/// drag is. So a drag against the edge of a strip is reported just above it.
struct StripFilter {
    /// Corners nearer to each other than this count as one corner, which is
    /// what makes the corners of two displays that touch behave as one.
    static let cornerReach = GuardZone.thickness

    /// The corner that last had its one movement.
    private var spent: CGPoint?

    /// Returns true if a movement to `location` may be delivered.
    mutating func admits(_ location: CGPoint, zones: [GuardZone]) -> Bool {
        guard let zone = zones.first(where: { $0.rect.contains(location) }) else {
            // Out of the strips and clear of the corner: the Dock has now seen
            // the pointer leave the edge, so the corner can be used again.
            // Stepping just across a join onto an unguarded display is not
            // enough, or rocking over the join would feed the corner a stream.
            if let corner = spent, Self.apart(location, corner) { spent = nil }
            return true
        }
        guard let corner = zone.corner(at: location) else { return false }
        // The same corner again, without having left the strips. Movements
        // elsewhere in a strip are withheld, so to the Dock a second one here
        // would look like the pointer had never stopped pressing on the edge.
        if let last = spent, !Self.apart(corner, last) { return false }
        // A different corner, reached by sliding along the strip.
        spent = corner
        return true
    }

    /// Returns where a drag movement at `location` should be reported to be.
    /// A corner gets its one movement where it really is, as in `admits`.
    mutating func placeDrag(_ location: CGPoint, zones: [GuardZone]) -> CGPoint {
        if admits(location, zones: zones) { return location }
        return zones.lazy.compactMap { $0.offEdge(location) }.first ?? location
    }

    private static func apart(_ a: CGPoint, _ b: CGPoint) -> Bool {
        max(abs(a.x - b.x), abs(a.y - b.y)) > cornerReach
    }
}
