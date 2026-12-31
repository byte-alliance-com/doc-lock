// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Snap zone arithmetic with no dependency on the live system, so it can be
// tested against made-up displays (see Tests/main.swift). Screen positions are
// in global Core Graphics coordinates, like `Display`: y increases downwards.

import CoreGraphics
import Foundation

/// A way of dividing a display into zones that windows snap to.
struct ZoneLayout: Codable, Equatable {
    /// A preset's id is a fixed word; a layout someone made has a UUID.
    let id: String
    var name: String
    /// Each zone as fractions of the usable part of a display, from 0 to 1,
    /// with the origin at its top left. Zones may leave gaps, but never overlap.
    var zones: [CGRect]

    var isPreset: Bool { Self.presets.contains { $0.id == id } }

    /// Its name as it is shown: a preset's in the language Doc Lock is
    /// running in, any other as whoever made it wrote it.
    var title: String { isPreset ? say(name) : name }

    static let none = ZoneLayout(id: "none", name: Words.key("None"), zones: [])
    static let halves = grid(id: "halves", name: Words.key("Halves"), columns: [1, 1], rows: [1])
    static let thirds = grid(id: "thirds", name: Words.key("Thirds"), columns: [1, 1, 1], rows: [1])
    static let wideCenter = grid(id: "wideCenter", name: Words.key("Wide Center"), columns: [1, 2, 1], rows: [1])
    static let mainAndSide = grid(id: "mainAndSide", name: Words.key("Two-Thirds and One-Third"), columns: [2, 1], rows: [1])
    static let quarters = grid(id: "grid", name: Words.key("Grid (2 × 2)"), columns: [1, 1], rows: [1, 1])
    static let rows = grid(id: "rows", name: Words.key("Top and Bottom"), columns: [1], rows: [1, 1])

    static let presets = [none, halves, thirds, wideCenter, mainAndSide, quarters, rows]

    /// The layout a display gets until one is chosen for it: rows for a
    /// display turned on its side, thirds for an ultrawide, halves otherwise.
    static func suggested(for bounds: CGRect) -> ZoneLayout {
        if bounds.height > bounds.width { return rows }
        if bounds.width >= 2 * bounds.height { return thirds }
        return halves
    }

    /// Where a window that fills each zone goes: the zone, less the spacing
    /// around it. A side of a zone that is a side of the layout is set in by
    /// the margin. Any other is set in by half the gap, so that the zones
    /// either side of a line end up the gap apart. An odd gap cannot be
    /// halved on whole points, and then the zone after the line gives up the
    /// larger half.
    func frames(in frame: CGRect, spacing: ZoneSpacing) -> [CGRect] {
        let placed = zones(in: frame)
        return zones.indices.map { i in
            let x = Self.inset(from: placed[i].minX, to: placed[i].maxX, zones[i].minX, zones[i].maxX, by: spacing)
            let y = Self.inset(from: placed[i].minY, to: placed[i].maxY, zones[i].minY, zones[i].maxY, by: spacing)
            return CGRect(x: x.low, y: y.low, width: x.high - x.low, height: y.high - y.low)
        }
    }

    /// One stretch of a zone, from side to side or from top to bottom, set
    /// in at both ends. It runs from `low` to `high` in points, which are
    /// `first` and `last` as fractions of the layout: that is how each end
    /// is known for a side of the layout or not. Neither end is set in by
    /// more than a quarter of the stretch, so spacing never takes more than
    /// half of a zone.
    private static func inset(from low: CGFloat, to high: CGFloat, _ first: CGFloat, _ last: CGFloat,
                              by spacing: ZoneSpacing) -> (low: CGFloat, high: CGFloat) {
        let most = ((high - low) / 4).rounded(.down)
        let before = ZoneEditing.isInner(first) ? (spacing.gap / 2).rounded(.up) : spacing.margin
        let after = ZoneEditing.isInner(last) ? (spacing.gap / 2).rounded(.down) : spacing.margin
        return (low + min(before, most), high - min(after, most))
    }

