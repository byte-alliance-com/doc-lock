// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// What the zone editor's canvas does with the mouse, with no dependency on a
// view, so it can be tested with made-up clicks (see Tests/EditorTests.swift).
// The view that draws it is in ZoneEditor.swift.

import CoreGraphics
import Foundation

/// A layout drawn in the shape of its display, and the editing of it: a click
/// splits a zone, a drag moves the line between zones, and a zone can be
/// merged with a neighbour or deleted.
///
/// Points are in the coordinates of the view it is drawn in, which run from
/// the top left, y going down. Zones are in their own fractions, from 0 to 1.
struct ZoneCanvasModel: Equatable {
    /// What a click where the pointer is now would act on.
    enum Hover: Equatable {
        case none
        /// A line that can be dragged.
        case divider(ZoneEditing.Divider)
        /// A zone that would be split by a line at `at`, leaving `result`.
        case split(zone: Int, at: CGFloat, vertical: Bool, result: [CGRect])
    }

    /// A line being dragged.
    struct Drag: Equatable {
        let divider: ZoneEditing.Divider
        /// The zones as they were when the line was picked up.
        let start: [CGRect]
        /// Where the line is now.
        var position: CGFloat
    }

    enum Cursor: Equatable { case leftRight, upDown }

    /// Something a right-click on a zone offers.
    enum Choice: Equatable {
        case merge(Int, with: Int, ZoneEditing.Side)
        case delete(Int)

        var title: String {
            switch self {
            case .merge(_, _, .left): return say("Merge with Zone on the Left")
            case .merge(_, _, .right): return say("Merge with Zone on the Right")
            case .merge(_, _, .above): return say("Merge with Zone Above")
            case .merge(_, _, .below): return say("Merge with Zone Below")
            case .delete: return say("Delete Zone")
            }
        }
    }

    /// How near a line, in points, the pointer has to be to pick it up.
    static let grabReach: CGFloat = 5
    /// How near, in points, a split or a line is drawn to a place it snaps to.
    static let snapReach: CGFloat = 8
    /// The places along a display that a dragged line snaps to.
    static let snapFractions: [CGFloat] = [0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75]

    private(set) var zones: [CGRect] = []
    /// Only a layout someone made can be changed.
    private(set) var editable = false
    /// The size of the part of the display that windows may use, which gives
    /// the drawing its shape.
    private(set) var screenSize = CGSize(width: 16, height: 10)
    /// The size of the view the layout is drawn in.
    var viewSize = CGSize.zero

    private(set) var hover = Hover.none
    private(set) var drag: Drag?
    /// Where the pointer was last seen over the view, so the preview can
    /// follow the Shift key while the mouse is still.
    private var pointer: CGPoint?

    /// Shows a layout, dropping whatever the mouse was in the middle of: a
    /// line being dragged belongs to the zones it was picked up in.
    mutating func show(_ zones: [CGRect], editable: Bool, screenSize: CGSize) {
        self.zones = zones
        self.editable = editable
        self.screenSize = screenSize
        hover = .none
        drag = nil
    }

    // MARK: - Geometry

    /// Where the display is drawn: as large as fits, in its own proportions.
    var screenRect: CGRect {
        guard viewSize.width > 4, viewSize.height > 4 else { return .zero }
        let area = CGRect(origin: .zero, size: viewSize).insetBy(dx: 2, dy: 2)
        let scale = min(area.width / max(screenSize.width, 1), area.height / max(screenSize.height, 1))
        let width = (screenSize.width * scale).rounded(), height = (screenSize.height * scale).rounded()
        return CGRect(x: (area.midX - width / 2).rounded(), y: (area.midY - height / 2).rounded(),
                      width: width, height: height)
    }

    /// A point in the view as fractions of the display.
    func unit(_ point: CGPoint) -> CGPoint {
        let r = screenRect
        return CGPoint(x: (point.x - r.minX) / max(r.width, 1), y: (point.y - r.minY) / max(r.height, 1))
    }

