// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Display arithmetic with no dependency on the live system, so it can be
// tested against made-up display layouts (see Tests/main.swift).

import CoreGraphics
import Foundation

/// What a monitor says about itself: who made it, which model it is and its
/// serial number. Unlike its UUID, none of that depends on where or how the
/// monitor is plugged in. Two monitors of a kind may well say the same.
struct DisplayIdentity: Codable, Equatable, Sendable {
    /// What macOS gives as the maker of a monitor that names none: 'unkn'.
    static let unknownVendor: UInt32 = 0x756E_6B6E
    /// A display that says nothing about itself.
    static let unknown = DisplayIdentity(vendor: 0, model: 0, serial: 0)

    let vendor: UInt32
    let model: UInt32
    /// Zero if the monitor has none.
    let serial: UInt32

    /// False for a monitor that does not say who made it. Nothing can be told
    /// from the rest of what it says then.
    var isKnown: Bool {
        vendor != 0 && vendor != Self.unknownVendor
    }
}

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
    var identity = DisplayIdentity.unknown

    /// Two identical monitors report the same name, so they are numbered from
    /// left to right, and from the top down where they are level.
    static func disambiguated(_ displays: [Display]) -> [Display] {
        var numbered: [CGDirectDisplayID: String] = [:]
        for (name, twins) in Dictionary(grouping: displays, by: \.name) where twins.count > 1 {
            let ordered = twins.sorted { ($0.bounds.minX, $0.bounds.minY) < ($1.bounds.minX, $1.bounds.minY) }
            for (index, display) in ordered.enumerated() {
                numbered[display.id] = "\(name) (\(index + 1))"
            }
        }
        return displays.map {
            Display(id: $0.id, uuid: $0.uuid, name: numbered[$0.id] ?? $0.name,
                    bounds: $0.bounds, isMain: $0.isMain, identity: $0.identity)
        }
    }
}

extension CGRect {
    /// This rectangle in the other of the two ways macOS measures the desktop:
    /// Cocoa's, from the bottom left of the main display with y going up, and
    /// Core Graphics', from its top left with y going down. The same sum
    /// turns either into the other. `primaryHeight` is the height of the main
    /// display.
    func flipped(primaryHeight: CGFloat) -> CGRect {
        CGRect(x: minX, y: primaryHeight - maxY, width: width, height: height)
    }
}

/// The edge of the screen the Dock is kept at.
///
/// Everything Doc Lock does about the Dock happens along that edge of each
/// display, so the sums are written once, in terms of two directions: along
/// the edge, and across it. For the bottom edge "along" is from left to right
/// and "across" is from top to bottom. For a side it is the other way about.
enum DockEdge: String, CaseIterable, Sendable {
    case bottom, left, right

    /// The edge from what the Dock's own settings call it. Whatever they do
    /// not say is the bottom, where a Dock starts out.
    init(orientation: String?) {
        self = orientation.flatMap(DockEdge.init(rawValue:)) ?? .bottom
    }

    /// True for the bottom edge, which runs from side to side.
    var isLevel: Bool { self == .bottom }
    /// True for the bottom and the right, the edges where a display's
    /// coordinates are greatest. The left edge is where they are least.
    var isFar: Bool { self != .left }

    func along(_ point: CGPoint) -> CGFloat { isLevel ? point.x : point.y }
    func across(_ point: CGPoint) -> CGFloat { isLevel ? point.y : point.x }

    /// The point this far along the edge and this far across it.
    func point(along: CGFloat, across: CGFloat) -> CGPoint {
        isLevel ? CGPoint(x: along, y: across) : CGPoint(x: across, y: along)
    }

    /// How far a rectangle runs along the edge.
    func span(of rect: CGRect) -> (start: CGFloat, end: CGFloat) {
        isLevel ? (rect.minX, rect.maxX) : (rect.minY, rect.maxY)
    }

    /// How far a rectangle runs across the edge.
    func depth(of rect: CGRect) -> (start: CGFloat, end: CGFloat) {
        isLevel ? (rect.minY, rect.maxY) : (rect.minX, rect.maxX)
    }

    /// Where this edge of a rectangle is: the y coordinate of its bottom, or
    /// the x coordinate of its left or right side.
    func line(of rect: CGRect) -> CGFloat {
        isFar ? depth(of: rect).end : depth(of: rect).start
    }

    /// Whether a rectangle lies across this edge of a display, where the edge
    /// is at `line`: reaching up to it and going on beyond. Such a display
    /// is the next one over, and the display itself never is.
    func isCrossed(at line: CGFloat, by rect: CGRect) -> Bool {
        let depth = depth(of: rect)
        return isFar ? depth.start <= line && depth.end > line : depth.end >= line && depth.start < line
    }
}

/// Works out which display the Dock belongs to from the frame the
/// Accessibility API reports for it.
enum DockPlacement {
    /// The Dock is drawn against one edge of its display: just inside the
    /// edge when shown, across it while it slides, and just outside it when
    /// hidden. So the frame is matched to the display whose edge it sits on,
    /// not to the display it overlaps. A hidden Dock overlaps nothing on its
    /// own display, and lies wholly inside any display arranged beyond.
    static func display(holding frame: CGRect, among displays: [Display], at edge: DockEdge) -> Display? {
        displays.min { misfit(of: frame, on: $0, at: edge) < misfit(of: frame, on: $1, at: edge) }
    }