    /// The zones inside `frame`, the part of a display that windows may use.
    /// Neighbouring zones share their edges exactly, on whole points.
    func zones(in frame: CGRect) -> [CGRect] {
        // Each zone's left and right edge, then each zone's top and bottom.
        let xs = Self.place(zones.flatMap { [$0.minX, $0.maxX] }, from: frame.minX, length: frame.width)
        let ys = Self.place(zones.flatMap { [$0.minY, $0.maxY] }, from: frame.minY, length: frame.height)
        return zones.indices.map { i in
            CGRect(x: xs[2 * i], y: ys[2 * i], width: xs[2 * i + 1] - xs[2 * i], height: ys[2 * i + 1] - ys[2 * i])
        }
    }

    /// Where each of `edges`, given as fractions, falls along a side that is
    /// `length` points long and starts at `start`: on a whole point, or at
    /// the very end of the side.
    ///
    /// An edge that two zones share can differ in its last bit from one zone
    /// to the other, depending on the sums each was arrived at by. Rounded
    /// each on its own, the two could land a point apart. So edges no
    /// further apart than `ZoneEditing.epsilon` count as one edge, and all
    /// fall where the first of them does.
    private static func place(_ edges: [CGFloat], from start: CGFloat, length: CGFloat) -> [CGFloat] {
        var placed = edges
        var first = -CGFloat.infinity, spot = start
        for i in edges.indices.sorted(by: { edges[$0] < edges[$1] }) {
            if ZoneEditing.below(first, edges[i]) {
                first = edges[i]
                // The sides of the layout are the sides of the frame, which
                // need not be on whole points.
                if !ZoneEditing.below(0, first) {
                    spot = start
                } else if !ZoneEditing.below(first, 1) {
                    spot = start + length
                } else {
                    spot = (start + length * first).rounded()
                }
            }
            placed[i] = spot
        }
        return placed
    }

    /// Columns and rows sized in the given proportions, listed row by row
    /// from the top left.
    static func grid(id: String, name: String, columns: [CGFloat], rows: [CGFloat]) -> ZoneLayout {
        func edges(_ weights: [CGFloat]) -> [CGFloat] {
            let total = weights.reduce(0, +)
            var sum: CGFloat = 0
            return [0] + weights.dropLast().map { sum += $0; return sum / total } + [1]
        }
        let xs = edges(columns), ys = edges(rows)
        var zones: [CGRect] = []
        for r in rows.indices {
            for c in columns.indices {
                zones.append(CGRect(x: xs[c], y: ys[r], width: xs[c + 1] - xs[c], height: ys[r + 1] - ys[r]))
            }
        }
        return ZoneLayout(id: id, name: name, zones: zones)
    }
}

extension ZoneLayout {
    /// Where a window goes that fills these zones of a display whose usable
    /// part is `frame`: from the first zone's frame to the last's, each set
    /// in from its own zone by the spacing. `zones` are in fractions, as a
    /// layout has them. With no zones there is nowhere to go, and the
    /// rectangle is the null one.
    static func frame(filling zones: [CGRect], in frame: CGRect, spacing: ZoneSpacing) -> CGRect {
        ZoneLayout(id: "", name: "", zones: zones).frames(in: frame, spacing: spacing).reduce(.null) { $0.union($1) }
    }
}

/// The space left around the windows in zones, in whole points.
struct ZoneSpacing: Equatable {
    /// The most either may be, which is as far as its slider in the
    /// Settings window goes.
    static let limit: CGFloat = 32
    static let none = ZoneSpacing()

    /// Between the windows in two zones that share a border.
    var gap: CGFloat = 0
    /// Between a window and the edge of the part of the display that
    /// windows may use.
    var margin: CGFloat = 0

    /// A number of points fit to be used as spacing: a whole number, from
    /// nothing up to the limit. Something that is not a number at all counts
    /// as nothing.
    static func sound(_ points: Double) -> CGFloat {
        guard points.isFinite else { return 0 }
        return min(max(CGFloat(points.rounded()), 0), limit)
    }
}

/// A display as the snapping sees it: where it is, and the part of it that
/// windows may use, which leaves out the menu bar and the Dock.
struct SnapScreen: Equatable {
    let uuid: String
    let bounds: CGRect
    let usable: CGRect
    /// The zones as the layout has them, in fractions of the usable part.
    let layout: [CGRect]
    /// Each zone on the display, edge to edge with its neighbours. This is
    /// what the pointer is matched against.
    let zones: [CGRect]
    /// Where a window that fills each zone goes: the zone less the spacing.
    let frames: [CGRect]