    /// A zone, or any rectangle in fractions of the display, in the view.
    func viewRect(_ zone: CGRect) -> CGRect {
        let r = screenRect
        return CGRect(x: r.minX + zone.minX * r.width, y: r.minY + zone.minY * r.height,
                      width: zone.width * r.width, height: zone.height * r.height)
    }

    /// `value` moved onto the nearest of `candidates` if one is close enough,
    /// otherwise to the nearest thousandth.
    private func snapped(_ value: CGFloat, vertical: Bool, to candidates: [CGFloat]) -> CGFloat {
        let reach = Self.snapReach / max(vertical ? screenRect.width : screenRect.height, 1)
        if let best = candidates.min(by: { abs($0 - value) < abs($1 - value) }), abs(best - value) <= reach {
            return best
        }
        return (value * 1000).rounded() / 1000
    }

    /// The edges of the zones other than those in `excluded`, along one axis.
    private static func edges(of zones: [CGRect], vertical: Bool, excluding excluded: Set<Int>) -> [CGFloat] {
        zones.indices.filter { !excluded.contains($0) }.flatMap { i -> [CGFloat] in
            vertical ? [zones[i].minX, zones[i].maxX] : [zones[i].minY, zones[i].maxY]
        }
    }

    // MARK: - The mouse

    mutating func pointerMoved(to point: CGPoint, shift: Bool) {
        pointer = point
        updateHover(at: point, shift: shift)
    }

    mutating func pointerLeft() {
        pointer = nil
        if drag == nil { hover = .none }
    }

    /// Shift changes which way a split goes, so the preview follows it even
    /// while the mouse is still.
    mutating func shiftChanged(_ shift: Bool) {
        if let pointer { updateHover(at: pointer, shift: shift) }
    }

    private mutating func updateHover(at point: CGPoint, shift: Bool) {
        guard editable, drag == nil else { return }
        let p = unit(point)
        let r = screenRect
        let reach = CGSize(width: Self.grabReach / max(r.width, 1), height: Self.grabReach / max(r.height, 1))
        if let divider = ZoneEditing.divider(near: p, in: zones, reach: reach) {
            hover = .divider(divider)
            return
        }
        guard let i = zones.firstIndex(where: { $0.contains(p) }) else {
            hover = .none
            return
        }
        let vertical = !shift
        let zone = zones[i]
        let low = vertical ? zone.minX : zone.minY, high = vertical ? zone.maxX : zone.maxY
        // Snaps to the middle of the zone, and into line with other zones.
        let candidates = [(low + high) / 2]
            + Self.edges(of: zones, vertical: vertical, excluding: [i]).filter { $0 > low && $0 < high }
        let position = snapped(vertical ? p.x : p.y, vertical: vertical, to: candidates)
        if let result = ZoneEditing.split(zones, zone: i, at: position, vertical: vertical) {
            hover = .split(zone: i, at: position, vertical: vertical, result: result)
        } else {
            hover = .none
        }
    }

    /// Returns true if the zones were changed and are to be saved. Nothing
    /// is under the pointer in a layout that cannot be changed.
    mutating func mouseDown(at point: CGPoint, shift: Bool) -> Bool {
        pointer = point
        updateHover(at: point, shift: shift)
        switch hover {
        case .divider(let divider):
            drag = Drag(divider: divider, start: zones, position: divider.position)
            return false
        case .split(_, _, _, let result):
            commit(result)
            updateHover(at: point, shift: shift)
            return true
        case .none:
            return false
        }
    }

    mutating func mouseDragged(to point: CGPoint) {
        guard var current = drag else { return }
        let divider = current.divider
        let vertical = divider.vertical
        let p = unit(point)
        // Snaps to quarters, thirds and the middle, and into line with the
        // zones the line does not move.
        let candidates = Self.snapFractions
            + Self.edges(of: current.start, vertical: vertical, excluding: Set(divider.before + divider.after))
        let wanted = snapped(vertical ? p.x : p.y, vertical: vertical, to: candidates)
        let limits = ZoneEditing.limits(of: divider, in: current.start)
        current.position = min(max(wanted, limits.lowerBound), limits.upperBound)
        drag = current
        zones = ZoneEditing.move(divider, to: current.position, in: current.start)
    }

