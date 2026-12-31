// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for the zone editor: what its canvas does with the mouse, and what
// its window does with displays and layouts, with no window in sight.

import CoreGraphics
import Foundation

func runEditorTests() {
    typealias Canvas = ZoneCanvasModel
    let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
    let halves = ZoneLayout.halves.zones, rows = ZoneLayout.rows.zones
    let wide = CGSize(width: 16, height: 10)

    // A 16:10 display in a view it fits exactly, two points in from each
    // edge, so a fraction of the display is easy to turn into a point.
    let viewSize = CGSize(width: 404, height: 254)
    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 2 + 400 * x, y: 2 + 250 * y) }
    func canvas(_ zones: [CGRect], editable: Bool = true) -> Canvas {
        var model = Canvas()
        model.viewSize = viewSize
        model.show(zones, editable: editable, screenSize: wide)
        return model
    }
    func near(_ a: [CGRect], _ b: [CGRect]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy {
            abs($0.minX - $1.minX) < 1e-9 && abs($0.minY - $1.minY) < 1e-9
                && abs($0.width - $1.width) < 1e-9 && abs($0.height - $1.height) < 1e-9
        }
    }

    // MARK: Where things are drawn

    do {
        var model = Canvas()
        expect(model.screenRect == .zero, "a view with no size draws no display")
        model.viewSize = CGSize(width: 4, height: 100)
        expect(model.screenRect == .zero, "nor does one too narrow")
        model.viewSize = CGSize(width: 100, height: 4)
        expect(model.screenRect == .zero, "or too short")
        model.viewSize = viewSize
        expect(model.screenRect == CGRect(x: 2, y: 2, width: 400, height: 250), "a 16:10 display fills a 16:10 view: \(model.screenRect)")
        expect(!model.editable && model.zones.isEmpty && model.screenSize == wide, "a new canvas shows nothing to edit")

        model.show(halves, editable: true, screenSize: CGSize(width: 10, height: 16))
        expect(model.screenRect == CGRect(x: 124, y: 2, width: 156, height: 250), "a display on its side is drawn in the middle: \(model.screenRect)")
        // A view narrower than the display's shape: the width is what limits it.
        model.viewSize = CGSize(width: 204, height: 404)
        model.show(halves, editable: true, screenSize: wide)
        expect(model.screenRect == CGRect(x: 2, y: 140, width: 200, height: 125), "a wide display in a tall view is as wide as fits: \(model.screenRect)")
        model.viewSize = viewSize
        model.show(halves, editable: true, screenSize: .zero)
        expect(model.screenRect.width == 0 && model.screenRect.height == 0, "a display with no size is drawn with none")
        expect(model.unit(CGPoint(x: 300, y: 300)).x.isFinite, "and nothing is divided by it")

        model.show(halves, editable: true, screenSize: wide)
        expect(model.unit(at(0.25, 0.5)) == CGPoint(x: 0.25, y: 0.5), "a point in the view is a fraction of the display")
        expect(model.viewRect(halves[1]) == CGRect(x: 202, y: 2, width: 200, height: 250), "and a zone is a rectangle in the view")
        expect(model == model, "a canvas is equal to itself")
    }

    // MARK: A layout that cannot be changed

    do {
        var model = canvas(halves, editable: false)
        model.pointerMoved(to: at(0.3, 0.5), shift: false)
        expect(model.hover == .none, "a preset shows no preview")
        expect(!model.mouseDown(at: at(0.3, 0.5), shift: false) && model.zones == halves, "a click does not split it")
        model.pointerMoved(to: at(0.5, 0.5), shift: false)
        expect(!model.mouseDown(at: at(0.5, 0.5), shift: false) && model.drag == nil, "its lines cannot be picked up")
        model.mouseDragged(to: at(0.3, 0.5))
        expect(!model.mouseUp(at: at(0.3, 0.5), shift: false) && model.zones == halves, "or dragged")
        expect(model.choices(at: at(0.3, 0.5)).isEmpty, "a right-click offers nothing")
        expect(!model.apply(.merge(0, with: 1, .right)) && !model.apply(.delete(0)) && model.zones == halves,
               "and a choice offered for another layout does nothing to it")
        expect(model.cursorRects.isEmpty, "and the pointer does not change over its lines")
        expect(model.litZone == nil && model.splitLine == nil && model.dividerLine == nil, "nothing is lit or lined")
    }

    // MARK: Splitting

    do {
        var model = canvas([whole])
        model.shiftChanged(true)
        expect(model.hover == .none, "Shift alone shows nothing while the pointer is elsewhere")

        model.pointerMoved(to: at(0.3, 0.5), shift: false)
        let twoParts = [CGRect(x: 0, y: 0, width: 0.3, height: 1), CGRect(x: 0.3, y: 0, width: 0.7, height: 1)]
        expect(model.hover == .split(zone: 0, at: 0.3, vertical: true, result: twoParts), "a click would split the zone side by side: \(model.hover)")
        expect(model.litZone == 0, "the zone is lit")
        expect(model.splitLine?.from == CGPoint(x: 122, y: 2) && model.splitLine?.to == CGPoint(x: 122, y: 252),
               "with a line where it would be split: \(String(describing: model.splitLine))")
        expect(model.dividerLine == nil, "which is not a line to drag")

        model.pointerMoved(to: at(0.2504, 0.5), shift: false)
        expect(model.hover == .split(zone: 0, at: 0.25, vertical: true, result: ZoneEditing.split([whole], zone: 0, at: 0.25, vertical: true)!),
               "away from anything to snap to, the line goes to the nearest thousandth: \(model.hover)")
        model.pointerMoved(to: at(0.49, 0.5), shift: false)
        expect(model.hover == .split(zone: 0, at: 0.5, vertical: true, result: halves), "near the middle it snaps there")

        // Shift turns the split the other way, also while the mouse is still.
        model.shiftChanged(true)
        expect(model.hover == .split(zone: 0, at: 0.5, vertical: false, result: rows), "Shift splits top and bottom")
        expect(model.splitLine?.from == CGPoint(x: 2, y: 127) && model.splitLine?.to == CGPoint(x: 402, y: 127),
               "with a line from side to side: \(String(describing: model.splitLine))")
        model.shiftChanged(false)
        expect(model.hover == .split(zone: 0, at: 0.5, vertical: true, result: halves), "and letting go turns it back")

        // Too near the edge for both parts to be big enough.
        model.pointerMoved(to: at(0.02, 0.5), shift: false)
        expect(model.hover == .none && model.litZone == nil && model.splitLine == nil, "a split that would leave a sliver is not offered")
        expect(!model.mouseDown(at: at(0.02, 0.5), shift: false) && model.zones == [whole], "and a click there does nothing")
        // Off the display.
        model.pointerMoved(to: CGPoint(x: 0, y: 0), shift: false)
        expect(model.hover == .none, "nothing is offered off the display")

        model.pointerMoved(to: at(0.3, 0.5), shift: false)
        model.pointerLeft()
        expect(model.hover == .none, "the preview goes when the pointer leaves")
        model.shiftChanged(true)
        expect(model.hover == .none, "and Shift does not bring it back")

        // The click.
        expect(model.mouseDown(at: at(0.49, 0.5), shift: false), "a click splits the zone, which is to be saved")
        expect(model.zones == halves, "into halves")
        expect(!model.mouseUp(at: at(0.49, 0.5), shift: false), "and letting go changes nothing more")
    }

    // The line is drawn over the zone it would split, wherever that is, and
    // snaps to the middle of that zone.
    do {
        var model = canvas(rows)
        model.pointerMoved(to: at(0.3, 0.75), shift: false)
        expect(model.litZone == 1 && model.splitLine?.from == CGPoint(x: 122, y: 127) && model.splitLine?.to == CGPoint(x: 122, y: 252),
               "a line down the bottom row runs from its top to the bottom: \(String(describing: model.splitLine))")
        model.show(halves, editable: true, screenSize: wide)
        model.pointerMoved(to: at(0.75, 0.3), shift: true)
        expect(model.litZone == 1 && model.splitLine?.from == CGPoint(x: 202, y: 77) && model.splitLine?.to == CGPoint(x: 402, y: 77),
               "a line across the right half runs from its left to the right: \(String(describing: model.splitLine))")

        model.pointerMoved(to: at(0.75, 0.49), shift: true)
        expect(model.hover == .split(zone: 1, at: 0.5, vertical: false, result: ZoneEditing.split(halves, zone: 1, at: 0.5, vertical: false)!),
               "across the right half the middle is halfway down: \(model.hover)")
        model.pointerMoved(to: at(0.26, 0.5), shift: false)
        expect(model.hover == .split(zone: 0, at: 0.25, vertical: true, result: ZoneEditing.split(halves, zone: 0, at: 0.25, vertical: true)!),
               "down the left half the middle is a quarter of the way along: \(model.hover)")
        model.pointerMoved(to: at(0.76, 0.5), shift: false)
        expect(model.hover == .split(zone: 1, at: 0.75, vertical: true, result: ZoneEditing.split(halves, zone: 1, at: 0.75, vertical: true)!),
               "and down the right half three quarters: \(model.hover)")
    }

    // How near is near enough to snap is counted in points, and the display
    // drawn here is 400 points wide and 250 high. So eight points are more of
    // the way down than they are of the way across.
    do {
        var model = canvas([whole])
        func splitAt() -> CGFloat? {
            if case .split(_, let position, _, _) = model.hover { return position }
            return nil
        }
        model.pointerMoved(to: at(0.5, 0.472), shift: true)
        expect(splitAt() == 0.5, "seven points above the middle a line across snaps to it: \(String(describing: splitAt()))")
        model.pointerMoved(to: at(0.472, 0.5), shift: false)
        expect(splitAt().map { abs($0 - 0.472) < 1e-9 } == true, "eleven points left of the middle a line down does not: \(String(describing: splitAt()))")
    }

    // A line across falls into line with the zones beside it.
    do {
        var model = canvas([CGRect(x: 0, y: 0, width: 0.5, height: 0.3), CGRect(x: 0.5, y: 0, width: 0.5, height: 1),
                            CGRect(x: 0, y: 0.3, width: 0.5, height: 0.7)])
        model.pointerMoved(to: at(0.75, 0.31), shift: true)
        if case .split(let zone, let position, let vertical, _) = model.hover {
            expect(zone == 1 && !vertical && position == 0.3, "a line across the right snaps into line with the one on the left: \(position)")
        } else {
            expect(false, "the right-hand zone should be offered a split: \(model.hover)")
        }
    }

    // Exactly eight points away is near enough, and of two places as near as
    // each other the middle of the zone is the one snapped to.
    do {
        var model = Canvas()
        model.viewSize = CGSize(width: 68, height: 68)
        model.show([CGRect(x: 0, y: 0, width: 1, height: 0.5), CGRect(x: 0, y: 0.5, width: 0.25, height: 0.5),
                    CGRect(x: 0.25, y: 0.5, width: 0.75, height: 0.5)], editable: true, screenSize: CGSize(width: 10, height: 10))
        expect(model.screenRect == CGRect(x: 2, y: 2, width: 64, height: 64), "a square display, 64 points across")
        // Three eighths of the way along: eight points from the middle, and
        // eight from the line below.
        model.pointerMoved(to: CGPoint(x: 26, y: 18), shift: false)
        if case .split(let zone, let position, true, _) = model.hover {
            expect(zone == 0 && position == 0.5, "the line snaps to the middle: \(position)")
        } else {
            expect(false, "the top zone should be offered a split: \(model.hover)")
        }
        model.pointerMoved(to: CGPoint(x: 25, y: 18), shift: false)
        if case .split(_, let position, true, _) = model.hover {
            expect(position == 0.25, "a point nearer the line below, it snaps into line with that: \(position)")
        } else {
            expect(false, "the top zone should be offered a split: \(model.hover)")
        }
    }

    // The parts take their places in reading order.
    do {
        var model = canvas(halves)
        expect(model.mouseDown(at: at(0.25, 0.49), shift: true), "a Shift-click splits the left half top and bottom")
        expect(model.zones == [CGRect(x: 0, y: 0, width: 0.5, height: 0.5), halves[1],
                               CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)],
               "and the zones are numbered across, then down: \(model.zones)")
    }

    // A split falls into line with the other zones.
    do {
        var model = canvas([CGRect(x: 0, y: 0, width: 0.3, height: 0.5), CGRect(x: 0.3, y: 0, width: 0.7, height: 0.5),
                            CGRect(x: 0, y: 0.5, width: 1, height: 0.5)])
        model.pointerMoved(to: at(0.31, 0.75), shift: false)
        if case .split(let zone, let position, let vertical, _) = model.hover {
            expect(zone == 2 && vertical && abs(position - 0.3) < 1e-9, "a split snaps into line with the zones above: \(position)")
        } else {
            expect(false, "the bottom zone should be offered a split: \(model.hover)")
        }
        // Edges of other zones outside this one are nothing to snap to.
        model.pointerMoved(to: at(0.1, 0.25), shift: false)
        if case .split(_, let position, _, _) = model.hover {
            expect(abs(position - 0.1) < 1e-9, "edges beyond the zone do not attract the line: \(position)")
        } else {
            expect(false, "the first zone should be offered a split: \(model.hover)")
        }
    }

    // In a view so small that the edge of the zone itself is within snapping
    // distance, a split still goes where the pointer is: the zone's own
    // edges, which its neighbours share, are nothing to snap to.
    do {
        var model = Canvas()
        model.viewSize = CGSize(width: 104, height: 104)
        model.show(halves, editable: true, screenSize: CGSize(width: 10, height: 10))
        expect(model.screenRect == CGRect(x: 2, y: 2, width: 100, height: 100), "a square display, a hundred points across")
        for (x, zone) in [(0.57, 1), (0.43, 0)] as [(CGFloat, Int)] {
            model.pointerMoved(to: CGPoint(x: 2 + 100 * x, y: 52), shift: false)
            if case .split(let index, let position, true, _) = model.hover {
                expect(index == zone && position == x, "the split is offered where the pointer is: \(position)")
            } else {
                expect(false, "a split should be offered seven points from the line between the halves: \(model.hover)")
            }
        }
        // The same from top to bottom.
        model.show(rows, editable: true, screenSize: CGSize(width: 10, height: 10))
        for (y, zone) in [(0.57, 1), (0.43, 0)] as [(CGFloat, Int)] {
            model.pointerMoved(to: CGPoint(x: 52, y: 2 + 100 * y), shift: true)
            if case .split(let index, let position, false, _) = model.hover {
                expect(index == zone && position == y, "and so with Shift, between rows: \(position)")
            } else {
                expect(false, "a split should be offered seven points from the line between the rows: \(model.hover)")
            }
        }
    }

    // MARK: Moving a line

    do {
        var model = canvas(halves)
        model.pointerMoved(to: at(0.5, 0.5), shift: false)
        let line = ZoneEditing.Divider(vertical: true, position: 0.5, before: [0], after: [1], span: 0...1)
        expect(model.hover == .divider(line), "over the line between zones it can be dragged: \(model.hover)")
        expect(model.litZone == nil && model.splitLine == nil, "which is no split")
        expect(model.dividerLine?.from == CGPoint(x: 202, y: 2) && model.dividerLine?.to == CGPoint(x: 202, y: 252),
               "the line is drawn: \(String(describing: model.dividerLine))")

        expect(!model.mouseDown(at: at(0.5, 0.5), shift: false), "picking a line up saves nothing yet")
        expect(model.drag == Canvas.Drag(divider: line, start: halves, position: 0.5), "but begins a drag")

        model.mouseDragged(to: at(0.34, 0.5))
        expect(model.drag.map { abs($0.position - 1.0 / 3) < 1e-9 } == true, "near a third the line snaps to it")
        expect(near(model.zones, [CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1), CGRect(x: 1.0 / 3, y: 0, width: 2.0 / 3, height: 1)]),
               "and the zones follow: \(model.zones)")
        expect(model.dividerLine.map { abs($0.from.x - (2 + 400.0 / 3)) < 1e-6 && $0.to.y == 252 } == true, "as does the line drawn")

        // While dragging nothing else is previewed.
        model.pointerMoved(to: at(0.8, 0.5), shift: false)
        model.pointerLeft()
        expect(model.hover == .divider(line), "nothing else is offered in the middle of a drag")

        model.mouseDragged(to: at(0.66, 0.5))
        expect(model.drag?.position == 2.0 / 3, "near two thirds it snaps to that: \(String(describing: model.drag?.position))")
        model.mouseDragged(to: at(0.412, 0.5))
        expect(model.drag?.position == 0.412, "away from anything to snap to, the line follows the pointer")
        model.mouseDragged(to: at(0.01, 0.5))
        expect(model.drag?.position == 0.05, "a line stops before a zone gets too small")
        model.mouseDragged(to: at(1.5, 0.5))
        expect(model.drag?.position == 0.95, "at either end")
        model.mouseDragged(to: at(0.7501, 0.5))

        expect(model.mouseUp(at: at(0.9, 0.5), shift: false), "letting go saves the zones")
        expect(model.zones == [CGRect(x: 0, y: 0, width: 0.75, height: 1), CGRect(x: 0.75, y: 0, width: 0.25, height: 1)],
               "where the line was left: \(model.zones)")
        expect(model.drag == nil, "and ends the drag")
        expect(model.litZone == 1, "the pointer is now over a zone it could split")

        model.mouseDragged(to: at(0.2, 0.5))
        expect(model.zones[0].width == 0.75, "moving the mouse with no line picked up changes nothing")
        expect(!model.mouseUp(at: at(0.2, 0.5), shift: false), "and there is nothing to save")
    }

    // A line from side to side, and showing another layout in the middle of a drag.
    do {
        var model = canvas(rows)
        model.pointerMoved(to: at(0.5, 0.51), shift: false)
        _ = model.mouseDown(at: at(0.5, 0.51), shift: false)
        expect(model.drag?.divider.vertical == false, "the line between rows moves up and down")
        expect(model.dividerLine?.from == CGPoint(x: 2, y: 127) && model.dividerLine?.to == CGPoint(x: 402, y: 127),
               "and is drawn from side to side: \(String(describing: model.dividerLine))")
        model.mouseDragged(to: at(0.5, 0.26))
        expect(model.drag?.position == 0.25, "near a quarter it snaps to it")
        expect(model.zones == [CGRect(x: 0, y: 0, width: 1, height: 0.25), CGRect(x: 0, y: 0.25, width: 1, height: 0.75)],
               "and the rows follow: \(model.zones)")

        model.show(halves, editable: true, screenSize: wide)
        expect(model.drag == nil && model.hover == .none && model.zones == halves, "showing another layout drops the drag")
    }

    // One row's part of a line is drawn along that row only.
    do {
        var model = canvas(ZoneLayout.quarters.zones)
        model.pointerMoved(to: at(0.5, 0.75), shift: false)
        expect(model.dividerLine?.from == CGPoint(x: 202, y: 127) && model.dividerLine?.to == CGPoint(x: 202, y: 252),
               "the lower part of the line down the middle: \(String(describing: model.dividerLine))")
        model.pointerMoved(to: at(0.75, 0.5), shift: false)
        expect(model.dividerLine?.from == CGPoint(x: 202, y: 127) && model.dividerLine?.to == CGPoint(x: 402, y: 127),
               "the right-hand part of the line across: \(String(describing: model.dividerLine))")
        _ = model.mouseDown(at: at(0.75, 0.5), shift: false)
        model.mouseDragged(to: at(0.75, 0.6))
        expect(model.dividerLine?.from == CGPoint(x: 202, y: 152) && model.dividerLine?.to == CGPoint(x: 402, y: 152),
               "and so it is while it is dragged: \(String(describing: model.dividerLine))")
    }

    // A line falls into line with the zones it does not move.
    do {
        var model = canvas([CGRect(x: 0, y: 0, width: 0.4, height: 0.5), CGRect(x: 0.4, y: 0, width: 0.6, height: 0.5),
                            CGRect(x: 0, y: 0.5, width: 0.62, height: 0.5), CGRect(x: 0.62, y: 0.5, width: 0.38, height: 0.5)])
        model.pointerMoved(to: at(0.62, 0.75), shift: false)
        _ = model.mouseDown(at: at(0.62, 0.75), shift: false)
        expect(model.drag?.divider.before == [2] && model.drag?.divider.after == [3], "only the bottom row's line is picked up")
        model.mouseDragged(to: at(0.41, 0.75))
        expect(model.drag?.position == 0.4, "and snaps into line with the row above: \(String(describing: model.drag?.position))")
    }

    // MARK: Where the pointer turns into arrows

    do {
        let line = CGRect(x: 197, y: 2, width: 10, height: 250)
        let rects = canvas(halves).cursorRects
        expect(rects.count == 2 && rects.allSatisfy { $0.rect == line && $0.cursor == .leftRight },
               "the line between halves is grabbed from either side: \(rects)")
        let across = CGRect(x: 2, y: 122, width: 400, height: 10)
        let rowRects = canvas(rows).cursorRects
        expect(rowRects.count == 2 && rowRects.allSatisfy { $0.rect == across && $0.cursor == .upDown },
               "the line between rows from above and below: \(rowRects)")
        let grid = canvas(ZoneLayout.quarters.zones).cursorRects
        expect(grid.filter { $0.cursor == .leftRight }.count == 4 && grid.filter { $0.cursor == .upDown }.count == 4,
               "in a grid every zone has two lines")
        expect(canvas([whole]).cursorRects.isEmpty, "a single zone has no lines")
    }

    // MARK: Merging and deleting

    do {
        typealias Choice = Canvas.Choice
        var model = canvas(halves)
        expect(model.choices(at: at(0.25, 0.5)) == [.merge(0, with: 1, .right), .delete(0)], "the left half can merge to the right")
        expect(model.choices(at: at(0.75, 0.5)) == [.merge(1, with: 0, .left), .delete(1)], "the right half to the left")
        expect(model.choices(at: CGPoint(x: 0, y: 0)).isEmpty, "off the display nothing is offered")
        let rowModel = canvas(rows)
        expect(rowModel.choices(at: at(0.5, 0.25)) == [.merge(0, with: 1, .below), .delete(0)], "the top row can merge downwards")
        expect(rowModel.choices(at: at(0.5, 0.75)) == [.merge(1, with: 0, .above), .delete(1)], "the bottom row upwards")
        expect([Choice.merge(0, with: 1, .left), .merge(0, with: 1, .right), .merge(0, with: 1, .above),
                .merge(0, with: 1, .below), .delete(0)].map(\.title)
                == ["Merge with Zone on the Left", "Merge with Zone on the Right", "Merge with Zone Above",
                    "Merge with Zone Below", "Delete Zone"], "each choice says what it does")

        // A zone that shares only part of a side has nothing to merge with.
        let uneven = [CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                      CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)]
        var unevenModel = canvas(uneven)
        expect(unevenModel.choices(at: at(0.25, 0.5)) == [.delete(0)], "a zone beside two can only be deleted")
        expect(!unevenModel.apply(.merge(0, with: 1, .right)) && unevenModel.zones == uneven,
               "zones that make no rectangle together are not merged")
        expect(!unevenModel.apply(.merge(0, with: 9, .right)) && !unevenModel.apply(.merge(9, with: 0, .left)),
               "nor is a zone that is no longer there")
        expect(!unevenModel.apply(.delete(3)) && unevenModel.zones == uneven, "or deleted")
        expect(unevenModel.apply(.merge(2, with: 1, .above)), "the two on the right do merge")
        expect(unevenModel.zones == halves, "in reading order: \(unevenModel.zones)")

        model.pointerMoved(to: at(0.25, 0.5), shift: false)
        expect(model.apply(.merge(0, with: 1, .right)) && model.zones == [whole], "merging the halves leaves one zone")
        expect(model.hover == .none, "and no preview of what was there before")
        expect(model.choices(at: at(0.5, 0.5)) == [.delete(0)], "a lone zone can only be deleted")
        expect(model.apply(.delete(0)) && model.zones.isEmpty, "which leaves none")
        expect(model.choices(at: at(0.5, 0.5)).isEmpty, "and nothing to right-click")
        model.pointerMoved(to: at(0.5, 0.5), shift: false)
        expect(model.hover == .none, "or to split")
    }

    // MARK: The editor's window

    do {
        let store = ZoneLayoutStore(defaults: scratchDefaults())
        let presets = ZoneLayout.presets
        let main = EditorScreen(uuid: "a", name: "Main", bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                usable: CGSize(width: 1920, height: 1055))
        let tall = EditorScreen(uuid: "b", name: "Tall", bounds: CGRect(x: 1920, y: 0, width: 1080, height: 1920),
                                usable: CGSize(width: 1080, height: 1920))
        let row = { (layout: ZoneLayout) in presets.firstIndex(of: layout)! }

        // With no display there is nothing to choose a layout for.
        let model = ZoneEditorModel(store: store)
        expect(model.layouts == presets && model.screens.isEmpty, "the editor lists the layouts")
        expect(model.screen == nil && model.screenIndex == nil && model.selectedRow == nil && model.layout == nil,
               "with no display nothing is selected")
        expect(!model.canEdit && model.hint == ZoneEditorModel.presetHint, "and nothing can be changed")
        expect(!model.canAdd, "nor copied")
        expect(model.canvasSize == ZoneEditorModel.fallbackSize, "the canvas keeps a shape all the same")
        model.select(row: 2)
        model.addCopy()
        model.deleteLayout()
        model.rename(to: "Nothing")
        model.resetZones()
        model.chooseScreen(at: 0)
        expect(store.custom.isEmpty && model.layouts == presets && model.screen == nil, "and nothing happens")

        // Displays.
        model.setScreens([main, tall])
        expect(model.screen == main && model.screenIndex == 0, "the editor opens on the first display")
        expect(model.selectedRow == row(.halves) && model.layout == .halves, "showing the layout suggested for it")
        expect(model.canvasSize == main.usable, "in its shape")
        model.setScreens([main, tall], preferring: "b")
        expect(model.screen == tall && model.selectedRow == row(.rows), "or on the display asked for, with its own layout")
        model.setScreens([main, tall])
        expect(model.screen == tall, "and stays there when the displays are read again")
        model.setScreens([main, tall], preferring: "no such display")
        expect(model.screen == tall, "also when asked for one that is not connected")
        model.setScreens([main])
        expect(model.screen == main, "a display that goes away gives way to the first")
        model.setScreens([])
        expect(model.screen == nil && model.selectedRow == nil, "and with none left nothing is selected")
        model.setScreens([main, tall])
        model.chooseScreen(at: 1)
        expect(model.screen == tall && model.screenIndex == 1, "a display can be picked")
        model.chooseScreen(at: 2)
        model.chooseScreen(at: -1)
        expect(model.screen == tall, "but not one that is not listed")
        model.chooseScreen(at: 0)

        // Each display has a layout of its own.
        model.select(row: row(.thirds))
        expect(store.layout(forDisplay: "a", bounds: main.bounds) == .thirds && model.layout == .thirds,
               "choosing a layout puts it to use on the display")
        expect(store.layout(forDisplay: "b", bounds: tall.bounds) == .rows, "and on that display only")
        model.select(row: 99)
        model.select(row: -1)
        expect(model.layout == .thirds, "a row that is not there selects nothing")

        // A copy to edit.
        expect(model.canAdd, "a layout that is shown can be copied")
        model.addCopy()
        expect(store.custom.count == 1 && model.layouts.count == presets.count + 1, "a copy is made")
        expect(model.selectedRow == presets.count && model.layout?.zones == ZoneLayout.thirds.zones, "and put to use")
        expect(model.canEdit && model.hint == ZoneEditorModel.customHint, "it can be changed")
        model.rename(to: "  Coding \t")
        expect(model.layout?.name == "Coding" && store.custom.first?.name == "Coding", "its name is tidied and saved")
        model.rename(to: "   ")
        expect(model.layout?.name == ZoneEditorModel.unnamed, "a layout always has a name")
        model.rename(to: " " + String(repeating: "long ", count: 30))
        expect(model.layout?.name == String(String(repeating: "long ", count: 30).prefix(100)) && store.custom.first?.name.count == 100,
               "and one of a hundred characters at most: \(model.layout?.name.count ?? 0)")
        model.setZones(ZoneLayout.quarters.zones)
        expect(model.layout?.zones == ZoneLayout.quarters.zones && store.custom.first?.zones == ZoneLayout.quarters.zones,
               "its zones are saved as they change")
        model.resetZones()
        expect(model.layout?.zones == [whole], "and it can be started over from one zone")

        // A preset cannot be changed.
        model.chooseScreen(at: 1)
        model.rename(to: "Mine")
        model.setZones([whole])
        model.resetZones()
        expect(model.layout == .rows && model.layouts == store.all, "a preset is not renamed or changed, in the list or in what is kept")
        model.deleteLayout()
        expect(model.layout == .rows && model.layouts.count == presets.count + 1, "nor deleted")

        // What is done elsewhere while the editor is open, as a layout chosen
        // from the menu is. The editor is on the second display, which shows
        // its rows; the first uses the layout made above.
        var told = 0
        model.onOutsideChange = { told += 1 }
        let made = store.custom[0]
        let other = store.duplicate(.halves)!
        expect(model.layouts == presets + [made, other] && told == 1, "a layout made elsewhere joins the list, and the window is told")
        expect(model.layout == .rows, "the display's own layout is still the one shown")
        store.choose(ZoneLayout.thirds.id, forDisplay: "a")
        store.choose(made.id, forDisplay: "a")
        expect(told == 1 && model.layout == .rows, "a layout chosen elsewhere for another display is no news here")
        store.choose(ZoneLayout.quarters.id, forDisplay: "b")
        expect(told == 2 && model.layout == .quarters && model.selectedRow == row(.quarters),
               "one chosen elsewhere for the display on show is shown, and the window told")
        store.choose(ZoneLayout.quarters.id, forDisplay: "b")
        store.choose("no such layout", forDisplay: "b")
        expect(told == 2, "once: what changes nothing is no news")

        // The layout on show is the one a change is made to.
        model.chooseScreen(at: 0)
        expect(model.layout == made && told == 2, "the first display shows the layout made for it")
        store.choose(other.id, forDisplay: "a")
        expect(told == 3 && model.layout == other, "until another is chosen for it elsewhere")
        model.rename(to: "Second")
        model.setZones(ZoneLayout.thirds.zones)
        expect(store.custom[0] == made && store.custom[1].name == "Second" && store.custom[1].zones == ZoneLayout.thirds.zones,
               "what is then done in the editor is done to the layout it shows, and to no other")
        var changed = store.custom[1]
        changed.name = "Changed elsewhere"
        store.update(changed)
        expect(told == 4 && model.layout?.name == "Changed elsewhere", "a change made elsewhere to the layout on show is shown")
        store.delete(id: changed.id)
        expect(told == 5 && model.layout == .halves && model.layouts == presets + [made],
               "and when it is deleted elsewhere, the display's suggested layout is")

        // What the editor does itself is not news to it.
        store.choose(made.id, forDisplay: "a")
        expect(told == 6 && model.layout == made, "the layout made for the first display is chosen for it again")
        model.select(row: row(.thirds))
        model.select(row: presets.count)
        model.rename(to: "Coding")
        model.setZones(ZoneLayout.halves.zones)
        model.addCopy()
        model.deleteLayout()
        model.chooseScreen(at: 1)
        model.setScreens([main, tall])
        model.chooseScreen(at: 0)
        expect(told == 6, "what is done in the editor itself is not told back to its window")
        expect(model.layout == .halves && store.custom.count == 1 && store.custom[0].name == "Coding",
               "though all of it was done: \(String(describing: model.layout?.name))")
        model.select(row: presets.count)

        // An editor that is gone hears nothing.
        do {
            var gone: ZoneEditorModel? = ZoneEditorModel(store: store)
            var heard = 0
            gone?.onOutsideChange = { heard += 1 }
            gone?.setScreens([main])
            store.choose(ZoneLayout.thirds.id, forDisplay: "a")
            expect(heard == 1, "a second editor on the same layouts is told as well")
            gone = nil
            store.choose(made.id, forDisplay: "a")
            expect(heard == 1 && told == 8, "and one that is gone is told nothing more, while the first still is: \(told)")
        }

        // Deleting.
        let kept = store.duplicate(.halves)!
        expect(told == 9 && model.layout?.id == made.id, "the layout made first is on show again")
        model.deleteLayout()
        expect(store.custom == [kept] && model.layouts == presets + [kept], "a made layout can be deleted")
        expect(model.layout == .halves && !model.canEdit, "and its display goes back to the suggested one")

        // No room for more.
        while store.canAdd { _ = store.duplicate(.halves) }
        expect(model.layout == .halves && !model.canAdd, "with as many layouts made as there is room for, no copy can be made")
        let count = model.layouts.count
        model.addCopy()
        expect(model.layouts.count == count && store.custom.count == ZoneLayoutStore.mostLayouts && model.layout == .halves,
               "and asking for one does nothing")
        store.delete(id: kept.id)
        expect(model.canAdd, "until one is deleted")
    }
}