    init(uuid: String, bounds: CGRect, usable: CGRect, layout: ZoneLayout, spacing: ZoneSpacing = .none) {
        self.uuid = uuid
        self.bounds = bounds
        self.usable = usable
        self.layout = layout.zones
        zones = layout.zones(in: usable)
        frames = layout.frames(in: usable, spacing: spacing)
    }

    /// How far inside its zone each one is drawn, in points, so that
    /// neighbours can be told apart.
    static let outlineInset: CGFloat = 6

    /// What is drawn for each zone: the zone a little way in from its edges,
    /// or where a window would go, if spacing puts that further in still.
    var outlines: [CGRect] {
        zones.indices.map { Self.outline(of: frames[$0], within: zones[$0]) }
    }

    /// What is drawn for the place a window would go.
    func outline(of target: SnapTarget) -> CGRect {
        let covered = target.zones.dropFirst().reduce(zones[target.zones[0]]) { $0.union(zones[$1]) }
        return Self.outline(of: target.frame, within: covered)
    }

    private static func outline(of frame: CGRect, within zone: CGRect) -> CGRect {
        let inner = zone.insetBy(dx: outlineInset, dy: outlineInset).intersection(frame)
        // A zone too small to be drawn inside itself is drawn as it is.
        return inner.isNull ? frame : inner
    }
}

/// Where a window dropped at a point goes.
struct SnapTarget: Equatable {
    let screen: Int
    /// The zones it covers: one, or more when dropped on a border.
    let zones: [Int]
    /// The frame the window is given: the zones, less the spacing around them.
    let frame: CGRect
}

enum ZonePicker {
    /// How close to a border between zones, in points, a window has to be
    /// dropped to stretch across both.
    static let borderReach: CGFloat = 20

    /// The zone or zones a window dropped at `point` fills, on the display
    /// under the point. Within `borderReach` of more than one zone it fills
    /// the smallest rectangle around all of them, so a drop on the border of
    /// two zones spans both, and one where four meet spans all four.
    ///
    /// Over the menu bar or the Dock, where no zone reaches, the point counts
    /// as the nearest one that windows may use, so the zone below the menu
    /// bar or next to the Dock is the one filled.
    ///
    /// Nil if no display is under the point, or no zone is within reach of
    /// it: on a display with no zones, and in a gap where a zone was deleted.
    /// A window dropped there is left where it is.
    static func target(at point: CGPoint, on screens: [SnapScreen]) -> SnapTarget? {
        guard let s = screen(at: point, on: screens) else { return nil }
        let usable = screens[s].usable, zones = screens[s].zones, frames = screens[s].frames
        let inside = CGPoint(x: min(max(point.x, usable.minX), usable.maxX),
                             y: min(max(point.y, usable.minY), usable.maxY))
        let near = zones.indices.filter { distance(inside, zones[$0]) <= borderReach * borderReach }
        guard let first = near.first else { return nil }
        let frame = near.dropFirst().reduce(frames[first]) { $0.union(frames[$1]) }
        return SnapTarget(screen: s, zones: near, frame: frame)
    }

    /// Which of the displays a point is on.
    static func screen(at point: CGPoint, on screens: [SnapScreen]) -> Int? {
        screens.firstIndex { $0.bounds.contains(point) }
    }

    /// Squared distance from a point to a rectangle; zero inside it.
    private static func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        // A rectangle's maximum edges belong to its neighbour, as in `contains`.
        let dx = max(r.minX - p.x, 0, p.x - (r.maxX - 0.5))
        let dy = max(r.minY - p.y, 0, p.y - (r.maxY - 0.5))
        return dx * dx + dy * dy
    }
}

/// The changes the zone editor makes to a layout. All of them work in the
/// layout's own fractions, from 0 to 1.
enum ZoneEditing {
    /// No zone is made narrower or shorter than this.
    static let minimumSize: CGFloat = 0.05
    /// Fractions that ought to be equal seldom are to the last bit, after
    /// the sums they come from. A difference this small is taken for that.
    static let epsilon: CGFloat = 1e-6