    /// How far `frame` is from where a Dock on `display` could be. The second
    /// value settles ties: a Dock is centred on its display.
    private static func misfit(of frame: CGRect, on display: Display, at edge: DockEdge) -> (CGFloat, CGFloat) {
        let line = edge.line(of: display.bounds)
        let depth = edge.depth(of: frame), span = edge.span(of: display.bounds)
        let middle = (edge.span(of: frame).start + edge.span(of: frame).end) / 2
        // Distance between the display's edge and the frame, across the edge.
        let off = max(depth.start - line, 0, line - depth.end)
        // Distance between the frame's centre and the display, along the edge.
        let beside = max(span.start - middle, 0, middle - span.end)
        return (off + beside, abs(middle - (span.start + span.end) / 2))
    }
}

/// A strip along the Dock's edge of a display where pointer movement is
/// withheld from the Dock so it cannot be summoned there.
struct GuardZone: Equatable, Sendable {
    /// How far the strip reaches in from the edge, in points.
    static let thickness: CGFloat = 10
    /// How close to the edge a drag has to be before the Dock takes it for
    /// one that wants the Dock, in points.
    static let dragReach: CGFloat = 2

    let rect: CGRect
    /// The edge of the display the strip lies along.
    let edge: DockEdge
    /// Where that edge is: the y coordinate of a bottom edge, the x
    /// coordinate of a side.
    let line: CGFloat
    /// Whether the strip begins at a corner of the display: its left end
    /// along the bottom, its top end down a side.
    let hasFirstCorner: Bool
    /// Whether it ends at one: its right end, or its bottom end.
    let hasLastCorner: Bool

    /// Whether a point is in the last `reach` points before the edge, or
    /// past it.
    private func isWithin(_ reach: CGFloat, of point: CGPoint) -> Bool {
        let across = edge.across(point)
        return edge.isFar ? across >= line - reach : across < line + reach
    }

    /// The corner of the display that `point` is in, if any. Only the single
    /// point in a real corner counts, which is where macOS hot corners live.
    /// The result is where the display's edges meet, so the corners of two
    /// displays that touch come out as the same place.
    func corner(at point: CGPoint) -> CGPoint? {
        guard isWithin(1, of: point) else { return nil }
        let span = edge.span(of: rect), along = edge.along(point)
        if hasFirstCorner && along < span.start + 1 { return edge.point(along: span.start, across: line) }
        if hasLastCorner && along >= span.end - 1 { return edge.point(along: span.end, across: line) }
        return nil
    }

    /// Where a drag at `point` is reported instead, if it is against the edge
    /// of this strip: at the same place along the edge, just clear of it.
    func offEdge(_ point: CGPoint) -> CGPoint? {
        guard rect.contains(point), isWithin(Self.dragReach, of: point) else { return nil }
        let clear = edge.isFar ? line - Self.dragReach - 1 : line + Self.dragReach
        return edge.point(along: edge.along(point), across: clear)
    }

    /// The parts of one edge of a display that are a dead end, meaning no
    /// other display lies directly beyond them. Only there can the Dock be
    /// summoned; elsewhere the pointer simply crosses onto the next display.
    static func exposedSegments(of display: Display, among all: [Display], along edge: DockEdge)
        -> [(start: CGFloat, end: CGFloat)] {
        let line = edge.line(of: display.bounds)
        var segments = [edge.span(of: display.bounds)]
        for other in all.map(\.bounds) where edge.isCrossed(at: line, by: other) {
            // What is left of each stretch to either side of the display
            // beyond, if that is as much as a point.
            let covered = edge.span(of: other)
            segments = segments
                .flatMap { [(start: $0.start, end: min($0.end, covered.start)), (start: max($0.start, covered.end), end: $0.end)] }
                .filter { $0.end - $0.start >= 1 }
        }
        return segments
    }

    static func zones(for displays: [Display], exempt: Set<CGDirectDisplayID>, along edge: DockEdge) -> [GuardZone] {
        var zones: [GuardZone] = []
        for display in displays where !exempt.contains(display.id) {
            let line = edge.line(of: display.bounds), whole = edge.span(of: display.bounds)
            // Reaches a little past the edge; nothing is beyond it there.
            let inner = edge.isFar ? line - thickness : line - 2
            for s in exposedSegments(of: display, among: displays, along: edge) {
                let origin = edge.point(along: s.start, across: inner)
                let size = edge.point(along: s.end - s.start, across: thickness + 2)
                zones.append(GuardZone(rect: CGRect(x: origin.x, y: origin.y, width: size.x, height: size.y),
                                       edge: edge, line: line,
                                       hasFirstCorner: s.start == whole.start,
                                       hasLastCorner: s.end == whole.end))
            }
        }
        return zones
    }
}

/// Decides which pointer movements inside the guard strips are delivered.
///
/// Everything in a strip is withheld except one movement into each corner
/// at its ends, so hot corners keep working; a single movement is not the
/// sustained push the Dock waits for.
///
/// Drags are never withheld, or whatever is being dragged would stop following
/// the pointer. The Dock comes to a display when an item is dragged against
/// the Dock's edge of it, so that the item can be dropped on it, and it goes
/// by where the drag is. So a drag against the edge of a strip is reported
/// just clear of it.
struct StripFilter: Sendable {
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