    /// Returns true if a line was being dragged, so the zones are to be saved.
    mutating func mouseUp(at point: CGPoint, shift: Bool) -> Bool {
        guard drag != nil else { return false }
        drag = nil
        commit(zones)
        pointer = point
        updateHover(at: point, shift: shift)
        return true
    }

    /// What a right-click at `point` offers: merging the zone there with each
    /// neighbour that shares a whole side with it, and deleting it.
    func choices(at point: CGPoint) -> [Choice] {
        guard editable else { return [] }
        let p = unit(point)
        guard let i = zones.firstIndex(where: { $0.contains(p) }) else { return [] }
        let merges = zones.indices.compactMap { j in
            ZoneEditing.side(of: j, from: i, in: zones).map { Choice.merge(i, with: j, $0) }
        }
        return merges + [.delete(i)]
    }

    /// Returns true if the zones were changed and are to be saved. A choice
    /// offered for other zones than these, which no longer fits, does nothing.
    mutating func apply(_ choice: Choice) -> Bool {
        guard editable else { return false }
        switch choice {
        case .merge(let i, let j, _):
            guard let merged = ZoneEditing.merge(zones, i, j) else { return false }
            commit(merged)
        case .delete(let i):
            guard zones.indices.contains(i) else { return false }
            var remaining = zones
            remaining.remove(at: i)
            commit(remaining)
        }
        return true
    }

    /// Takes the zones after a change, numbered in reading order.
    private mutating func commit(_ changed: [CGRect]) {
        hover = .none
        zones = changed.sorted { ($0.minY, $0.minX) < ($1.minY, $1.minX) }
    }

    // MARK: - What to draw

    /// Where the pointer turns into arrows, because a line there can be dragged.
    var cursorRects: [(rect: CGRect, cursor: Cursor)] {
        guard editable else { return [] }
        let reach = Self.grabReach
        var rects: [(rect: CGRect, cursor: Cursor)] = []
        for zone in zones {
            let r = viewRect(zone)
            for (edge, x) in [(zone.minX, r.minX), (zone.maxX, r.maxX)] where ZoneEditing.isInner(edge) {
                rects.append((CGRect(x: x - reach, y: r.minY, width: 2 * reach, height: r.height), .leftRight))
            }
            for (edge, y) in [(zone.minY, r.minY), (zone.maxY, r.maxY)] where ZoneEditing.isInner(edge) {
                rects.append((CGRect(x: r.minX, y: y - reach, width: r.width, height: 2 * reach), .upDown))
            }
        }
        return rects
    }

    /// The zone a click would split, which is drawn lit up.
    var litZone: Int? {
        if case .split(let zone, _, _, _) = hover { return zone }
        return nil
    }

    /// The line a click would split a zone with, in the view.
    var splitLine: (from: CGPoint, to: CGPoint)? {
        guard case .split(let i, let position, let vertical, _) = hover else { return nil }
        let zone = zones[i]
        return vertical
            ? line(vertical: true, at: position, from: zone.minY, to: zone.maxY)
            : line(vertical: false, at: position, from: zone.minX, to: zone.maxX)
    }

    /// The line being dragged, or the one a drag would pick up, in the view.
    var dividerLine: (from: CGPoint, to: CGPoint)? {
        if let drag {
            let span = drag.divider.span
            return line(vertical: drag.divider.vertical, at: drag.position, from: span.lowerBound, to: span.upperBound)
        }
        guard case .divider(let divider) = hover else { return nil }
        return line(vertical: divider.vertical, at: divider.position,
                    from: divider.span.lowerBound, to: divider.span.upperBound)
    }

    private func line(vertical: Bool, at position: CGFloat, from start: CGFloat, to end: CGFloat)
        -> (from: CGPoint, to: CGPoint) {
        let r = viewRect(vertical
            ? CGRect(x: position, y: start, width: 0, height: end - start)
            : CGRect(x: start, y: position, width: end - start, height: 0))
        return (CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY))
    }
}