    /// A line between zones that can be moved, with every zone whose edge is
    /// on it. Moving it widens the zones on one side as much as it narrows
    /// those on the other.
    struct Divider: Equatable {
        /// True for a line from top to bottom, which moves left and right.
        let vertical: Bool
        let position: CGFloat
        /// Zones on the left of, or above, the line.
        let before: [Int]
        /// Zones on the right of, or below, the line.
        let after: [Int]
        /// How far the line runs, across the axis it moves along.
        let span: ClosedRange<CGFloat>
    }

    // Edges along the axis a line moves in, and across it.
    private static func lo(_ r: CGRect, _ vertical: Bool) -> CGFloat { vertical ? r.minX : r.minY }
    private static func hi(_ r: CGRect, _ vertical: Bool) -> CGFloat { vertical ? r.maxX : r.maxY }
    private static func same(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < epsilon }

    /// Whether `a` is less than `b` by more than `epsilon`, and so really is
    /// less, whatever the sums behind the two were out by.
    static func below(_ a: CGFloat, _ b: CGFloat) -> Bool { a < b - epsilon }

    /// Whether an edge at this fraction is inside the layout, and so can be
    /// a line between zones. The sides of the layout are not.
    static func isInner(_ edge: CGFloat) -> Bool {
        below(0, edge) && below(edge, 1)
    }

    /// Whether a zone runs beside some of a line's length, `span`, and does
    /// not merely meet the end of it at a corner.
    private static func alongside(_ zone: CGRect, _ span: ClosedRange<CGFloat>, vertical: Bool) -> Bool {
        below(lo(zone, !vertical), span.upperBound) && below(span.lowerBound, hi(zone, !vertical))
    }

    /// Splits a zone in two with a line at `position`: from top to bottom if
    /// `vertical`, otherwise from side to side. Nil if either part would be
    /// too small, or there is no such zone. The two parts take the zone's
    /// place in the list.
    static func split(_ zones: [CGRect], zone index: Int, at position: CGFloat, vertical: Bool) -> [CGRect]? {
        guard zones.indices.contains(index) else { return nil }
        let z = zones[index]
        guard !below(position - lo(z, vertical), minimumSize),
              !below(hi(z, vertical) - position, minimumSize) else { return nil }
        let first, second: CGRect
        if vertical {
            first = CGRect(x: z.minX, y: z.minY, width: position - z.minX, height: z.height)
            second = CGRect(x: position, y: z.minY, width: z.maxX - position, height: z.height)
        } else {
            first = CGRect(x: z.minX, y: z.minY, width: z.width, height: position - z.minY)
            second = CGRect(x: z.minX, y: position, width: z.width, height: z.maxY - position)
        }
        var result = zones
        result.replaceSubrange(index...index, with: [first, second])
        return result
    }

    /// The line between zones nearest `point`, if one is within `reach` of it.
    /// The outer edges of the layout are not lines between zones.
    static func divider(near point: CGPoint, in zones: [CGRect], reach: CGSize) -> Divider? {
        var best: (distance: CGFloat, vertical: Bool, position: CGFloat, seed: Int)?
        for (i, z) in zones.enumerated() {
            for vertical in [true, false] {
                let along = vertical ? point.x : point.y
                let across = vertical ? point.y : point.x
                let limit = vertical ? reach.width : reach.height
                guard across >= lo(z, !vertical), across <= hi(z, !vertical) else { continue }
                for edge in [lo(z, vertical), hi(z, vertical)] where isInner(edge) {
                    let d = abs(along - edge)
                    if d <= limit, d < (best?.distance ?? .infinity) {
                        best = (d, vertical, edge, i)
                    }
                }
            }
        }
        guard let best else { return nil }
        return divider(vertical: best.vertical, at: best.position, from: best.seed, in: zones)
    }

    /// The whole line through one zone's edge: every zone whose edge lies on
    /// it and that overlaps the zones already found along its length. Zones
    /// that only meet the line at a corner are left out, so in a grid each
    /// row's part of a line moves on its own.
    private static func divider(vertical: Bool, at position: CGFloat, from seed: Int, in zones: [CGRect]) -> Divider {
        let touching = zones.indices.filter {
            same(lo(zones[$0], vertical), position) || same(hi(zones[$0], vertical), position)
        }
        var span = lo(zones[seed], !vertical)...hi(zones[seed], !vertical)
        var members: Set<Int> = [seed]
        var grew = true
        while grew {
            grew = false
            for i in touching where !members.contains(i) && alongside(zones[i], span, vertical: vertical) {
                members.insert(i)
                span = min(span.lowerBound, lo(zones[i], !vertical))...max(span.upperBound, hi(zones[i], !vertical))
                grew = true
            }
        }
        let sorted = members.sorted()
        return Divider(vertical: vertical, position: position,
                       before: sorted.filter { same(hi(zones[$0], vertical), position) },
                       after: sorted.filter { same(lo(zones[$0], vertical), position) },
                       span: span)
    }

    /// Whether a line is one between these zones, and not left over from
    /// zones there were more of.
    private static func belongs(_ divider: Divider, to zones: [CGRect]) -> Bool {
        (divider.before + divider.after).allSatisfy(zones.indices.contains)
    }

    /// How far a line can go before a zone it moves gets too small or runs
    /// into another zone. A line that is not between these zones stays put.
    static func limits(of divider: Divider, in zones: [CGRect]) -> ClosedRange<CGFloat> {
        guard belongs(divider, to: zones) else { return divider.position...divider.position }
        let v = divider.vertical
        var lower: CGFloat = 0, upper: CGFloat = 1
        for i in divider.before { lower = max(lower, lo(zones[i], v) + minimumSize) }
        for i in divider.after { upper = min(upper, hi(zones[i], v) - minimumSize) }
        // The zones the line does not move are in its way if they are beside
        // it: those before it from below, those after it from above.
        let members = Set(divider.before + divider.after)
        for (i, z) in zones.enumerated() where !members.contains(i) && alongside(z, divider.span, vertical: v) {
            if !below(divider.position, hi(z, v)) { lower = max(lower, hi(z, v)) }
            if !below(lo(z, v), divider.position) { upper = min(upper, lo(z, v)) }
        }
        return lower <= upper ? lower...upper : divider.position...divider.position
    }

    /// The zones with `divider` moved as near to `position` as its limits
    /// allow. A line that is not between these zones moves nothing.
    static func move(_ divider: Divider, to position: CGFloat, in zones: [CGRect]) -> [CGRect] {
        guard belongs(divider, to: zones) else { return zones }
        let range = limits(of: divider, in: zones)
        let p = min(max(position, range.lowerBound), range.upperBound)
        var result = zones
        for i in divider.before {
            let z = zones[i]
            result[i] = divider.vertical
                ? CGRect(x: z.minX, y: z.minY, width: p - z.minX, height: z.height)
                : CGRect(x: z.minX, y: z.minY, width: z.width, height: p - z.minY)
        }
        for i in divider.after {
            let z = zones[i]
            result[i] = divider.vertical
                ? CGRect(x: p, y: z.minY, width: z.maxX - p, height: z.height)
                : CGRect(x: z.minX, y: p, width: z.width, height: z.maxY - p)
        }
        return result
    }

    /// Where one zone lies from another it could merge with.
    enum Side { case left, right, above, below }

    /// The side of zone `a` that zone `b` sits along, if they share the whole
    /// of that side, which is when the two together make a rectangle. Nil
    /// also if either is no zone at all, or they are one and the same.
    static func side(of b: Int, from a: Int, in zones: [CGRect]) -> Side? {
        guard a != b, zones.indices.contains(a), zones.indices.contains(b) else { return nil }
        let p = zones[a], q = zones[b]
        if same(p.minY, q.minY), same(p.maxY, q.maxY) {
            if same(p.maxX, q.minX) { return .right }
            if same(q.maxX, p.minX) { return .left }
        }
        if same(p.minX, q.minX), same(p.maxX, q.maxX) {
            if same(p.maxY, q.minY) { return .below }
            if same(q.maxY, p.minY) { return .above }
        }
        return nil
    }

    /// Turns two zones into one, in the place of the first. Nil unless
    /// together they make a rectangle.
    static func merge(_ zones: [CGRect], _ a: Int, _ b: Int) -> [CGRect]? {
        guard side(of: b, from: a, in: zones) != nil else { return nil }
        var result = zones
        result[a] = zones[a].union(zones[b])
        result.remove(at: b)
        return result
    }
}
