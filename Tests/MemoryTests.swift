// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for the space left around windows in zones, and for remembering the
// windows that were put into zones, against made-up windows.

import CoreGraphics
import Foundation

func runSpacingTests() {
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let usable = CGRect(x: 0, y: 25, width: 1000, height: 775)

    // MARK: How much space

    expect(ZoneSpacing.none == ZoneSpacing(gap: 0, margin: 0) && ZoneSpacing() == .none, "to begin with there is no space around zones")
    expect(ZoneSpacing.limit == 32, "either can be up to thirty-two points, which is as far as its slider goes")
    expect(ZoneSpacing.sound(8) == 8 && ZoneSpacing.sound(0) == 0 && ZoneSpacing.sound(1) == 1 && ZoneSpacing.sound(32) == 32,
           "a whole number within the limit is used as it is")
    expect(ZoneSpacing.sound(7.6) == 8 && ZoneSpacing.sound(7.4) == 7, "anything else is rounded to one")
    expect(ZoneSpacing.sound(-3) == 0 && ZoneSpacing.sound(-0.4) == 0, "less than nothing is nothing")
    expect(ZoneSpacing.sound(33) == 32 && ZoneSpacing.sound(32.4) == 32 && ZoneSpacing.sound(64) == 32 && ZoneSpacing.sound(1e9) == 32,
           "and more than the limit is the limit")
    expect(ZoneSpacing.sound(.nan) == 0 && ZoneSpacing.sound(.infinity) == 0 && ZoneSpacing.sound(-.infinity) == 0,
           "what is not a number at all is nothing")

    // MARK: Where the windows go

    func frames(_ layout: ZoneLayout, gap: CGFloat = 0, margin: CGFloat = 0, in frame: CGRect = usable) -> [CGRect] {
        layout.frames(in: frame, spacing: ZoneSpacing(gap: gap, margin: margin))
    }
    for layout in ZoneLayout.presets {
        expect(frames(layout) == layout.zones(in: usable), "with no spacing a window fills its zone: \(layout.name)")
    }
    expect(frames(.halves, gap: 8) == [CGRect(x: 0, y: 25, width: 496, height: 775), CGRect(x: 504, y: 25, width: 496, height: 775)],
           "a gap is taken half from each side of a border: \(frames(.halves, gap: 8))")
    expect(frames(.halves, gap: 5) == [CGRect(x: 0, y: 25, width: 498, height: 775), CGRect(x: 503, y: 25, width: 497, height: 775)],
           "an odd one takes the larger half from the zone after the border: \(frames(.halves, gap: 5))")
    expect(frames(.halves, gap: 1) == [CGRect(x: 0, y: 25, width: 500, height: 775), CGRect(x: 501, y: 25, width: 499, height: 775)],
           "down to a single point: \(frames(.halves, gap: 1))")
    expect(frames(.halves, margin: 12) == [CGRect(x: 12, y: 37, width: 488, height: 751), CGRect(x: 500, y: 37, width: 488, height: 751)],
           "a margin is left at the edges of the display and not between zones: \(frames(.halves, margin: 12))")
    expect(frames(.rows, gap: 10) == [CGRect(x: 0, y: 25, width: 1000, height: 383), CGRect(x: 0, y: 418, width: 1000, height: 382)],
           "a gap between zones one above the other: \(frames(.rows, gap: 10))")
    do {
        let grid = frames(.quarters, gap: 8, margin: 16)
        expect(grid == [CGRect(x: 16, y: 41, width: 480, height: 368), CGRect(x: 504, y: 41, width: 480, height: 368),
                        CGRect(x: 16, y: 417, width: 480, height: 367), CGRect(x: 504, y: 417, width: 480, height: 367)],
               "both at once, in a grid: \(grid)")
        for (a, b) in [(0, 1), (2, 3)] { expect(grid[b].minX - grid[a].maxX == 8, "neighbours side by side are the gap apart") }
        for (a, b) in [(0, 2), (1, 3)] { expect(grid[b].minY - grid[a].maxY == 8, "as are neighbours above and below") }
    }
    do {
        // A zone that stops short of the edge of the display has no margin
        // there, only its half of the gap.
        let island = ZoneLayout(id: "island", name: "Island",
                                zones: [CGRect(x: 0.25, y: 0, width: 0.5, height: 1)])
        expect(frames(island, gap: 8, margin: 20) == [CGRect(x: 254, y: 45, width: 492, height: 735)],
               "a side that is not a side of the display gets half the gap: \(frames(island, gap: 8, margin: 20))")
        // A window that fills zones, whatever layout they are of.
        let spacing = ZoneSpacing(gap: 8, margin: 20)
        expect(ZoneLayout.frame(filling: island.zones, in: usable, spacing: spacing) == CGRect(x: 254, y: 45, width: 492, height: 735),
               "a window that fills one zone goes where that zone's window goes")
        for layout in [ZoneLayout.halves, .thirds, .quarters] {
            let frames = layout.frames(in: usable, spacing: spacing)
            expect(ZoneLayout.frame(filling: Array(layout.zones.prefix(2)), in: usable, spacing: spacing) == frames[0].union(frames[1]),
                   "one that fills two reaches from the first one's frame to the second's: \(layout.name)")
            expect(ZoneLayout.frame(filling: layout.zones.reversed(), in: usable, spacing: spacing)
                    == frames.dropFirst().reduce(frames[0]) { $0.union($1) }, "in whatever order they are given: \(layout.name)")
        }
        expect(ZoneLayout.frame(filling: [], in: usable, spacing: spacing).isNull, "and one that fills none goes nowhere")
    }
    do {
        // Beside a narrow zone the two ways of spanning zones differ: each
        // zone is set in on its own, which is how a dropped window is placed.
        let narrow = [CGRect(x: 0, y: 0, width: 0.06, height: 1), CGRect(x: 0.06, y: 0, width: 0.94, height: 1)]
        let own = ZoneLayout.frame(filling: narrow, in: usable, spacing: ZoneSpacing(gap: 0, margin: 32))
        let dropped = ZonePicker.target(at: CGPoint(x: 60, y: 400), on: [SnapScreen(
            uuid: "one", bounds: bounds, usable: usable, layout: ZoneLayout(id: "n", name: "Narrow", zones: narrow),
            spacing: ZoneSpacing(gap: 0, margin: 32))])
        expect(dropped?.zones == [0, 1] && dropped?.frame == own, "a window put back across zones goes where one dropped across them does")
        expect(own == CGRect(x: 15, y: 57, width: 953, height: 711), "the narrow zone gives up a quarter of itself and no more: \(own)")
    }
    do {
        // Spacing never takes more than half of a zone: a quarter at each end.
        let small = CGRect(x: 0, y: 0, width: 100, height: 100)
        let cramped = frames(.halves, gap: 64, margin: 64, in: small)
        expect(cramped == [CGRect(x: 12, y: 25, width: 26, height: 50), CGRect(x: 62, y: 25, width: 26, height: 50)],
               "in a small zone the spacing gives way: \(cramped)")
        expect(frames(.halves, gap: 24, margin: 0, in: small)[0] == CGRect(x: 0, y: 0, width: 38, height: 100),
               "an end is set in by a quarter of the zone at most: \(frames(.halves, gap: 24, margin: 0, in: small)[0])")
        expect(frames(.halves, gap: 26, margin: 0, in: small)[0] == CGRect(x: 0, y: 0, width: 38, height: 100),
               "and by no more however wide the gap")
        expect(frames(.none, gap: 8, margin: 8).isEmpty, "no zones, no frames")
    }

    // MARK: A display with its zones

    do {
        let plain = SnapScreen(uuid: "one", bounds: bounds, usable: usable, layout: .halves)
        expect(plain.uuid == "one" && plain.bounds == bounds && plain.usable == usable, "a display keeps what it was made from")
        expect(plain.layout == ZoneLayout.halves.zones, "its layout in fractions")
        expect(plain.zones == ZoneLayout.halves.zones(in: usable) && plain.frames == plain.zones, "and its zones in points, which windows fill")
        expect(plain.outlines == [CGRect(x: 6, y: 31, width: 488, height: 763), CGRect(x: 506, y: 31, width: 488, height: 763)],
               "each zone is drawn six points inside itself: \(plain.outlines)")
        expect(SnapScreen.outlineInset == 6, "that is the inset")

        let spaced = SnapScreen(uuid: "one", bounds: bounds, usable: usable, layout: .halves,
                                spacing: ZoneSpacing(gap: 48, margin: 4))
        expect(spaced.zones == plain.zones, "spacing leaves the zones themselves edge to edge")
        expect(spaced.frames == [CGRect(x: 4, y: 29, width: 472, height: 767), CGRect(x: 524, y: 29, width: 472, height: 767)],
               "and sets the windows in from them: \(spaced.frames)")
        expect(spaced.outlines == [CGRect(x: 6, y: 31, width: 470, height: 763), CGRect(x: 524, y: 31, width: 470, height: 763)],
               "what is drawn is whichever is further in: \(spaced.outlines)")
        expect(spaced != plain, "displays that differ only in spacing are not the same")

        // Where a window would go, and what is drawn for it.
        let inLeft = CGPoint(x: 200, y: 400), onBorder = CGPoint(x: 505, y: 400)
        let one = ZonePicker.target(at: inLeft, on: [spaced])
        expect(one == SnapTarget(screen: 0, zones: [0], frame: spaced.frames[0]), "a window fills the zone's frame, not the zone")
        expect(one.map(spaced.outline(of:)) == spaced.outlines[0], "and is drawn as that zone is")
        let both = ZonePicker.target(at: onBorder, on: [spaced])
        expect(both == SnapTarget(screen: 0, zones: [0, 1], frame: CGRect(x: 4, y: 29, width: 992, height: 767)),
               "across a border it fills from the first frame to the last: \(String(describing: both))")
        expect(both.map(spaced.outline(of:)) == CGRect(x: 6, y: 31, width: 988, height: 763),
               "and is drawn six points inside the zones it covers: \(String(describing: both.map(spaced.outline(of:))))")
        expect(ZonePicker.target(at: CGPoint(x: 480, y: 400), on: [spaced])?.zones == [0, 1],
               "the pointer is matched against the zones, so the space between them is still their border")

        // Which display a point is on.
        let second = SnapScreen(uuid: "two", bounds: bounds.offsetBy(dx: 1000, dy: 0), usable: usable.offsetBy(dx: 1000, dy: 0),
                                layout: .thirds)
        expect(ZonePicker.screen(at: inLeft, on: [plain, second]) == 0, "a point on the first display")
        expect(ZonePicker.screen(at: CGPoint(x: 1000, y: 0), on: [plain, second]) == 1, "the first point of the second")
        expect(ZonePicker.screen(at: CGPoint(x: 999, y: 799), on: [plain, second]) == 0, "the last point of the first")
        expect(ZonePicker.screen(at: CGPoint(x: 2000, y: 400), on: [plain, second]) == nil, "and one that is on neither")
        expect(ZonePicker.screen(at: inLeft, on: []) == nil, "with no displays a point is on none")

        // A zone too small to be drawn inside itself is drawn as it is.
        let tiny = SnapScreen(uuid: "tiny", bounds: CGRect(x: 0, y: 0, width: 10, height: 10),
                              usable: CGRect(x: 0, y: 0, width: 10, height: 10), layout: .halves)
        expect(tiny.outlines == tiny.frames, "a zone too small for the inset is drawn whole: \(tiny.outlines)")
        // One exactly twice the inset across has nothing left inside it, but
        // is not too small.
        let slim = SnapScreen(uuid: "slim", bounds: CGRect(x: 0, y: 0, width: 24, height: 100),
                              usable: CGRect(x: 0, y: 0, width: 24, height: 100), layout: .halves)
        expect(slim.outlines == [CGRect(x: 6, y: 6, width: 0, height: 88), CGRect(x: 18, y: 6, width: 0, height: 88)],
               "one just wide enough is drawn as a line: \(slim.outlines)")
    }
}

func runMemoryTests() {
    typealias Memory = SnapMemory<Int>
    let former = CGSize(width: 400, height: 300)
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let usable = CGRect(x: 0, y: 25, width: 1000, height: 775)
    let one = ScreenArea(uuid: "one", bounds: bounds, usable: usable)
    let two = ScreenArea(uuid: "two", bounds: bounds.offsetBy(dx: 1000, dy: 0), usable: usable.offsetBy(dx: 1000, dy: 0))
    let inZone = CGRect(x: 0, y: 25, width: 500, height: 775)
    let zoneSize = inZone.size
    let leftHalf = [CGRect(x: 0, y: 0, width: 0.5, height: 1)]
    /// Inside a window dragged away from the zone above, and outside it.
    let moved = inZone.offsetBy(dx: 100, dy: 50)
    let grip = CGPoint(x: 300, y: 80), elsewhere = CGPoint(x: 900, y: 600)

    /// A memory with window 7 put into the left half of display "one" at
    /// time 100.
    func snapped() -> Memory {
        var memory = Memory(same: ==)
        _ = memory.remember(7, current: former, area: one, zones: leftHalf, frame: inZone, at: 100)
        return memory
    }

    expect(Memory.limit == 100, "a hundred windows are remembered")
    expect(Memory.ownMoves == 1, "word of a window moving within a second of Doc Lock moving it is word of that")
    expect(Memory.shuffle == 5, "and within five seconds of the displays changing, of that")
    expect(Memory.dragSlack == 20, "the pointer may be twenty points outside a window it is dragging")

    // MARK: Remembering and forgetting

    do {
        var memory = Memory(same: ==)
        expect(memory.entries.isEmpty && memory.entry(for: 7) == nil, "to begin with nothing is remembered")
        expect(memory.remember(7, current: former, area: one, zones: leftHalf, frame: inZone, at: 100).isEmpty,
               "remembering a window forgets no other")
        let entry = memory.entry(for: 7)
        expect(entry?.window == 7 && entry?.formerSize == former, "the size it had is kept for it")
        expect(entry?.display == "one" && entry?.area == one && entry?.zones == leftHalf,
               "with the display it is on, as that is, and the zones of it that it fills")
        expect(entry?.frame == inZone && entry?.placedAt == 100, "where it was asked to go, and when")
        expect(entry?.away == false && entry?.disturbedAt == nil, "it is in its place and nothing has touched it")
        expect(entry?.heard == false && entry?.late == false, "its app has said nothing yet, nor been slow to")
        expect(memory.entry(for: 8) == nil, "another window is not remembered")

        // Snapped again from where it is, it still has the zone's size and
        // none of its own.
        let wide = [CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: 0, width: 0.5, height: 1)]
        let across = CGRect(x: 1000, y: 25, width: 1000, height: 775)
        expect(memory.remember(7, current: zoneSize, area: two, zones: wide, frame: across, at: 200).isEmpty,
               "a window snapped again is remembered once")
        expect(memory.entries.count == 1, "not twice")
        expect(memory.entry(for: 7)?.formerSize == former, "the size to give back stays the one from before it was first snapped")
        expect(memory.entry(for: 7)?.display == "two" && memory.entry(for: 7)?.zones == wide
            && memory.entry(for: 7)?.frame == across && memory.entry(for: 7)?.placedAt == 200,
               "and the rest is as it was last snapped")
        expect(memory.entry(for: 7)?.heard == false, "its app has still said nothing")

        // Resized since by the person, it has a size of its own again.
        let resized = CGSize(width: 640, height: 480)
        _ = memory.remember(7, current: resized, area: one, zones: leftHalf, frame: inZone, at: 300)
        expect(memory.entry(for: 7)?.formerSize == resized, "a window resized since it was snapped gets that size back")

        // What is known of its app is still known when it is snapped again.
        _ = memory.changed(7, frame: inZone, pointer: nil, at: 300.5)
        _ = memory.remember(7, current: zoneSize, area: one, zones: leftHalf, frame: inZone, at: 350)
        expect(memory.entry(for: 7)?.heard == true, "an app that has told of a window once is known to, however often it is snapped")

        _ = memory.remember(8, current: former, area: one, zones: leftHalf, frame: inZone, at: 400)
        _ = memory.remember(7, current: zoneSize, area: one, zones: leftHalf, frame: inZone, at: 500)
        expect(memory.entries.map(\.window) == [8, 7], "the window snapped last is the last remembered")

        expect(memory.forget(8) && memory.entries.map(\.window) == [7], "a window can be forgotten")
        expect(!memory.forget(8) && memory.entries.count == 1, "but not twice")
        _ = memory.remember(9, current: former, area: one, zones: leftHalf, frame: inZone, at: 600)
        expect(memory.forgetAll() == [7, 9] && memory.entries.isEmpty, "or all of them at once")
        expect(memory.forgetAll().isEmpty, "of which there are then none")
    }

    // Only so many are remembered.
    do {
        var memory = Memory(same: ==)
        for window in 1...Memory.limit {
            expect(memory.remember(window, current: former, area: one, zones: leftHalf, frame: inZone, at: 100).isEmpty,
                   "up to the limit nothing is forgotten")
        }
        expect(memory.entries.count == Memory.limit, "a hundred windows are remembered")
        expect(memory.remember(500, current: former, area: one, zones: leftHalf, frame: inZone, at: 100) == [1],
               "one more, and the one snapped longest ago is forgotten")
        expect(memory.entries.count == Memory.limit && memory.entry(for: 1) == nil && memory.entry(for: 2) != nil
            && memory.entry(for: 500) != nil, "leaving the rest")
        expect(memory.remember(2, current: zoneSize, area: one, zones: leftHalf, frame: inZone, at: 100).isEmpty,
               "a window already remembered takes no one's place")
    }

    // Windows are told apart by whatever the memory was given to do it with.
    do {
        var memory = SnapMemory<Int>(same: { $0 % 10 == $1 % 10 })
        _ = memory.remember(7, current: former, area: one, zones: leftHalf, frame: inZone, at: 100)
        expect(memory.entry(for: 17)?.window == 7 && memory.entry(for: 8) == nil, "the same window under another name is found")
        expect(memory.forget(27) && memory.entries.isEmpty, "and forgotten")
    }

    // MARK: A window is moved or resized

    do {
        var memory = snapped()
        expect(memory.changed(8, frame: moved, pointer: grip, at: 200) == .kept && memory.entries.count == 1,
               "word of a window that is not remembered changes nothing")

        // On its way into the zone.
        expect(memory.changed(7, frame: CGRect(origin: .zero, size: former), pointer: grip, at: 99.9) == .kept,
               "before it is in its place, a window is only at the end of the drag that brought it")
        expect(memory.entry(for: 7)?.frame == inZone && memory.entry(for: 7)?.disturbedAt == nil, "and nothing is made of where it is")
        expect(memory.entry(for: 7)?.heard == true, "but its app is known from then on to tell of its windows")

        // Doc Lock's own move, and what the app made of it.
        let stubborn = CGRect(x: 0, y: 25, width: 560, height: 775)
        expect(memory.changed(7, frame: stubborn, pointer: nil, at: 100) == .kept, "as it is put in its place it is Doc Lock moving it")
        expect(memory.entry(for: 7)?.frame == stubborn, "and where the app put it is where it is in its zone")
        expect(memory.changed(7, frame: inZone, pointer: grip, at: 100.9) == .kept && memory.entry(for: 7)?.frame == inZone,
               "for a second after, even with the button down")
        expect(memory.entry(for: 7)?.disturbedAt == nil, "none of which counts as being moved by something else")
    }
    do {
        // A second after, it is someone else's doing.
        var memory = snapped()
        expect(memory.changed(7, frame: moved, pointer: grip, at: 101) == .draggedOut(formerSize: former),
               "a window moved under the pointer with the button down is being dragged out of its zone")
        expect(memory.entries.isEmpty, "and is forgotten")
        expect(memory.changed(7, frame: moved, pointer: grip, at: 102) == .kept, "so what it does next is nobody's business")
    }
    do {
        // The pointer has to be in the window, give or take.
        func outcome(pointerAt pointer: CGPoint?) -> Memory.Outcome {
            var memory = snapped()
            return memory.changed(7, frame: CGRect(x: 100, y: 100, width: 500, height: 775), pointer: pointer, at: 200)
        }
        let dragged = Memory.Outcome.draggedOut(formerSize: former)
        expect(outcome(pointerAt: CGPoint(x: 80, y: 80)) == dragged, "twenty points outside the window is near enough")
        expect(outcome(pointerAt: CGPoint(x: 619.5, y: 894.5)) == dragged, "on the far sides too")
        expect(outcome(pointerAt: CGPoint(x: 79.5, y: 80)) == .kept && outcome(pointerAt: CGPoint(x: 80, y: 79.5)) == .kept,
               "any further is not")
        expect(outcome(pointerAt: CGPoint(x: 620, y: 500)) == .kept && outcome(pointerAt: CGPoint(x: 300, y: 895)) == .kept,
               "on the far sides neither")
        expect(outcome(pointerAt: nil) == .kept, "and with no button down nothing is being dragged")
    }
    do {
        // Moved by something else: the window is kept, with a note of when.
        var memory = snapped()
        expect(memory.changed(7, frame: moved, pointer: nil, at: 200) == .kept, "a window moved with no button down was not dragged")
        expect(memory.entry(for: 7)?.disturbedAt == 200 && memory.entry(for: 7)?.frame == inZone, "it is noted as moved by something else")
        // What happens to it afterwards does not make that any less long ago.
        expect(memory.changed(7, frame: moved, pointer: elsewhere, at: 210) == .kept && memory.entry(for: 7)?.disturbedAt == 200,
               "one moved again while the pointer is busy elsewhere was still first moved when it was")
        let grown = CGRect(origin: moved.origin, size: CGSize(width: 600, height: 775))
        expect(memory.changed(7, frame: grown, pointer: grip, at: 220) == .kept && memory.entry(for: 7)?.disturbedAt == 200,
               "as was one whose size then changed under the pointer: that is a resize")
        expect(memory.entries.count == 1, "none of which forgets it there and then")

        // It can no longer be asked.
        expect(memory.changed(7, frame: nil, pointer: nil, at: 230) == .gone && memory.entries.isEmpty,
               "a window that cannot be asked where it is, is gone")
    }

    do {
        // Word that finds a window where it is known to be.
        var memory = snapped()
        expect(memory.changed(7, frame: inZone, pointer: nil, at: 200) == .kept && memory.entry(for: 7)?.disturbedAt == nil,
               "word of a window that is where it was put, however late it comes, is word of nothing having happened to it")
        expect(memory.changed(7, frame: inZone, pointer: grip, at: 201) == .kept && memory.entries.count == 1,
               "even with the button down on it: it is not being dragged anywhere")
        expect(memory.changed(7, frame: moved, pointer: nil, at: 202) == .kept && memory.entry(for: 7)?.disturbedAt == 202,
               "a move after that is a move like any other")
    }
    do {
        // Found out of its place, with no word of it from its app.
        var memory = snapped()
        memory.strayed(8, at: 150)
        expect(memory.entries.count == 1 && memory.entry(for: 7)?.disturbedAt == nil, "a window that is not remembered cannot stray")
        memory.strayed(7, at: 196)
        expect(memory.entry(for: 7)?.disturbedAt == 196 && memory.entry(for: 7)?.frame == inZone,
               "a window found out of its place is noted as moved by something else, when it was found")
        memory.strayed(7, at: 199)
        expect(memory.entry(for: 7)?.disturbedAt == 196, "found so again, it was still first moved when it was")
        expect(memory.displaysChanged(present: ["one"], at: 200).isEmpty && memory.entry(for: 7)?.disturbedAt == nil,
               "if the displays change a moment later, it was macOS that moved it")
        memory.strayed(7, at: 300)
        expect(memory.displaysChanged(present: ["one"], at: 305) == [7] && memory.entries.isEmpty,
               "one found out of its place well before they change is forgotten when they do")
    }
    do {
        // Moved later than it was due to be.
        var memory = snapped()
        expect(!memory.moved(8, dueAt: 100, at: 100.5), "a window that is not remembered was not moved")
        expect(!memory.moved(7, dueAt: 99, at: 100.5) && memory.entry(for: 7)?.placedAt == 100,
               "nor was one that is due at another time: it has been dropped again since, and is moved for that")
        expect(memory.moved(7, dueAt: 100, at: 100.5) && memory.entry(for: 7)?.placedAt == 100.5,
               "a window moved later than it was due was moved when it was")
        let stubborn = CGRect(x: 0, y: 25, width: 560, height: 775)
        expect(memory.changed(7, frame: stubborn, pointer: nil, at: 101.25) == .kept && memory.entry(for: 7)?.frame == stubborn,
               "and the second in which word of it moving is Doc Lock's own runs from then")
        expect(!memory.moved(7, dueAt: 100, at: 102) && memory.entry(for: 7)?.placedAt == 100.5, "it is due no longer")
    }

    // MARK: The displays change

    do {
        var memory = snapped()
        let onTwo = inZone.offsetBy(dx: 1000, dy: 0)
        _ = memory.remember(8, current: former, area: two, zones: leftHalf, frame: onTwo, at: 100)
        _ = memory.remember(9, current: former, area: two, zones: leftHalf, frame: onTwo, at: 100)
        func returning(_ present: Set<String>) -> [Int] {
            memory.entries.filter { $0.away && present.contains($0.display) }.map(\.window)
        }

        // Display two is unplugged. macOS moves its windows, and word of that
        // comes before word of the displays, and after.
        expect(memory.changed(8, frame: moved, pointer: nil, at: 199) == .kept, "macOS moves a window off the display")
        expect(memory.displaysChanged(present: ["one"], at: 200).isEmpty, "a window moved a moment before the displays changed is not forgotten")
        expect(memory.entry(for: 8)?.away == true && memory.entry(for: 9)?.away == true, "the windows of the display that went are away")
        expect(memory.entry(for: 7)?.away == false, "the others are not")
        expect(memory.entry(for: 8)?.disturbedAt == nil, "and the move is put down to the displays changing")
        expect(memory.changed(7, frame: moved, pointer: nil, at: 204.9) == .kept && memory.entry(for: 7)?.disturbedAt == nil,
               "as is anything in the five seconds after")
        expect(memory.changed(7, frame: moved, pointer: grip, at: 204.9) == .kept && memory.entries.count == 3,
               "even under the pointer")
        expect(memory.changed(7, frame: moved, pointer: nil, at: 205) == .kept && memory.entry(for: 7)?.disturbedAt == 205,
               "but not after that")

        // What becomes of a window while its display is away is not held
        // against it.
        expect(memory.changed(9, frame: moved, pointer: grip, at: 300) == .kept && memory.entry(for: 9)?.disturbedAt == nil,
               "a window whose display is away may be moved about")
        expect(memory.entry(for: 9)?.frame == onTwo, "and nothing is made of where it is meanwhile")
        expect(memory.changed(9, frame: nil, pointer: nil, at: 301) == .gone && memory.entry(for: 9) == nil,
               "though one that is closed is gone")

        // The display returns.
        expect(memory.displaysChanged(present: ["one", "two"], at: 400) == [7],
               "a window moved by something else long before the displays changed is forgotten when they do")
        expect(memory.entries.map(\.window) == [8] && memory.entry(for: 8)?.away == true, "leaving the one that is away, until it is put back")

        // Put back, on the display as it now is.
        let shorter = ScreenArea(uuid: "two", bounds: two.bounds, usable: CGRect(x: 1000, y: 25, width: 1000, height: 700))
        let fitted = CGRect(x: 1000, y: 25, width: 500, height: 700)
        _ = memory.wasLate(8)
        memory.placed(8, area: shorter, frame: fitted, at: 403)
        expect(memory.entry(for: 8)?.away == false && memory.entry(for: 8)?.placedAt == 403
            && memory.entry(for: 8)?.frame == fitted && memory.entry(for: 8)?.area == shorter, "put back, it is in its place again")
        expect(memory.entry(for: 8)?.late == false, "and its app is no longer behind with an answer")
        expect(memory.changed(8, frame: onTwo, pointer: nil, at: 403.5) == .kept && memory.entry(for: 8)?.frame == onTwo,
               "word of that move is Doc Lock's own again")
        // Found in its place, and not moved.
        memory.placed(8, area: two, frame: onTwo, at: nil)
        expect(memory.entry(for: 8)?.placedAt == 403 && memory.entry(for: 8)?.area == two && memory.entry(for: 8)?.frame == onTwo,
               "a window found in its place was not moved, and so not moved any later than before")
        memory.placed(99, area: two, frame: .zero, at: 500)
        expect(memory.entries.map(\.window) == [8], "placing a window that is not remembered does nothing")
        expect(returning(["one", "two"]).isEmpty, "no window is waiting to go back")
    }
    do {
        // Exactly five seconds before is too long ago.
        var memory = snapped()
        _ = memory.changed(7, frame: moved, pointer: nil, at: 195)
        expect(memory.displaysChanged(present: ["one"], at: 200) == [7] && memory.entries.isEmpty,
               "a window moved five seconds before the displays changed was not moved by that")
    }
    do {
        var memory = snapped()
        _ = memory.changed(7, frame: moved, pointer: nil, at: 195.1)
        expect(memory.displaysChanged(present: ["one"], at: 200).isEmpty && memory.entry(for: 7)?.disturbedAt == nil,
               "one moved any less long before was")
        // A window on a display that went and came back between two looks.
        expect(memory.displaysChanged(present: [], at: 300).isEmpty && memory.entry(for: 7)?.away == true, "with no displays every window is away")
        expect(memory.displaysChanged(present: ["one"], at: 301).isEmpty && memory.entry(for: 7)?.away == true,
               "and stays so until it is put back")
    }
    do {
        // Resized by hand long ago, and then moved by macOS as its display
        // goes: word of the window comes first, and makes it no less long ago.
        var memory = snapped()
        _ = memory.changed(7, frame: CGRect(x: 0, y: 25, width: 380, height: 775), pointer: nil, at: 150)
        _ = memory.changed(7, frame: moved, pointer: nil, at: 399.8)
        expect(memory.displaysChanged(present: [], at: 400) == [7] && memory.entries.isEmpty,
               "a window that left its zone long ago is not kept because macOS moved it a moment ago")
    }

    // MARK: A monitor under another name

    do {
        var memory = snapped()
        _ = memory.remember(8, current: former, area: two, zones: leftHalf, frame: inZone, at: 100)
        _ = memory.remember(9, current: former, area: two, zones: leftHalf, frame: inZone, at: 100)
        memory.rename(display: "two", to: "three")
        expect(memory.entries.map(\.display) == ["one", "three", "three"], "the windows of a monitor that has another UUID now go by that")
        expect(memory.entry(for: 8)?.area == ScreenArea(uuid: "three", bounds: two.bounds, usable: two.usable),
               "with the display otherwise as it was when they were put there")
        memory.rename(display: "nowhere", to: "one")
        expect(memory.entries.map(\.display) == ["one", "three", "three"], "a name that no window's display goes by changes nothing")
    }

    // MARK: A moment after a window was moved

    do {
        var memory = snapped()
        let dropped = CGRect(x: 140, y: 110, width: 400, height: 300)
        expect(memory.settled(8, frame: inZone, before: dropped), "a window that is not remembered is none the worse")

        // Its app made something else of what it was asked, and said so.
        let stubborn = CGRect(x: 0, y: 25, width: 560, height: 775)
        _ = memory.changed(7, frame: stubborn, pointer: nil, at: 100.2)
        expect(memory.settled(7, frame: stubborn, before: dropped) && memory.entry(for: 7)?.frame == stubborn,
               "a window that moved, with word of it from its app, is where it is found")

        // Asked to go where it already is, an app has nothing to say.
        var quiet = snapped()
        expect(quiet.settled(7, frame: dropped, before: dropped) && quiet.entry(for: 7)?.frame == dropped,
               "a window that has not moved is where it is, word or no word")
        expect(quiet.entry(for: 7)?.heard == false, "and nothing is known of its app yet")

        // It moved, and its app has never said a thing.
        var silent = snapped()
        expect(!silent.settled(7, frame: inZone, before: dropped) && silent.entries.isEmpty,
               "a window that moved without a word from its app cannot be followed, and is forgotten")
    }

    // MARK: An app that is slow to answer

    do {
        var memory = snapped()
        expect(!memory.wasLate(8), "a window that is not remembered is not forgotten for being late")
        expect(!memory.wasLate(7) && memory.entry(for: 7)?.late == true, "once may be chance: the window is kept, with a note of it")
        expect(memory.wasLate(7) && memory.entries.isEmpty, "twice running, and it is forgotten")

        var patient = snapped()
        _ = patient.wasLate(7)
        patient.placed(7, area: one, frame: inZone, at: nil)
        expect(!patient.wasLate(7) && patient.entries.count == 1, "an answer in between, and the next time it is late is the first again")

        // An answer of any kind will do.
        var told = snapped()
        _ = told.wasLate(7)
        _ = told.changed(7, frame: inZone, pointer: nil, at: 99)
        expect(told.entry(for: 7)?.late == false, "word from its app of where the window is, is an answer in good time")
        expect(!told.wasLate(7) && told.entries.count == 1, "so the next time is the first again")
        var found = snapped()
        _ = found.wasLate(7)
        expect(found.settled(7, frame: inZone, before: inZone) && found.entry(for: 7)?.late == false,
               "as is being found where it was put, a moment after")
        expect(!found.wasLate(7) && found.entries.count == 1, "after which it is late for the first time again")

        // Only twice running counts.
        var spared = snapped()
        _ = spared.wasLate(7)
        spared.passedOver(8)
        expect(spared.entry(for: 7)?.late == true && spared.entries.count == 1, "passing over a window that is not remembered changes nothing")
        spared.passedOver(7)
        expect(spared.entry(for: 7)?.late == false, "a window that was not asked after when the windows were gone through is behind with nothing")
        expect(!spared.wasLate(7) && spared.entries.count == 1, "so the next time it is late is the first again")
    }
}

/// What a snapper says it did.
final class Lines {
    var all: [String] = []
}

func runSnapperMemoryTests() {
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let usable = CGRect(x: 0, y: 25, width: 1000, height: 775)
    let one = ScreenArea(uuid: "one", bounds: bounds, usable: usable)
    let two = ScreenArea(uuid: "two", bounds: bounds.offsetBy(dx: 1000, dy: 0), usable: usable.offsetBy(dx: 1000, dy: 0))
    let leftHalf = CGRect(x: 0, y: 25, width: 500, height: 775)
    let rightHalf = CGRect(x: 500, y: 25, width: 500, height: 775)
    /// The left half of display two.
    let home = CGRect(x: 1000, y: 25, width: 500, height: 775)
    let inLeft = CGPoint(x: 200, y: 400), inRight = CGPoint(x: 800, y: 400), onBorder = CGPoint(x: 505, y: 400)
    let onTwo = CGPoint(x: 1200, y: 400)
    let start = CGRect(x: 100, y: 100, width: 400, height: 300)
    let shift = SnapModifier.shift.mask
    func event(_ kind: SnapEvent.Kind, _ flags: UInt = 0) -> SnapEvent { SnapEvent(kind: kind, flags: flags) }

    /// A screen with window 7 on it, and a snapper watching it.
    func bench(_ areas: [ScreenArea], active: Bool = true) -> (FakeSurface, WindowSnapper<FakeSurface>, Lines) {
        let surface = FakeSurface()
        surface.screenAreas = areas
        surface.windowUnderPointer = 7
        surface.frames[7] = start
        surface.leftButtonDown = false
        let snapper = WindowSnapper(surface: surface)
        let lines = Lines()
        snapper.log = { lines.all.append($0) }
        snapper.setActive(active)
        return (surface, snapper, lines)
    }
    /// Presses on the window under the pointer and drags it to `point`.
    func drag(_ surface: FakeSurface, _ snapper: WindowSnapper<FakeSurface>, to point: CGPoint, _ flags: UInt) {
        guard let window = surface.windowUnderPointer else { return }
        surface.leftButtonDown = true
        surface.pointer = point
        snapper.handle(event(.down, flags))
        snapper.handle(event(.dragged, flags))
        surface.frames[window] = surface.frames[window]?.offsetBy(dx: 40, dy: 10)
        snapper.handle(event(.dragged, flags))
    }
    func release(_ surface: FakeSurface, _ snapper: WindowSnapper<FakeSurface>, _ flags: UInt) {
        snapper.handle(event(.up, flags))
        surface.leftButtonDown = false
    }
    /// The moment after the mouse is let go of, when a window that was
    /// dropped over a zone is moved into it.
    func land(_ surface: FakeSurface) {
        surface.wait(WindowSnapper<FakeSurface>.settleDelay)
    }
    /// Drags the window under the pointer to `point` with Shift held, lets
    /// go, and a moment later, when the window has been moved, has its app
    /// do as it is asked and say so.
    func snap(_ surface: FakeSurface, _ snapper: WindowSnapper<FakeSurface>, at point: CGPoint) {
        drag(surface, snapper, to: point, shift)
        release(surface, snapper, shift)
        surface.wait(WindowSnapper<FakeSurface>.settleDelay)
        surface.settle()
        if let window = surface.windowUnderPointer { surface.report(window) }
    }
    /// Display two is unplugged. macOS moves window 7 on to display one, and
    /// the window's app says so a moment before word of the displays comes.
    func unplugTwo(_ surface: FakeSurface, _ snapper: WindowSnapper<FakeSurface>) {
        surface.frames[7] = CGRect(x: 200, y: 25, width: 500, height: 775)
        surface.report(7)
        surface.screenAreas = [one]
        snapper.displaysChanged()
    }
    /// The person takes hold of window 7 and moves it, and its app says so.
    func pull(_ surface: FakeSurface, by distance: CGFloat = 60) {
        guard let frame = surface.frames[7] else { return }
        surface.leftButtonDown = true
        surface.frames[7] = frame.offsetBy(dx: distance, dy: 20)
        surface.pointer = CGPoint(x: frame.midX + distance, y: frame.minY + 30)
        surface.report(7)
    }

    expect(WindowSnapper<FakeSurface>.settleDelay == 0.05 && WindowSnapper<FakeSurface>.displaySettle == 3
        && WindowSnapper<FakeSurface>.dragTail == 0.5, "the snapper's times")

    // MARK: Dragged out of a zone

    do {
        let (surface, snapper, log) = bench([one])
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "to begin with no window is in a zone")
        snap(surface, snapper, at: inRight)
        expect(surface.placed.last?.frame == rightHalf, "the window is put in its zone")
        expect(snapper.remembered == 1 && surface.observed == [7], "and remembered there, and followed")
        expect(log.all == ["Snapped a window into display 1, zone 2"], "the log says where it went and nothing else: \(log.all)")
        surface.report(7)
        expect(snapper.remembered == 1 && surface.resized.isEmpty, "word of Doc Lock's own move changes nothing")

        surface.wait(2)
        pull(surface)
        expect(surface.resized.count == 1 && surface.resized.first?.window == 7 && surface.resized.first?.size == start.size,
               "dragged out of its zone, the window gets the size it had before: \(surface.resized)")
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "and is forgotten, and followed no more")
        expect(log.all.last == "Gave a window dragged out of its zone its size back", "the log says so: \(log.all)")
        pull(surface)
        expect(surface.resized.count == 1 && surface.stops == 2, "word of a window no longer remembered only stops it being followed")
    }
    do {
        // Word of the drag that brought the window comes before it is placed,
        // and is not taken for the size it has in its zone.
        let (surface, snapper, _) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        surface.report(7)
        expect(surface.placed.isEmpty, "word of the drag comes while the window is still where it was dropped")
        land(surface)
        surface.settle()
        surface.wait(2)
        pull(surface)
        expect(surface.resized.first?.size == start.size, "the tail of the drag that brought a window is not its size in the zone")
    }
    do {
        // An app that will not make its window as small as the zone.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.frames[7] = CGRect(x: 500, y: 25, width: 560, height: 775)
        surface.wait(0.1)
        surface.report(7)
        surface.wait(2)
        pull(surface)
        expect(surface.resized.first?.size == start.size, "a window that came out larger than its zone is still known when dragged")
    }
    do {
        // A window resized where it stands is not dragged out.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(2)
        surface.leftButtonDown = true
        surface.pointer = CGPoint(x: 760, y: 400)
        surface.frames[7] = CGRect(x: 500, y: 25, width: 300, height: 775)
        surface.report(7)
        expect(surface.resized.isEmpty && snapper.remembered == 1, "a window made smaller by its edge is not being dragged out")
    }
    do {
        let (surface, snapper, log) = bench([one])
        snapper.restoresSize = false
        snap(surface, snapper, at: inRight)
        surface.wait(2)
        pull(surface)
        expect(surface.resized.isEmpty, "with that switched off a window dragged out keeps the size of its zone")
        expect(snapper.remembered == 0 && surface.observed.isEmpty && log.all.count == 1, "and is forgotten all the same")
    }
    do {
        // Word of the move may come after the button is up.
        for (late, restored) in [(0.4, true), (0.5, false)] {
            let (surface, snapper, _) = bench([one])
            snap(surface, snapper, at: inRight)
            surface.wait(2)
            drag(surface, snapper, to: CGPoint(x: 700, y: 60), 0)
            release(surface, snapper, 0)
            surface.wait(late)
            surface.report(7)
            expect(surface.resized.isEmpty != restored, "word of a drag \(late) seconds after the button came up \(restored ? "still counts" : "comes too late")")
            expect(snapper.remembered == (restored ? 0 : 1), "and the window is \(restored ? "forgotten" : "still remembered")")
        }
    }
    do {
        // Closed, or no longer saying where it is.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.report(7, closed: true)
        expect(snapper.remembered == 0 && surface.observed.isEmpty && surface.resized.isEmpty, "a window that is closed is forgotten")

        surface.frames[7] = start
        snap(surface, snapper, at: inRight)
        expect(snapper.remembered == 1, "it can be snapped again")
        surface.frames[7] = nil
        surface.report(7)
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "one that will not say where it is, is forgotten too")
        surface.report(8)
        expect(surface.stops == 3, "and word of a window never snapped only stops it being followed: \(surface.stops)")
    }
    do {
        // A window that will not say how big it is as it is dropped.
        let (surface, snapper, log) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        surface.frames[7] = nil
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.count == 1 && log.all.count == 1, "a window that stops answering as it is dropped is still put in its zone")
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "but cannot be remembered")
    }
    do {
        // Snapped again from its zone into another, it keeps its first size.
        let (surface, snapper, log) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(2)
        snap(surface, snapper, at: onBorder)
        expect(surface.placed.last?.frame == usable, "dragged on to the border it fills both zones")
        expect(log.all.last == "Snapped a window into display 1, zone 1+2", "which the log names: \(log.all)")
        expect(snapper.remembered == 1 && surface.observed == [7] && surface.stops == 0, "it is still the one window, followed once")
        surface.wait(2)
        pull(surface)
        expect(surface.resized.first?.size == start.size, "and dragged out it gets back the size it had before the first of them")
    }
    do {
        // More windows than are remembered.
        let (surface, snapper, _) = bench([one])
        let limit = SnapMemory<Int>.limit
        for window in 1...limit + 1 {
            surface.windowUnderPointer = window
            surface.frames[window] = start
            snap(surface, snapper, at: inLeft)
        }
        expect(snapper.remembered == limit && surface.observed == Array(2...limit + 1) && surface.stops == 1,
               "the window snapped longest ago is let go of to make room: \(surface.stops)")
    }
    do {
        // Stopping forgets them all.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        snapper.setActive(false)
        expect(snapper.remembered == 0 && surface.observed.isEmpty && surface.stops == 1, "a snapper that stops lets go of its windows")
        expect(surface.handler == nil && !surface.watchingOtherButtons, "and of the mouse")
        surface.report(7)
        expect(surface.resized.isEmpty, "what they do then is none of its business")
    }

    // MARK: A display goes and comes back

    do {
        let (surface, snapper, log) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        expect(surface.placed.last?.frame == home && log.all == ["Snapped a window into display 2, zone 1"], "a window snapped on the second display")
        surface.wait(10)
        snapper.displaysChanged()
        surface.wait(10)
        expect(surface.placed.count == 1, "a change that takes no display away moves nothing")

        // The display is unplugged. macOS moves the window on to the other,
        // and says so a moment before it says the displays changed.
        surface.frames[7] = CGRect(x: 200, y: 25, width: 500, height: 775)
        surface.report(7)
        surface.wait(1)
        surface.screenAreas = [one]
        snapper.displaysChanged()
        surface.wait(60)
        expect(surface.placed.count == 1 && snapper.remembered == 1, "with its display away a window stays where macOS put it, and is remembered")
        pull(surface)
        surface.leftButtonDown = false
        expect(surface.resized.isEmpty && snapper.remembered == 1, "and may be moved about meanwhile")

        // Plugged in again, with the Dock now on it and space set around zones.
        let shorter = CGRect(x: 1000, y: 25, width: 1000, height: 700)
        surface.screenAreas = [one, ScreenArea(uuid: "two", bounds: two.bounds, usable: shorter)]
        snapper.spacing = ZoneSpacing(gap: 8, margin: 12)
        snapper.displaysChanged()
        surface.wait(2.9)
        expect(surface.placed.count == 1, "macOS is given three seconds to finish moving things about")
        surface.wait(0.1)
        expect(surface.placed.count == 2 && surface.placed.last?.window == 7, "then the window is put back")
        expect(surface.placed.last?.frame == CGRect(x: 1012, y: 37, width: 484, height: 676),
               "in its zone as that now is: \(String(describing: surface.placed.last?.frame))")
        expect(log.all.last == "Windows put back in their zones on a display that returned: 1", "the log says so: \(log.all)")
        surface.settle()
        surface.report(7)
        expect(snapper.remembered == 1 && surface.resized.isEmpty, "word of that move is Doc Lock's own")
        surface.wait(10)
        snapper.displaysChanged()
        surface.wait(10)
        expect(surface.placed.count == 2, "it is put back once")
        pull(surface)
        expect(surface.resized.first?.size == start.size, "and dragged out of its zone after all that, it still gets its old size")
    }
    do {
        // A window that filled two zones goes back across both.
        let (surface, snapper, _) = bench([one, two])
        snap(surface, snapper, at: CGPoint(x: 1505, y: 400))
        expect(surface.placed.last?.frame == two.usable, "a window across both zones of the second display")
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.screenAreas = [two, one]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == two.usable, "goes back across both, whatever order the displays are in now")
    }
    do {
        // The person would rather they stayed.
        let (surface, snapper, log) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        surface.screenAreas = [one]
        snapper.displaysChanged()
        snapper.putsWindowsBack = false
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 1 && log.all.count == 1, "with that switched off no window is put back")
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "and it is no longer in a zone, so it is forgotten")
    }
    do {
        // Closed while its display was away, without word of it.
        let (surface, snapper, _) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        surface.screenAreas = [one]
        snapper.displaysChanged()
        surface.frames[7] = nil
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 1 && snapper.remembered == 0 && surface.observed.isEmpty,
               "a window that has gone meanwhile is not put back, and is forgotten")
    }
    do {
        // The displays change again while macOS is being given its time.
        let (surface, snapper, _) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.wait(1)
        snapper.displaysChanged()
        surface.wait(2)
        expect(surface.placed.count == 1, "a second change starts the wait again")
        surface.wait(1)
        expect(surface.placed.count == 2, "and the window is put back three seconds after the last of them")
        surface.wait(10)
        expect(surface.placed.count == 2, "once")
    }
    do {
        // Back for a moment, and gone again before anything was put back.
        let (surface, snapper, _) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        surface.screenAreas = [one]
        snapper.displaysChanged()
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.screenAreas = [one]
        surface.wait(3)
        expect(surface.placed.count == 1 && snapper.remembered == 1, "a display gone again by then gets no window put back on it")
    }
    do {
        // A window moved by something else long before is no longer in its zone.
        let (surface, snapper, _) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        surface.frames[7] = start
        surface.report(7)
        expect(snapper.remembered == 1, "a window moved by something else is not forgotten at once: the displays may be changing")
        surface.wait(5)
        surface.screenAreas = [one]
        snapper.displaysChanged()
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "but when they change later it is")
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 1, "and it is not put back")
    }
    do {
        // The same of one that macOS then moves as its display goes: word of
        // that comes first, and makes the other move no less long ago.
        let (surface, snapper, _) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        surface.frames[7] = home.offsetBy(dx: 120, dy: 40)
        surface.report(7)
        surface.wait(600)
        unplugTwo(surface, snapper)
        expect(snapper.remembered == 0 && surface.observed.isEmpty,
               "a window that left its zone long ago is let go of when the displays change, whatever macOS did to it a moment before")
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 1, "and is not put back in a zone it was taken out of")
    }
    do {
        // A snapper that is gone by the time macOS has had its time.
        let surface = FakeSurface()
        surface.screenAreas = [one, two]
        surface.windowUnderPointer = 7
        surface.frames[7] = start
        var snapper: WindowSnapper<FakeSurface>? = WindowSnapper(surface: surface)
        snapper?.setActive(true)
        if let snapper { snap(surface, snapper, at: onTwo) }
        surface.wait(10)
        surface.screenAreas = [one]
        snapper?.displaysChanged()
        surface.screenAreas = [one, two]
        snapper?.displaysChanged()
        snapper = nil
        surface.wait(3)
        surface.report(7)
        expect(surface.placed.count == 1 && surface.stops == 0, "a snapper that is gone puts nothing back and hears nothing")
    }

    // MARK: A moment after a window is put in its zone

    do {
        // An app that keeps its windows' moves to itself.
        let (surface, snapper, log) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        land(surface)
        surface.settle()
        expect(snapper.remembered == 1 && surface.observed == [7], "to begin with the window is remembered like any other")
        surface.wait(0.9375)
        expect(snapper.remembered == 1, "for a second its app is given time to say that the window moved")
        surface.wait(0.125)
        expect(snapper.remembered == 0 && surface.observed.isEmpty && surface.stops == 1,
               "a window that moved without a word from its app is let go of: it could not be followed out of its zone")
        expect(surface.placed.count == 1 && log.all == ["Snapped a window into display 1, zone 2"], "it stays snapped all the same")
        surface.wait(2)
        pull(surface)
        expect(surface.resized.isEmpty, "and gets no size back when it is dragged away")
    }
    do {
        // One that has not moved has had nothing to say.
        let (surface, snapper, _) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        land(surface)
        let asked = surface.framesAsked
        surface.wait(2)
        expect(surface.framesAsked == asked + 1, "the window is looked at a moment after it was to move")
        expect(snapper.remembered == 1 && surface.observed == [7], "a window that stays where it was dropped is no proof that its app keeps quiet")
    }
    do {
        // What the app made of its zone is learned though it says nothing more.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.frames[7] = CGRect(x: 500, y: 25, width: 494, height: 770)
        surface.wait(2)
        pull(surface)
        expect(surface.resized.first?.size == start.size, "a window sized in steps by its app is known by the size it really has: \(surface.resized)")
    }
    do {
        // Closed within the second, with no word of it.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.frames[7] = nil
        surface.wait(2)
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "a window gone a moment after it was snapped is forgotten")
    }
    do {
        // Too busy to say where it is, a moment after: nothing is made of that.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.answerDelay = 0.25
        surface.wait(2)
        surface.answerDelay = 0
        expect(snapper.remembered == 1 && surface.observed == [7], "an app slow to say where its window went keeps its window")
        surface.wait(2)
        pull(surface)
        expect(surface.resized.first?.size == start.size, "which still gets its size back")
    }
    do {
        // Snapped again before the moment is up.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(0.5)
        snap(surface, snapper, at: inLeft)
        let asked = surface.framesAsked
        surface.wait(0.75)
        expect(surface.framesAsked == asked, "a window snapped again is not looked at for the first time's sake")
        surface.wait(0.5)
        expect(surface.framesAsked == asked + 1 && snapper.remembered == 1, "only for the second's")
    }
    do {
        // Let go of before the moment is up.
        let (surface, snapper, _) = bench([one])
        surface.owners[7] = "com.example.editor"
        snap(surface, snapper, at: inRight)
        snapper.excluded = ["com.example.editor"]
        let asked = surface.framesAsked
        surface.wait(2)
        expect(surface.framesAsked == asked, "a window let go of meanwhile is not looked at either")
    }
    do {
        // A snapper that is gone before the moment is up.
        let surface = FakeSurface()
        surface.screenAreas = [one]
        surface.windowUnderPointer = 7
        surface.frames[7] = start
        var snapper: WindowSnapper<FakeSurface>? = WindowSnapper(surface: surface)
        snapper?.setActive(true)
        if let snapper { snap(surface, snapper, at: inRight) }
        let asked = surface.framesAsked
        snapper = nil
        surface.wait(2)
        expect(surface.framesAsked == asked, "a snapper that is gone looks at nothing")
    }

    do {
        // The second that word of a window's move is Doc Lock's own runs
        // from when the window is put in its place, a moment after the drop.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(0.95)
        pull(surface)
        expect(surface.resized.isEmpty && snapper.remembered == 1, "a second after the drop, word of the window moving is still of its being put in its zone")
        surface.leftButtonDown = false
        surface.wait(0.0625)
        pull(surface)
        expect(surface.resized.count == 1 && snapper.remembered == 0, "a second after it was put there, it is word of a drag")
    }
    do {
        // On a clock that never says the same thing twice, as a real one
        // does not, a window is known a moment later all the same.
        let (surface, snapper, _) = bench([one])
        surface.ticking = true
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        land(surface)
        surface.settle()
        surface.wait(1.25)
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "a window is looked at a moment after it is snapped, whatever the clock said meanwhile")
    }

    // MARK: Dragged out by a pointer that the window no longer reaches

    do {
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inLeft)
        surface.wait(2)
        // From here on a window is under the pointer only where it is.
        surface.findsWindowsByFrame = true
        // Taken hold of near its right end with no key held, and dragged.
        surface.leftButtonDown = true
        surface.pointer = CGPoint(x: 470, y: 40)
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        expect(surface.lookups == 1, "a plain drag looks nothing up: \(surface.lookups)")
        surface.frames[7] = leftHalf.offsetBy(dx: 60, dy: 20)
        surface.pointer = CGPoint(x: 530, y: 60)
        snapper.handle(event(.dragged))
        surface.report(7)
        expect(surface.resized.last?.size == start.size, "dragged out of its zone, the window gets its size back")
        // Its app does as asked. The top left corner stays where it is, and
        // the window now ends well short of the pointer.
        surface.frames[7] = CGRect(x: 60, y: 45, width: 400, height: 300)
        expect(surface.window(at: surface.pointer) == nil, "which leaves the pointer off the window it is dragging")
        let lookups = surface.lookups
        // Shift is held, to drop it into another zone.
        snapper.handle(event(.flagsChanged, shift))
        expect(surface.lookups == lookups, "the window being dragged is known, and is not looked for under the pointer")
        surface.frames[7] = CGRect(x: 330, y: 385, width: 400, height: 300)
        surface.pointer = inRight
        snapper.handle(event(.dragged, shift))
        expect(surface.shown != nil && surface.highlighted?.frame == rightHalf, "so the zones appear for it")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.count == 2 && surface.placed.last?.window == 7 && surface.placed.last?.frame == rightHalf,
               "and it can be dropped into another zone")

        // The next press starts afresh, over no window at all.
        surface.settle()
        surface.report(7)
        surface.leftButtonDown = true
        surface.pointer = CGPoint(x: 100, y: 600)
        let before = surface.lookups
        snapper.handle(event(.down, shift))
        snapper.handle(event(.dragged, shift))
        snapper.handle(event(.dragged, shift))
        expect(surface.lookups == before + 1 && surface.shown == nil, "at the next press the pointer is looked under again: \(surface.lookups - before)")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.count == 2, "and with no window there, nothing snaps")
    }

    // MARK: The Dock comes to a display, or leaves it

    let docked = ScreenArea(uuid: "one", bounds: bounds, usable: CGRect(x: 0, y: 25, width: 1000, height: 700))
    let rightAboveDock = CGRect(x: 500, y: 25, width: 500, height: 700)
    /// Where window 7 is after something moved it out of the right half.
    let astray = rightHalf.offsetBy(dx: -200, dy: 0)

    do {
        let (surface, snapper, log) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        let asked = surface.framesAsked
        expect(surface.arranged == 0, "a while after a snap nothing is waiting to be done")
        snapper.areasChanged()
        expect(surface.framesAsked == asked && surface.placed.count == 1, "with the display as it was, no window is asked after or moved")
        expect(surface.arranged == 0, "and with nothing moved, nothing is arranged to be looked at later")

        // The Dock comes to the display, with no other word of it.
        surface.screenAreas = [docked]
        snapper.areasChanged()
        expect(surface.placed.count == 2 && surface.placed.last?.window == 7 && surface.placed.last?.frame == rightAboveDock,
               "a window in a zone is fitted there and then to the zone as it now is, clear of the Dock: \(String(describing: surface.placed.last?.frame))")
        expect(log.all.last == "Windows fitted to their zones again: 1" && snapper.remembered == 1, "which the log says: \(log.all)")
        surface.settle()
        surface.report(7)
        snapper.areasChanged()
        expect(surface.placed.count == 2, "once")

        // And leaves it again.
        surface.wait(10)
        surface.screenAreas = [one]
        snapper.areasChanged()
        expect(surface.placed.count == 3 && surface.placed.last?.frame == rightHalf, "when the Dock leaves, the window has its whole zone again")
        surface.settle()
        surface.report(7)
        surface.wait(2)
        pull(surface)
        expect(surface.resized.first?.size == start.size, "and dragged out after all that, it still gets its old size")
    }
    do {
        // Not where it was put, and its app never said.
        let (surface, snapper, log) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.frames[7] = astray
        surface.screenAreas = [docked]
        snapper.areasChanged()
        expect(surface.placed.count == 1 && log.all.count == 1,
               "a window found elsewhere than it was put, with no word of it from its app, is not fitted, nor anything said of fitting")
        expect(snapper.remembered == 1 && surface.observed == [7] && surface.arranged == 0,
               "something else moved it, as far as can be told: it is left where it is, like one whose app said so")
        // The Dock leaves and comes again.
        surface.wait(10)
        let asked = surface.framesAsked
        surface.screenAreas = [one]
        snapper.areasChanged()
        surface.screenAreas = [docked]
        snapper.areasChanged()
        expect(surface.placed.count == 1 && surface.framesAsked == asked, "from then on it is in no zone, and is neither fitted nor asked after")
        snapper.displaysChanged()
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "and when the displays next change, it is forgotten")
    }
    do {
        // Moved out of its zone by something else, with word of it.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.frames[7] = astray
        surface.report(7)
        surface.screenAreas = [docked]
        let asked = surface.framesAsked
        snapper.areasChanged()
        expect(surface.placed.count == 1 && snapper.remembered == 1 && surface.framesAsked == asked,
               "a window that something else has moved out of its zone is left where it is, and not asked after")
    }
    do {
        // The person would rather windows stayed where they are.
        let (surface, snapper, _) = bench([one])
        snapper.putsWindowsBack = false
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [docked]
        let asked = surface.framesAsked
        snapper.areasChanged()
        expect(surface.placed.count == 1 && snapper.remembered == 1 && surface.framesAsked == asked,
               "with that switched off no window is fitted again, though it is still in its zone")
        snapper.putsWindowsBack = true
        snapper.areasChanged()
        expect(surface.placed.count == 2 && surface.placed.last?.frame == rightAboveDock, "switched on, it is, the next time the displays are looked at")
    }
    do {
        // With nothing in a zone the displays are not even looked at.
        let (surface, snapper, _) = bench([one])
        let read = surface.areasRead
        snapper.areasChanged()
        expect(surface.areasRead == read, "with no window in a zone there is nothing to look at")
        snap(surface, snapper, at: inRight)
        let again = surface.areasRead
        snapper.areasChanged()
        expect(surface.areasRead == again + 1, "with one, the displays are looked at")
    }
    do {
        // Put back on a display that returns, and the Dock brought there
        // afterwards, as Doc Lock brings it.
        let (surface, snapper, log) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.wait(60)
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        let asked = surface.framesAsked
        snapper.areasChanged()
        expect(surface.framesAsked == asked && surface.placed.count == 1, "while macOS is being given its time, nothing is done sooner")
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == home, "the window is put back, at the full height of a display with no Dock")
        surface.settle()
        surface.report(7)
        // Half a second later the Dock is there.
        surface.wait(0.5)
        surface.screenAreas = [one, ScreenArea(uuid: "two", bounds: two.bounds, usable: CGRect(x: 1000, y: 25, width: 1000, height: 700))]
        let before = surface.framesAsked
        snapper.areasChanged()
        expect(surface.placed.count == 2 && surface.framesAsked == before,
               "a window that was only just put back is not moved again there and then, nor asked after")
        surface.wait(2.9375)
        expect(surface.placed.count == 2, "it waits its turn, three seconds on")
        surface.wait(0.0625)
        expect(surface.placed.count == 3 && surface.placed.last?.frame == CGRect(x: 1000, y: 25, width: 500, height: 700),
               "and is fitted again then, clear of the Dock: \(String(describing: surface.placed.last?.frame))")
        expect(log.all.suffix(2) == ["Windows put back in their zones on a display that returned: 1", "Windows fitted to their zones again: 1"],
               "the log tells of both: \(log.all)")
        surface.settle()
        surface.report(7)
        surface.wait(2)
        expect(snapper.remembered == 1, "and the window is still in its zone")
    }
    do {
        // A window that has never been heard of, fitted again, and moving
        // this time without a word.
        let (surface, snapper, _) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        land(surface)
        surface.wait(10)
        expect(snapper.remembered == 1, "a window that did not move when it was snapped is still remembered")
        surface.screenAreas = [docked]
        snapper.areasChanged()
        expect(surface.placed.count == 2, "it is where it was last seen, and is fitted to its zone")
        surface.settle()
        surface.wait(1)
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "moving then without a word from its app, it is let go of")
    }

    do {
        // On a clock that never says the same thing twice, as a real one
        // does not.
        let (surface, snapper, _) = bench([one, two])
        surface.ticking = true
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.wait(60)
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.wait(3.25)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == home, "a window is put back when its display returns")
        // Its app makes the window a little smaller than asked, and says
        // nothing of it.
        surface.frames[7] = CGRect(x: 1000, y: 25, width: 494, height: 770)
        surface.wait(1.25)
        surface.wait(10)
        pull(surface)
        expect(surface.resized.first?.size == start.size,
               "looked at a moment after it was put back, it is known by the size it really has: \(surface.resized)")
    }

    // MARK: Doc Lock's own moves, and how long they take

    do {
        // Moving windows takes time, and word of each move comes only when
        // all of them have been moved.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        for window in [8, 9] {
            surface.windowUnderPointer = window
            surface.frames[window] = start
            snap(surface, snapper, at: inLeft)
        }
        surface.wait(10)
        surface.moveTime = 0.5
        surface.screenAreas = [docked]
        snapper.areasChanged()
        surface.moveTime = 0
        expect(surface.placed.count == 6 && surface.placed.suffix(3).map(\.window) == [7, 8, 9], "three windows are fitted, one after the other")
        // Their apps do as asked, but for one that will not make its window
        // that narrow, and say so now: a second and a half after the first
        // window was asked where it was.
        let stubborn = CGRect(x: 0, y: 25, width: 560, height: 700)
        surface.frames[7] = rightAboveDock
        surface.frames[8] = CGRect(x: 0, y: 25, width: 500, height: 700)
        surface.frames[9] = stubborn
        [7, 8, 9].forEach { surface.report($0) }
        surface.wait(2)
        expect(snapper.remembered == 3 && surface.resized.isEmpty, "all three are still in their zones")
        // The Dock leaves again.
        surface.wait(10)
        surface.screenAreas = [one]
        snapper.areasChanged()
        expect(surface.placed.count == 9 && surface.placed.suffix(3).map(\.frame) == [rightHalf, leftHalf, leftHalf],
               "word of Doc Lock's own moves is not taken for anything else moving them, however long the moves took: \(surface.placed.count)")
    }
    do {
        // Word that comes late, or once more, of a move that is known.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.report(7)
        surface.screenAreas = [docked]
        snapper.areasChanged()
        expect(surface.placed.count == 2 && surface.placed.last?.frame == rightAboveDock,
               "late word of a window that is where it was put is not word of something else moving it: it is still fitted")
        surface.settle()
        surface.report(7)
        surface.wait(10)
        // The person is at work in the window when its app says so again.
        surface.leftButtonDown = true
        surface.pointer = CGPoint(x: 760, y: 400)
        surface.report(7)
        expect(surface.resized.isEmpty && snapper.remembered == 1, "nor, with the button down inside it, of its being dragged out of its zone")
    }
    do {
        // On a busy Mac a window is moved later than it was due.
        let (surface, snapper, _) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        surface.wait(0.5)
        expect(surface.placed.count == 1 && surface.placed.last?.frame == rightHalf, "a window dropped over a zone is moved there, late as it is")
        surface.frames[7] = CGRect(x: 440, y: 25, width: 560, height: 775)
        let asked = surface.framesAsked
        surface.wait(0.9375)
        expect(surface.framesAsked == asked, "it is looked at a second after it was moved, and not a second after that was due")
        surface.report(7)
        surface.wait(0.0625)
        expect(surface.framesAsked == asked + 2, "which it then is")
        surface.wait(2)
        pull(surface)
        expect(surface.resized.first?.size == start.size,
               "word within a second of the window being moved is word of that: what its app made of the zone is known when it is dragged out")
    }
    do {
        // Closed in the moment between being dropped and being moved.
        let (surface, snapper, _) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        surface.report(7, closed: true)
        land(surface)
        expect(surface.placed.count == 1 && snapper.remembered == 0, "a window forgotten as it was dropped is still moved as it was asked to be")
        expect(surface.arranged == 0, "but nothing is arranged to look at it afterwards")
    }
    do {
        // Dropped again before it has been moved.
        let (surface, snapper, _) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        surface.wait(0.03125)
        drag(surface, snapper, to: inLeft, shift)
        release(surface, snapper, shift)
        expect(surface.placed.isEmpty && surface.arranged == 2 && snapper.remembered == 1, "dropped twice in a moment, a window is to be moved twice")
        surface.wait(0.03125)
        expect(surface.placed.count == 1 && surface.placed.last?.frame == rightHalf && surface.arranged == 1,
               "the first move is made, with nothing arranged for after it: the second is still to come")
        surface.wait(0.03125)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == leftHalf && surface.arranged == 1,
               "then the second, after which the window is to be looked at")
        surface.settle()
        surface.report(7)
        surface.wait(2)
        pull(surface)
        expect(surface.resized.first?.size == start.size, "and it is in the zone it was dropped over last, with its own size to get back")
    }

    // MARK: A window that Doc Lock has only just moved

    do {
        // The Dock comes between a window being dropped and its being moved.
        let (surface, snapper, _) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        surface.screenAreas = [docked]
        let asked = surface.framesAsked
        snapper.areasChanged()
        expect(surface.placed.isEmpty && surface.framesAsked == asked && snapper.remembered == 1,
               "a window on its way into a zone is not asked after, nor fitted: it is not there yet")
        land(surface)
        expect(surface.placed.count == 1 && surface.placed.last?.frame == rightHalf, "it goes where it was dropped")
        surface.settle()
        surface.report(7)
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == rightAboveDock, "and is fitted, clear of the Dock, at the turn that follows")
    }
    do {
        // A Mac too busy to move a window when that was due. The Dock comes
        // a second after the window was dropped, and it has still not moved.
        let (surface, snapper, _) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        release(surface, snapper, shift)
        surface.now += 1
        surface.screenAreas = [docked]
        let asked = surface.framesAsked
        snapper.areasChanged()
        expect(surface.placed.isEmpty && surface.framesAsked == asked && snapper.remembered == 1,
               "a window is on its way from when it was to be moved, a moment after it was dropped: a second after the drop it is still left be")
        surface.wait(0)
        expect(surface.placed.count == 1 && surface.placed.last?.frame == rightHalf, "it goes where it was dropped when the Mac gets to it")
        surface.settle()
        surface.report(7)
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == rightAboveDock, "and is fitted, clear of the Dock, at the turn that follows")
    }
    do {
        // Fitted, to an app that will not make its window as narrow as
        // asked. The Dock leaves again before the app has said so.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [docked]
        snapper.areasChanged()
        expect(surface.placed.count == 2, "a window is fitted as the Dock comes")
        surface.frames[7] = CGRect(x: 440, y: 25, width: 560, height: 700)
        surface.wait(0.5)
        surface.screenAreas = [one]
        snapper.areasChanged()
        expect(surface.placed.count == 2 && snapper.remembered == 1,
               "half a second on it is not judged by where it is: what its app made of the move is not known yet")
        surface.wait(3)
        expect(surface.placed.count == 3 && surface.placed.last?.frame == rightHalf && snapper.remembered == 1,
               "once that is known, the window is fitted from where its app put it")
    }
    do {
        // A second after it was moved, a window is looked at like any other.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [docked]
        snapper.areasChanged()
        surface.settle()
        surface.report(7)
        surface.wait(1)
        surface.screenAreas = [one]
        snapper.areasChanged()
        expect(surface.placed.count == 3 && surface.placed.last?.frame == rightHalf, "a second after a window was moved, it is fitted there and then")
    }

    // MARK: Late once, and then not asked again

    do {
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [docked]
        surface.answerDelay = 0.25
        snapper.areasChanged()
        surface.answerDelay = 0
        expect(surface.placed.count == 1 && snapper.remembered == 1 && surface.arranged == 1, "an app that is slow once is to be asked again")
        // The Dock goes back before it is.
        surface.screenAreas = [one]
        let asked = surface.framesAsked
        surface.wait(3)
        expect(surface.framesAsked == asked && surface.arranged == 0, "with the display as it was again, the window is not asked after")
        // Much later the Dock comes again, and the app is slow once more.
        surface.wait(3600)
        surface.screenAreas = [docked]
        surface.answerDelay = 0.25
        snapper.areasChanged()
        surface.answerDelay = 0
        expect(snapper.remembered == 1 && surface.observed == [7], "slow again an hour later is slow for the first time again: the window is not let go of")
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == rightAboveDock, "and is fitted when its app is asked again")
    }
    do {
        // The same when the person has meanwhile said that windows are to stay.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [docked]
        surface.answerDelay = 0.25
        snapper.areasChanged()
        snapper.putsWindowsBack = false
        let asked = surface.framesAsked
        surface.wait(3)
        expect(surface.framesAsked == asked && snapper.remembered == 1, "with that switched off the window is not asked after again")
        snapper.putsWindowsBack = true
        snapper.areasChanged()
        surface.answerDelay = 0
        expect(snapper.remembered == 1 && surface.arranged == 1, "switched on again, an app that is slow is slow for the first time")
    }

    // MARK: Word of the Dock before word of the displays

    do {
        // The displays are where they were: one of them went and came back
        // while the Mac slept. macOS has moved the window meanwhile and the
        // Dock with it, and word of the Dock is the first to come.
        let (surface, snapper, log) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        surface.frames[7] = CGRect(x: 200, y: 25, width: 500, height: 775)
        surface.screenAreas = [one, ScreenArea(uuid: "two", bounds: two.bounds, usable: CGRect(x: 1000, y: 25, width: 1000, height: 700))]
        snapper.areasChanged()
        expect(surface.placed.count == 1 && snapper.remembered == 1 && surface.observed == [7],
               "a window found out of its place, when only the Dock seems to have moved, is left where it is and not let go of")
        // Then word of the displays, and of the window.
        snapper.displaysChanged()
        surface.report(7)
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == CGRect(x: 1000, y: 25, width: 500, height: 700),
               "word a moment later that the displays changed shows it was macOS: the window goes back in its zone: \(String(describing: surface.placed.last?.frame))")
        expect(log.all.last == "Windows fitted to their zones again: 1", "which the log says: \(log.all)")
    }

    do {
        // A display returns, and the first that is heard of it is that the
        // Dock may have moved.
        let (surface, snapper, _) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.wait(60)
        surface.screenAreas = [one, two]
        snapper.areasChanged()
        expect(surface.placed.count == 1, "with the displays other than they were, macOS is given its time whatever the word was")
        snapper.displaysChanged()
        surface.wait(2.5)
        expect(surface.placed.count == 1, "all of it")
        surface.wait(0.5)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == home, "and then the window is put back")
    }
    do {
        // No word of the displays comes at all.
        let (surface, snapper, log) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        surface.frames[7] = CGRect(x: 200, y: 25, width: 500, height: 775)
        surface.report(7)
        surface.screenAreas = [one]
        snapper.areasChanged()
        surface.wait(60)
        expect(surface.placed.count == 1 && snapper.remembered == 1, "a window whose display went is kept, though only the Dock was spoken of")
        pull(surface)
        surface.leftButtonDown = false
        expect(surface.resized.isEmpty && snapper.remembered == 1, "and is known to be away")
        surface.screenAreas = [one, two]
        snapper.areasChanged()
        expect(surface.placed.count == 1, "when the display is there again macOS is given its time")
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == home, "and then the window is put back")
        expect(log.all.last == "Windows put back in their zones on a display that returned: 1", "which the log says: \(log.all)")
    }
    do {
        // A display changes shape, and macOS moves the window to keep it on
        // the display. The first word of it is of the Dock.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                                          usable: CGRect(x: 0, y: 25, width: 800, height: 575))]
        surface.frames[7] = CGRect(x: 300, y: 25, width: 500, height: 575)
        surface.report(7)
        snapper.areasChanged()
        expect(surface.placed.count == 1 && snapper.remembered == 1,
               "the window is not let go of for where macOS put it, nor fitted before macOS has finished")
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == CGRect(x: 400, y: 25, width: 400, height: 575),
               "and is fitted to its zone once it has: \(String(describing: surface.placed.last?.frame))")
    }
    do {
        // While macOS is being given its time the displays may go on
        // changing, and that does not start the wait again.
        let (surface, snapper, _) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.wait(60)
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        // The first display turns out narrower, with no word of it.
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: CGRect(x: 0, y: 0, width: 900, height: 800),
                                          usable: CGRect(x: 0, y: 25, width: 900, height: 775)), two]
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == home, "the turn that was arranged is the one that sees to it")
    }

    // MARK: A display changes under its windows

    do {
        // It changes shape. macOS moves the window to keep it on the display,
        // and that is not held against it.
        let (surface, snapper, log) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                                          usable: CGRect(x: 0, y: 25, width: 800, height: 575))]
        snapper.displaysChanged()
        surface.frames[7] = CGRect(x: 300, y: 25, width: 500, height: 575)
        surface.report(7)
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == CGRect(x: 400, y: 25, width: 400, height: 575),
               "a window on a display that changed shape is fitted to its zone as that now is: \(String(describing: surface.placed.last?.frame))")
        expect(log.all.last == "Windows fitted to their zones again: 1", "which the log says: \(log.all)")
    }
    do {
        // The same, with its app too busy to say where the window is the
        // first time round.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [ScreenArea(uuid: "one", bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                                          usable: CGRect(x: 0, y: 25, width: 800, height: 575))]
        snapper.displaysChanged()
        surface.frames[7] = CGRect(x: 300, y: 25, width: 500, height: 575)
        surface.report(7)
        surface.answerDelay = 0.25
        surface.wait(3)
        surface.answerDelay = 0
        expect(surface.placed.count == 1 && snapper.remembered == 1, "asked too soon for its app, the window waits its turn")
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == CGRect(x: 400, y: 25, width: 400, height: 575),
               "and what macOS did to it is still not held against it then")
    }
    do {
        // Another display is plugged in to the left, and this one is further
        // along among them. Its windows move with it.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        let newcomer = ScreenArea(uuid: "zero", bounds: bounds, usable: usable)
        surface.screenAreas = [newcomer, two.renamed("one")]
        surface.frames[7] = rightHalf.offsetBy(dx: 1000, dy: 0)
        surface.report(7)
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 1 && snapper.remembered == 1, "a window that moved with its display is in its zone already, and is not moved")
        // From then on its place is known where the display now is.
        surface.wait(10)
        surface.screenAreas = [newcomer, ScreenArea(uuid: "one", bounds: two.bounds, usable: CGRect(x: 1000, y: 25, width: 1000, height: 700))]
        snapper.areasChanged()
        expect(surface.placed.count == 2 && surface.placed.last?.frame == CGRect(x: 1500, y: 25, width: 500, height: 700),
               "so that it is fitted there when the Dock comes: \(String(describing: surface.placed.last?.frame))")
    }
    do {
        // The same with windows left alone, until the person would have them
        // kept in their zones after all.
        let (surface, snapper, _) = bench([one])
        snapper.putsWindowsBack = false
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [ScreenArea(uuid: "zero", bounds: bounds, usable: usable), two.renamed("one")]
        snapper.displaysChanged()
        surface.frames[7] = rightHalf.offsetBy(dx: 1000, dy: 0)
        surface.report(7)
        surface.wait(60)
        snapper.putsWindowsBack = true
        snapper.areasChanged()
        expect(surface.placed.count == 1 && snapper.remembered == 1,
               "a window is where it was put if it is where it was on its display, wherever the display is now")
    }
    do {
        // The displays change with nothing in a zone. That is over and done
        // with, and no excuse for a window snapped afterwards.
        let (surface, snapper, _) = bench([one])
        snapper.displaysChanged()
        surface.wait(3)
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.frames[7] = astray
        surface.screenAreas = [docked]
        snapper.areasChanged()
        expect(surface.placed.count == 1 && snapper.remembered == 1 && surface.arranged == 0,
               "a change of displays long over excuses no window found out of its place: it is not put back in its zone")
    }
    do {
        // Nor is one that the windows have been gone through since.
        let (surface, snapper, _) = bench([one, two])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        surface.screenAreas = [one]
        snapper.displaysChanged()
        surface.wait(13)
        surface.frames[7] = astray
        surface.screenAreas = [docked]
        snapper.areasChanged()
        expect(surface.placed.count == 1 && snapper.remembered == 1 && surface.arranged == 0,
               "once the windows have been gone through, a change of displays is over")
    }

    // MARK: A window that fills several zones

    do {
        // Beside a narrow zone, each zone is set in on its own: the window
        // goes back where it was dropped.
        let narrow = ZoneLayout(id: "narrow", name: "Narrow", zones: [CGRect(x: 0, y: 0, width: 0.06, height: 1),
                                                                      CGRect(x: 0.06, y: 0, width: 0.94, height: 1)])
        let (surface, snapper, _) = bench([one, two])
        snapper.layout = { _, _ in narrow }
        snapper.spacing = ZoneSpacing(gap: 0, margin: 32)
        snap(surface, snapper, at: CGPoint(x: 1065, y: 400))
        let dropped = CGRect(x: 1015, y: 57, width: 953, height: 711)
        expect(surface.placed.last?.frame == dropped, "a window dropped across a narrow zone and its neighbour: \(String(describing: surface.placed.last?.frame))")
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == dropped, "goes back exactly where it was dropped")
    }

    // MARK: A monitor that comes back under another UUID

    do {
        let (surface, snapper, log) = bench([one, two])
        let three = two.renamed("three")
        var asked: [String] = []
        snapper.returnedAs = { asked.append($0); return $0 == "two" ? "three" : nil }
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.wait(60)
        expect(asked == ["two"] && surface.placed.count == 1 && snapper.remembered == 1,
               "a display that went is asked after, and while what it came back as is not connected its windows wait: \(asked)")
        surface.screenAreas = [one, three]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == home, "back under another UUID, the monitor has its windows put back all the same")
        expect(log.all.last == "Windows put back in their zones on a display that returned: 1", "which the log says: \(log.all)")
        surface.settle()
        surface.report(7)
        // From then on they are that display's.
        surface.wait(10)
        asked = []
        surface.screenAreas = [one, three, ScreenArea(uuid: "two", bounds: bounds.offsetBy(dx: 2000, dy: 0), usable: usable.offsetBy(dx: 2000, dy: 0))]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 2 && asked.isEmpty, "a display with the old UUID that turns up later gets none of them, and nothing is asked")
        surface.wait(10)
        pull(surface)
        expect(surface.resized.first?.size == start.size, "and dragged out, the window has its old size back")
    }
    do {
        // What a monitor is said to have come back as is not connected, as
        // far as can be seen. Its windows stay its own, for when it returns
        // as it was.
        let (surface, snapper, _) = bench([one, two])
        snapper.returnedAs = { $0 == "two" ? "three" : nil }
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.wait(60)
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == home,
               "back under its own UUID after all, a monitor has its windows put back")
    }
    do {
        // What a display says about itself may come late.
        let (surface, snapper, log) = bench([one, two])
        var known = false
        snapper.returnedAs = { known && $0 == "two" ? "three" : nil }
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.screenAreas = [one, two.renamed("three")]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 1 && snapper.remembered == 1, "a display not known for the monitor that left gets none of its windows")
        surface.wait(60)
        known = true
        snapper.areasChanged()
        expect(surface.placed.count == 2 && surface.placed.last?.frame == home,
               "once it is known for it, it does, though the displays have not changed again")
        expect(log.all.last == "Windows put back in their zones on a display that returned: 1", "as a window put back: \(log.all)")
    }

    // MARK: Several windows, and apps that are slow to answer

    do {
        // Two windows of one app that is not answering, one of another, and
        // two of apps that go by no name.
        let (surface, snapper, _) = bench([one, two])
        surface.owners = [7: "com.example.editor", 8: "com.example.editor", 9: "com.example.other"]
        let windows = [7, 8, 9, 10, 11]
        for window in windows {
            surface.windowUnderPointer = window
            surface.frames[window] = start
            snap(surface, snapper, at: onTwo)
        }
        surface.wait(10)
        expect(snapper.remembered == 5, "five windows in zones on the second display")
        for window in windows {
            surface.frames[window] = CGRect(x: 200, y: 25, width: 500, height: 775)
            surface.report(window)
        }
        surface.screenAreas = [one]
        snapper.displaysChanged()
        surface.wait(60)

        surface.screenAreas = [one, two]
        surface.delays = [7: 0.25, 8: 0.25, 10: 0.25, 11: 0.25]
        snapper.displaysChanged()
        var asked = surface.asked.count
        surface.wait(3)
        expect(Array(surface.asked.dropFirst(asked)) == [7, 9, 10, 11],
               "an app that is late with one answer is not asked after its other window in that round: \(surface.asked.dropFirst(asked))")
        expect(surface.placed.count == 6 && surface.placed.last?.window == 9 && snapper.remembered == 5,
               "the window of the app that answers is put back, and the others wait")

        // The next round. One app has caught up, and one of the nameless has not.
        surface.delays = [10: 0.25]
        asked = surface.asked.count
        surface.wait(2)
        // Half a second on, the window just put back is looked at, and no other.
        expect(Array(surface.asked.dropFirst(asked)) == [9], "the window that was moved is looked at a moment later: \(surface.asked.dropFirst(asked))")
        asked = surface.asked.count
        surface.wait(1.25)
        expect(Array(surface.asked.dropFirst(asked)) == [7, 8, 10, 11], "in the next round every window still waiting is asked after")
        expect(surface.placed.suffix(3).map(\.window) == [7, 8, 11] && snapper.remembered == 4,
               "those whose apps answer now are put back, and the one late twice running is let go of")
        expect(surface.observed == [7, 8, 9, 11], "and followed no more")
    }
    do {
        // An app that never catches up loses all its windows at its second
        // turn, for the asking of one.
        let (surface, snapper, _) = bench([one, two])
        surface.owners = [7: "com.example.editor", 8: "com.example.editor"]
        for window in [7, 8] {
            surface.windowUnderPointer = window
            surface.frames[window] = start
            snap(surface, snapper, at: onTwo)
        }
        surface.wait(10)
        for window in [7, 8] {
            surface.frames[window] = CGRect(x: 200, y: 25, width: 500, height: 775)
            surface.report(window)
        }
        surface.screenAreas = [one]
        snapper.displaysChanged()
        surface.screenAreas = [one, two]
        surface.delays = [7: 0.25, 8: 0.25]
        snapper.displaysChanged()
        let asked = surface.asked.count
        surface.wait(3)
        surface.wait(3)
        expect(Array(surface.asked.dropFirst(asked)) == [7, 7] && snapper.remembered == 0 && surface.observed.isEmpty,
               "an app late twice running has all its windows let go of, having been asked after one: \(surface.asked.dropFirst(asked))")
    }
    do {
        // Two windows of one app put back together, and the app too busy a
        // moment later to say where the first went.
        let (surface, snapper, _) = bench([one, two])
        surface.owners = [7: "com.example.editor", 8: "com.example.editor"]
        for window in [7, 8] {
            surface.windowUnderPointer = window
            surface.frames[window] = start
            snap(surface, snapper, at: onTwo)
        }
        surface.wait(10)
        for window in [7, 8] {
            surface.frames[window] = CGRect(x: 200, y: 25, width: 500, height: 775)
            surface.report(window)
        }
        surface.screenAreas = [one]
        snapper.displaysChanged()
        surface.screenAreas = [one, two]
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.suffix(2).map(\.window) == [7, 8], "both are put back")
        surface.delays = [7: 0.25, 8: 0.25]
        let asked = surface.asked.count
        surface.wait(1)
        expect(Array(surface.asked.dropFirst(asked)) == [7] && snapper.remembered == 2,
               "looked at a moment later, the app is asked after one window and spared the other: \(surface.asked.dropFirst(asked))")
    }

    // MARK: Apps whose windows are left alone

    do {
        let (surface, snapper, _) = bench([one])
        surface.owners[7] = "com.example.editor"
        snapper.excluded = ["com.example.editor"]
        drag(surface, snapper, to: inLeft, shift)
        expect(surface.shown == nil && surface.lookups == 1, "a window of an app that is left alone brings up no zones, and is looked up once")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.isEmpty, "and is not snapped")

        surface.owners[7] = "com.example.other"
        drag(surface, snapper, to: inLeft, shift)
        expect(surface.shown != nil, "a window of any other app is")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.count == 1, "and snaps")

        surface.owners[7] = nil
        surface.frames[7] = start
        drag(surface, snapper, to: inLeft, shift)
        expect(surface.shown != nil, "as is a window of an app with no name to go by")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.count == 2, "which snaps too")

        // Nothing under the pointer that could be snapped.
        let lookups = surface.lookups
        surface.windowUnderPointer = nil
        surface.leftButtonDown = true
        snapper.handle(event(.down, shift))
        snapper.handle(event(.dragged, shift))
        snapper.handle(event(.dragged, shift))
        expect(surface.shown == nil && surface.lookups == lookups + 1, "where there is no window, none is asked after twice")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.count == 2, "and nothing snaps")
    }
    do {
        // An app added to the list while its windows are in zones.
        let (surface, snapper, _) = bench([one])
        surface.owners = [7: "com.example.editor", 8: "com.example.other"]
        snap(surface, snapper, at: inLeft)
        surface.windowUnderPointer = 8
        surface.frames[8] = start
        snap(surface, snapper, at: inRight)
        surface.windowUnderPointer = 9
        surface.frames[9] = start
        snap(surface, snapper, at: inLeft)
        expect(snapper.remembered == 3 && surface.observed == [7, 8, 9], "three windows in zones, of two apps and of none")

        snapper.excluded = ["com.example.unheard-of"]
        expect(snapper.remembered == 3 && surface.stops == 0, "leaving another app alone changes nothing for them")
        snapper.excluded = ["com.example.unheard-of", "com.example.editor"]
        expect(snapper.remembered == 2 && surface.observed == [8, 9] && surface.stops == 1,
               "an app that is to be left alone has its windows let go of at once")
        surface.wait(2)
        pull(surface)
        expect(surface.resized.isEmpty, "so one dragged out of its zone is not given a size back")
        release(surface, snapper, 0)
        let stops = surface.stops
        snapper.excluded = ["com.example.unheard-of", "com.example.editor"]
        expect(snapper.remembered == 2 && surface.stops == stops, "and being told the same again changes nothing")
        snapper.excluded = []
        expect(snapper.remembered == 2, "nor does letting the app's windows snap again bring one back")
    }

    // MARK: Apps that say little, or say it slowly

    expect(WindowSnapper<FakeSurface>.slowAnswer == 0.125, "an app has an eighth of a second to say where a window is")
    do {
        // An app that will not tell of its windows' moves.
        let (surface, snapper, log) = bench([one])
        surface.unfollowable = [7]
        snap(surface, snapper, at: inRight)
        expect(surface.placed.last?.frame == rightHalf && log.all == ["Snapped a window into display 1, zone 2"],
               "a window whose app will not tell of its moves is snapped all the same")
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "but is not remembered, since it cannot be followed")
        surface.wait(2)
        pull(surface)
        release(surface, snapper, 0)
        expect(surface.resized.isEmpty, "and so gets no size back")

        surface.windowUnderPointer = 8
        surface.frames[8] = start
        snap(surface, snapper, at: inLeft)
        expect(snapper.remembered == 1 && surface.observed == [8], "a window that can be followed still is")
    }
    do {
        // Slow to say where its window is, while a drag is being made out.
        let (surface, snapper, _) = bench([one])
        surface.answerDelay = 0.125 + 1 / 1024
        drag(surface, snapper, to: inLeft, shift)
        expect(surface.shown == nil && surface.lookups == 1 && surface.framesAsked == 1,
               "a window whose app is slow to say where it is brings up no zones, and is asked once: \(surface.framesAsked)")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.isEmpty && surface.framesAsked == 1, "and is not snapped")

        // Just in time is in time.
        surface.answerDelay = 0.125
        drag(surface, snapper, to: inLeft, shift)
        expect(surface.shown != nil, "an answer that takes the whole eighth of a second is still an answer")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.count == 1 && snapper.remembered == 1, "and the window snaps, and is remembered")
    }
    do {
        // Slow when asked what size it has, as it is dropped.
        let (surface, snapper, log) = bench([one])
        drag(surface, snapper, to: inRight, shift)
        surface.answerDelay = 1
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.last?.frame == rightHalf && log.all.count == 1, "a window whose app turns slow as it is dropped is snapped")
        expect(snapper.remembered == 0 && surface.observed.isEmpty, "but not remembered: there is no size to give it back")
        expect(surface.stops == 0, "nor let go of, never having been followed")
    }
    do {
        // The same of a window that was in a zone already, and is dropped
        // into another before word of the drag has come.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(10)
        expect(snapper.remembered == 1 && surface.observed == [7], "a window in a zone")
        drag(surface, snapper, to: inLeft, shift)
        surface.answerDelay = 0.25
        release(surface, snapper, shift)
        surface.answerDelay = 0
        land(surface)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == leftHalf, "is dropped into another as its app turns slow")
        expect(snapper.remembered == 0 && surface.observed.isEmpty && surface.stops == 1,
               "what was known of it was of the zone it has left, and it is let go of")
        surface.settle()
        surface.report(7)
        expect(surface.resized.isEmpty, "so word of where it went is not taken for the window being dragged out of the first")
    }
    do {
        // A window in a zone whose app turns slow.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(2)
        surface.answerDelay = 0.25
        pull(surface)
        expect(surface.resized.isEmpty, "a window whose app is slow to say where it went is given nothing back")
        expect(snapper.remembered == 0 && surface.observed.isEmpty && surface.stops == 1, "and is let go of")
        let asked = surface.framesAsked
        pull(surface)
        expect(surface.framesAsked == asked, "so that its app is asked nothing more")
    }
    do {
        // Slow when its display returns: once may be chance.
        let (surface, snapper, log) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.wait(60)
        surface.screenAreas = [one, two]
        surface.answerDelay = 0.25
        snapper.displaysChanged()
        surface.wait(3)
        expect(surface.placed.count == 1 && snapper.remembered == 1 && surface.observed == [7],
               "a window whose app is slow when its display returns is not put back there and then, nor let go of")
        expect(log.all == ["Snapped a window into display 2, zone 1"], "and nothing is said of putting windows back: \(log.all)")
        // The Dock coming or going meanwhile does not have it asked sooner.
        let asked = surface.framesAsked
        snapper.areasChanged()
        expect(surface.framesAsked == asked, "until its turn comes round again it is asked nothing more")
        surface.answerDelay = 0
        surface.wait(2.5)
        expect(surface.placed.count == 1, "it is given as long again as macOS was")
        surface.wait(0.5)
        expect(surface.placed.count == 2 && surface.placed.last?.frame == home && snapper.remembered == 1,
               "and put back then, if its app answers")
        expect(log.all.last == "Windows put back in their zones on a display that returned: 1", "which the log says: \(log.all)")
    }
    do {
        // Slow a second time running.
        let (surface, snapper, log) = bench([one, two])
        snap(surface, snapper, at: onTwo)
        surface.wait(10)
        unplugTwo(surface, snapper)
        surface.screenAreas = [one, two]
        surface.answerDelay = 0.25
        snapper.displaysChanged()
        surface.wait(3)
        expect(snapper.remembered == 1, "slow once, the window is kept")
        surface.wait(3)
        expect(surface.placed.count == 1 && snapper.remembered == 0 && surface.observed.isEmpty && surface.stops == 1,
               "slow again when its turn comes round, it is not put back, and is let go of")
        expect(log.all == ["Snapped a window into display 2, zone 1"], "and nothing is said of putting windows back: \(log.all)")
        let asked = surface.framesAsked
        surface.wait(60)
        snapper.areasChanged()
        expect(surface.framesAsked == asked, "after which its app is asked nothing more")
    }

    // MARK: Zones on the pointer's display only

    do {
        let (surface, snapper, _) = bench([one, two])
        let first = SnapScreen(uuid: "one", bounds: one.bounds, usable: one.usable, layout: .halves)
        let second = SnapScreen(uuid: "two", bounds: two.bounds, usable: two.usable, layout: .halves)
        drag(surface, snapper, to: onTwo, shift)
        expect(surface.shown == [first, second], "ordinarily the zones of every display are drawn")
        expect(surface.highlighted == SnapTarget(screen: 1, zones: [0], frame: home), "with the one under the pointer lit")
        release(surface, snapper, 0)

        snapper.onlyPointerDisplay = true
        surface.frames[7] = start
        drag(surface, snapper, to: onTwo, shift)
        expect(surface.shown == [second], "asked to, only the display the pointer is on gets its zones drawn")
        expect(surface.highlighted == SnapTarget(screen: 0, zones: [0], frame: home), "and the lit zone is counted among those")
        surface.pointer = inLeft
        snapper.handle(event(.dragged, shift))
        expect(surface.shown == [first] && surface.showings == 3, "the zones follow the pointer to another display")
        expect(surface.highlighted == SnapTarget(screen: 0, zones: [0], frame: leftHalf), "as does the lit zone")
        surface.pointer = CGPoint(x: 5000, y: 5000)
        snapper.handle(event(.dragged, shift))
        expect(surface.shown == [] && surface.highlighted == nil, "off every display none are drawn")
        surface.pointer = onTwo
        snapper.handle(event(.dragged, shift))
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.last?.frame == home && surface.placed.count == 1, "and the window goes to the zone it was let go over")
    }

    // MARK: Another mouse button

    do {
        // Unless asked, the other buttons are not even heard of.
        let (surface, snapper, _) = bench([one])
        expect(!snapper.otherButtonsToggle && !surface.watchingOtherButtons, "to begin with only the left button is watched")
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.otherDown))
        snapper.handle(event(.dragged))
        expect(surface.lookups == 0, "and another button pressed during a drag does nothing")
    }
    do {
        let (surface, snapper, _) = bench([one], active: false)
        snapper.otherButtonsToggle = true
        expect(surface.watches == 0, "nothing is watched until the snapper is started")
        snapper.setActive(true)
        expect(surface.watches == 1 && surface.watchingOtherButtons, "started, it asks for the other buttons too")
        snapper.otherButtonsToggle = true
        expect(surface.watches == 1, "being told the same again changes nothing")
        snapper.otherButtonsToggle = false
        expect(surface.watches == 2 && !surface.watchingOtherButtons, "switched off, it stops asking for them")
        snapper.otherButtonsToggle = true
        expect(surface.watches == 3 && surface.watchingOtherButtons && surface.handler != nil, "and switched on, asks again")

        // A drag with no key held is looked into as it begins, so that
        // the button can bring the zones up there and then.
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.flagsChanged, 1 << 19))
        expect(surface.lookups == 0, "a press looks nothing up, nor does a key that is not the modifier")
        snapper.handle(event(.dragged))
        expect(surface.lookups == 1 && surface.framesAsked == 1 && surface.shown == nil,
               "with the other buttons in use, a drag has the window looked up as it begins")
        snapper.handle(event(.flagsChanged, 1 << 19))
        expect(surface.framesAsked == 1, "which a key pressed during it adds nothing to")
        surface.frames[7] = start.offsetBy(dx: 40, dy: 0)
        snapper.handle(event(.dragged))
        expect(surface.framesAsked == 2 && surface.shown == nil, "a window found to be moving brings up no zones by itself")
        snapper.handle(event(.otherDown))
        expect(surface.shown != nil && surface.highlighted?.frame == leftHalf && surface.lookups == 1 && surface.framesAsked == 2,
               "another button pressed brings them up at once, with the window standing still")
        snapper.handle(event(.otherDown))
        expect(surface.shown == nil, "pressed again it takes them away")
        snapper.handle(event(.otherDown))
        expect(surface.shown != nil, "and again, brings them back")
        snapper.handle(event(.flagsChanged, shift))
        expect(surface.shown == nil, "the key undoes the button")
        snapper.handle(event(.flagsChanged, 0))
        expect(surface.shown != nil, "and letting go of it leaves the button's doing")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.placed.count == 1 && surface.placed.first?.frame == leftHalf, "let go with the zones up, the window snaps")

        // The next drag starts with the zones off.
        surface.frames[7] = start
        drag(surface, snapper, to: inLeft, 0)
        expect(surface.shown == nil && surface.lookups == 2, "the button's doing lasts for the one drag, and the next is looked into in its turn")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.placed.count == 1, "so nothing snaps")
        drag(surface, snapper, to: inLeft, shift)
        expect(surface.shown != nil, "and the key works as ever")
        snapper.handle(event(.otherDown, shift))
        expect(surface.shown == nil, "with the button undoing it in turn")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.count == 1, "so that a window let go then stays where it is dropped")

        // With no drag going on the other buttons are none of its business.
        let lookups = surface.lookups
        snapper.handle(event(.down))
        surface.leftButtonDown = false
        snapper.handle(event(.otherDown))
        expect(surface.lookups == lookups, "a press of another button with the left one up is an ordinary click")
        surface.leftButtonDown = true
        snapper.otherButtonsToggle = false
        snapper.handle(event(.down))
        snapper.handle(event(.otherDown))
        snapper.handle(event(.dragged))
        expect(surface.lookups == lookups && surface.shown == nil, "and with that switched off the other buttons do nothing")
    }
    do {
        // A button pressed before the window has been found to be moving
        // has it looked up there and then, as the key does.
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.otherDown))
        expect(surface.lookups == 1 && surface.shown == nil, "a button pressed before the drag begins has the window looked up")
        surface.frames[7] = start.offsetBy(dx: 40, dy: 0)
        snapper.handle(event(.dragged))
        expect(surface.shown != nil && surface.lookups == 1, "and the zones appear once it moves")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.placed.count == 1, "to be snapped into when it is let go")
    }

    // MARK: A window carried on

    // macOS lets go of a window it is dragging when the right button is
    // pressed. With that button set to bring the zones up, the window is
    // carried on from where it stands, until the left button comes up.
    /// Word of the right button pressed with the pointer at `point`.
    func rightDown(at point: CGPoint, _ flags: UInt = 0) -> SnapEvent {
        SnapEvent(kind: .rightDown, flags: flags, pointer: point)
    }
    /// Where its app says window 7 is once `drag` has dragged it.
    let said = start.offsetBy(dx: 40, dy: 10)
    /// A snapper with the other buttons in use, and window 7 being dragged
    /// with the pointer at `point`.
    func dragging(at point: CGPoint) -> (FakeSurface, WindowSnapper<FakeSurface>, Lines) {
        let (surface, snapper, lines) = bench([one])
        snapper.otherButtonsToggle = true
        drag(surface, snapper, to: point, 0)
        return (surface, snapper, lines)
    }

    do {
        expect(WindowSnapper<FakeSurface>.reach == 100, "the window the pointer was dragging is looked for within 100 points of it")
        let (surface, snapper, lines) = dragging(at: inLeft)
        // The window server has the window further on than its app says.
        let stand = CGRect(x: 150, y: 380, width: 400, height: 300)
        surface.stands[7] = [stand]
        // Word of the press comes when the pointer has moved on from it.
        surface.pointer = CGPoint(x: 230, y: 415)
        snapper.handle(rightDown(at: inLeft))
        expect(surface.shown != nil && surface.highlighted?.frame == leftHalf, "the right button brings the zones up")
        expect(surface.carrying == [7] && surface.takenUp == 1 && surface.moved.isEmpty,
               "and the window that macOS let go of is taken up, and not moved before the mouse is")
        expect(lines.all == ["Carried on a window that macOS let go of at a right click"], "which is said")
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 1 && surface.moved.last?.window == 7 && surface.moved.last?.origin == CGPoint(x: 180, y: 395),
               "when the mouse moves the window goes with it, held as it stood where the button was pressed")
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 1, "with the pointer where it was, the window is not moved again")
        surface.pointer = CGPoint(x: 400, y: 300)
        snapper.handle(event(.flagsChanged, shift))
        expect(surface.moved.count == 2 && surface.moved.last?.origin == CGPoint(x: 350, y: 280) && surface.shown == nil,
               "the key undoes the button, and the window is carried all the same")
        snapper.handle(event(.flagsChanged, 0))
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 3 && surface.moved.last?.origin == CGPoint(x: 750, y: 380) && surface.highlighted?.frame == rightHalf,
               "on to the zone it is wanted in")
        expect(surface.putDown == 0 && surface.placed.isEmpty && surface.resized.isEmpty, "nothing else is done to it meanwhile")
        release(surface, snapper, 0)
        expect(surface.carrying.isEmpty && surface.putDown == 1, "when the left button comes up it is put down")
        land(surface)
        expect(surface.placed.count == 1 && surface.placed.first?.frame == rightHalf, "and snaps into the zone it was let go over")
        surface.pointer = inLeft
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 3 && surface.takenUp == 1 && surface.putDown == 1, "after which the mouse moves nothing")
    }
    do {
        // At the middle button macOS keeps hold of the window.
        let (surface, snapper, lines) = dragging(at: inLeft)
        surface.stands[7] = [said]
        snapper.handle(SnapEvent(kind: .otherDown, flags: 0, pointer: inLeft))
        surface.pointer = CGPoint(x: 230, y: 405)
        snapper.handle(event(.dragged))
        expect(surface.shown != nil && surface.takenUp == 0 && surface.moved.isEmpty && lines.all.isEmpty,
               "the middle button brings the zones up and has nothing carried")
        // The right button then takes the zones away, and macOS lets go.
        snapper.handle(rightDown(at: surface.pointer))
        expect(surface.shown == nil && surface.carrying == [7], "a window is carried on whether the zones are wanted or not")
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 1 && surface.moved.last?.origin == CGPoint(x: 710, y: 105), "so it goes where the pointer does")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.putDown == 1 && surface.placed.isEmpty, "and, let go with the zones away, stays where it was carried to")
    }
    do {
        // Pressed again during the drag, the right button finds a window
        // that is Doc Lock's to move, and no longer macOS's to let go of.
        let (surface, snapper, _) = dragging(at: inLeft)
        surface.stands[7] = [said]
        snapper.handle(rightDown(at: inLeft))
        surface.pointer = CGPoint(x: 300, y: 450)
        snapper.handle(event(.dragged))
        expect(surface.moved.last?.origin == CGPoint(x: 240, y: 160), "the window is carried")
        // The window server is behind with where the window was put.
        surface.stands[7] = [said.offsetBy(dx: 20, dy: 20)]
        snapper.handle(rightDown(at: surface.pointer))
        expect(surface.shown == nil && surface.takenUp == 1 && surface.putDown == 0,
               "pressed again, the right button takes the zones away and the window stays held")
        surface.pointer = CGPoint(x: 310, y: 460)
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 2 && surface.moved.last?.origin == CGPoint(x: 250, y: 170), "by the same place as before")
    }
    do {
        let (surface, snapper, _) = dragging(at: inLeft)
        snapper.handle(event(.rightDown))
        surface.pointer = CGPoint(x: 210, y: 410)
        snapper.handle(event(.dragged))
        expect(surface.moved.last?.origin == CGPoint(x: 150, y: 120),
               "word of a press that does not say where it was made goes by where the pointer is")
    }
    do {
        // Word of the press comes when the pointer has gone on to another zone.
        let (surface, snapper, _) = dragging(at: inLeft)
        surface.pointer = inRight
        snapper.handle(rightDown(at: inLeft))
        expect(surface.highlighted?.frame == leftHalf, "the zone lit at a press is the one the pointer was over when the button went down")
        snapper.handle(event(.dragged))
        expect(surface.highlighted?.frame == rightHalf && surface.moved.last?.origin == CGPoint(x: 740, y: 110),
               "and from the next movement of the mouse it is where the pointer has got to")
    }

    // Which of its app's windows it is that the window server has, and so
    // where the window stands, is worked out from the pointer.
    do {
        /// Where window 7 is taken to stand when macOS lets go of it with
        /// the pointer at `inLeft`, the window server having its app's
        /// windows at `stands`: worked back from where it is put when the
        /// pointer has gone on by 10 points each way.
        func taken(_ stands: [CGRect]) -> CGPoint? {
            let (surface, snapper, _) = dragging(at: inLeft)
            surface.stands[7] = stands
            snapper.handle(rightDown(at: inLeft))
            surface.pointer = CGPoint(x: inLeft.x + 10, y: inLeft.y + 10)
            snapper.handle(event(.dragged))
            return surface.moved.last.map { CGPoint(x: $0.origin.x - 10, y: $0.origin.y - 10) }
        }
        let stand = CGRect(x: 150, y: 380, width: 400, height: 300)
        expect(taken([]) == said.origin, "with no word from the window server, a window stands where its app says")
        expect(taken([stand]) == stand.origin, "the window server's word is taken over the app's, which is behind")

        let narrower = CGRect(x: 190, y: 390, width: 300, height: 300), lower = CGRect(x: 190, y: 390, width: 400, height: 200)
        expect(taken([narrower, lower, stand]) == stand.origin, "a window of the app's of another size is another window")
        expect(taken([narrower, lower]) == said.origin, "and with only such, the app's word has to do")

        // Both of these the pointer is on, and further inside the second.
        let front = CGRect(x: 190, y: 390, width: 400, height: 300), back = CGRect(x: 0, y: 200, width: 400, height: 300)
        expect(taken([front, back]) == front.origin && taken([back, front]) == back.origin,
               "of two windows alike that the pointer is on, it is the one in front")
        // A window being dragged is in front of its app's others, and the
        // window server may have it a little behind the pointer.
        let near = CGRect(x: 210, y: 390, width: 400, height: 300), far = CGRect(x: 260, y: 390, width: 400, height: 300)
        expect(taken([far, near]) == far.origin && taken([near, far]) == near.origin,
               "of two within reach that it is off, it is the one in front as well, nearer or not")
        expect(taken([near, stand]) == near.origin, "and so it is with one that it is off in front of one that it is on")
        let beyond = CGRect(x: 301, y: 390, width: 400, height: 300)
        expect(taken([beyond, stand]) == stand.origin && taken([beyond, far]) == far.origin,
               "one in front that is out of reach is passed over for one behind it that is not")
        let cornerwise = CGRect(x: 280, y: 480, width: 400, height: 300)
        expect(taken([cornerwise]) == cornerwise.origin, "reach is measured along each side: 80 points off both ways is within it")

        // How far off a window the pointer may be, on each side of it.
        let sides: [(String, (CGFloat) -> CGRect)] = [
            ("left of", { CGRect(x: 200 + $0, y: 300, width: 400, height: 300) }),
            ("right of", { CGRect(x: 200 - $0 - 400, y: 300, width: 400, height: 300) }),
            ("above", { CGRect(x: 100, y: 400 + $0, width: 400, height: 300) }),
            ("below", { CGRect(x: 100, y: 400 - $0 - 300, width: 400, height: 300) }),
        ]
        for (side, frame) in sides {
            expect(taken([frame(100)]) == frame(100).origin, "a window that the pointer is 100 points \(side) is within reach")
            expect(taken([frame(101)]) == said.origin, "and one that it is 101 points \(side) is not, and is taken for another")
        }
    }

    // A window is known to be dragged only when its app has said that it
    // moved, which may be a moment after the press that had macOS let go.
    do {
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        let press = CGPoint(x: 230, y: 410)
        surface.pointer = press
        snapper.handle(rightDown(at: press))
        expect(surface.takenUp == 0 && surface.shown == nil, "a window not yet known to be moving is not taken up")
        surface.pointer = CGPoint(x: 300, y: 450)
        snapper.handle(event(.dragged))
        expect(surface.takenUp == 0 && surface.moved.isEmpty, "nor is anything moved while that is not known")
        // Its app catches up. The window is where macOS let go of it.
        surface.frames[7] = start.offsetBy(dx: 30, dy: 10)
        surface.stands[7] = [start.offsetBy(dx: 30, dy: 10)]
        snapper.handle(event(.dragged))
        expect(surface.shown != nil && surface.carrying == [7] && surface.moved.isEmpty,
               "once its app says that it moved, the zones come up and it is taken up")
        surface.pointer = CGPoint(x: 310, y: 450)
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 1 && surface.moved.last?.origin == CGPoint(x: 210, y: 150),
               "held by where the pointer was at the press, and so brought up to the pointer")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.putDown == 1 && surface.placed.first?.frame == leftHalf, "to be snapped like any other")
    }
    do {
        // Pressed three times before the window is known to be moving.
        // macOS let go at the first press, and the window has stood where
        // it was then ever since.
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        snapper.handle(rightDown(at: CGPoint(x: 230, y: 410)))
        snapper.handle(rightDown(at: CGPoint(x: 600, y: 700)))
        snapper.handle(rightDown(at: CGPoint(x: 610, y: 710)))
        surface.frames[7] = start.offsetBy(dx: 30, dy: 10)
        surface.stands[7] = [start.offsetBy(dx: 30, dy: 10)]
        surface.pointer = CGPoint(x: 620, y: 720)
        snapper.handle(event(.dragged))
        expect(surface.shown != nil && surface.takenUp == 1, "pressed three times, the zones are up, and the window is taken up when it is known to have moved")
        surface.pointer = CGPoint(x: 630, y: 720)
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 1 && surface.moved.last?.origin == CGPoint(x: 530, y: 420),
               "held by where the pointer was at the first press, when macOS let go of it")
    }
    do {
        // A short pull at a window and a pause, and then the right button.
        // Its app has said that it moved, with no word of the mouse since
        // to have it asked, and macOS having let go, it will not move again.
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        surface.frames[7] = said
        surface.stands[7] = [said]
        snapper.handle(rightDown(at: inLeft))
        expect(surface.shown != nil && surface.carrying == [7],
               "a window that moved before the press, and was not known to have, is found out at the press and taken up")
        surface.pointer = CGPoint(x: 210, y: 410)
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 1 && surface.moved.last?.origin == CGPoint(x: 150, y: 120), "and carried from where it stands")
    }
    do {
        // Pressed twice before the window is known to be moving: the zones
        // are away again by the time it is.
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        snapper.handle(rightDown(at: inLeft))
        snapper.handle(rightDown(at: inLeft))
        surface.frames[7] = said
        surface.stands[7] = [said]
        surface.pointer = CGPoint(x: 210, y: 410)
        snapper.handle(event(.dragged))
        expect(surface.shown == nil && surface.carrying == [7] && surface.moved.isEmpty,
               "a window waiting to be taken up is, once its app says that it moved, though no zones are wanted")
        surface.pointer = CGPoint(x: 220, y: 420)
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 1 && surface.moved.last?.origin == CGPoint(x: 160, y: 130), "and is carried")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.putDown == 1 && surface.placed.isEmpty, "to stay where it is let go")
    }
    do {
        // The middle button, pressed while a window is waiting to be taken
        // up, has it looked at: its app may have said where it is by then.
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        snapper.handle(rightDown(at: inLeft))
        snapper.handle(rightDown(at: inLeft))
        surface.frames[7] = said
        surface.stands[7] = [said]
        expect(surface.shown == nil && surface.takenUp == 0, "pressed twice early, the right button leaves no zones and a window waiting")
        snapper.handle(SnapEvent(kind: .otherDown, flags: 0, pointer: inLeft))
        expect(surface.shown != nil && surface.carrying == [7] && surface.moved.isEmpty,
               "the middle button then finds the window moved, and it is taken up there and then")
    }
    do {
        // With the key held, the button takes the zones away.
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down, shift))
        snapper.handle(event(.dragged, shift))
        snapper.handle(rightDown(at: inLeft, shift))
        surface.frames[7] = said
        surface.stands[7] = [said]
        surface.pointer = CGPoint(x: 210, y: 410)
        snapper.handle(event(.dragged, shift))
        expect(surface.shown == nil && surface.carrying == [7], "the same goes for the right button pressed early with the key held")
    }
    do {
        // Word of the mouse moving that comes when the left button is up
        // already ends the wait.
        let (surface, snapper, lines) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        snapper.handle(rightDown(at: inLeft))
        surface.leftButtonDown = false
        surface.frames[7] = said
        snapper.handle(event(.dragged))
        surface.leftButtonDown = true
        snapper.handle(event(.dragged))
        expect(surface.takenUp == 0 && surface.putDown == 0 && lines.all.isEmpty,
               "a window still waiting to be taken up when the button is found to be up is not taken up")
    }

    // Before the mouse has moved, macOS is not dragging anything that a
    // press of the right button could have it let go of.
    do {
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(rightDown(at: inLeft))
        snapper.handle(event(.dragged))
        surface.frames[7] = said
        surface.stands[7] = [said]
        snapper.handle(event(.dragged))
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.shown != nil && surface.takenUp == 0 && surface.moved.isEmpty,
               "the right button pressed before the mouse moves brings the zones up once the window does, and has nothing carried")
        snapper.handle(rightDown(at: inRight))
        expect(surface.shown == nil && surface.carrying == [7], "pressed again with the drag under way, it is macOS letting go")
    }
    do {
        // A key pressed is not the mouse moving.
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.flagsChanged, shift))
        snapper.handle(rightDown(at: inLeft, shift))
        snapper.handle(event(.dragged, shift))
        surface.frames[7] = said
        snapper.handle(event(.dragged, shift))
        surface.pointer = inRight
        snapper.handle(event(.dragged, shift))
        expect(surface.takenUp == 0 && surface.moved.isEmpty, "nor does a key pressed before the mouse moves make a drag of it")
    }
    do {
        // A press that came to nothing is forgotten with its drag.
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        snapper.handle(rightDown(at: inLeft))
        release(surface, snapper, 0)
        drag(surface, snapper, to: inLeft, 0)
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.takenUp == 0 && surface.moved.isEmpty && surface.shown == nil,
               "the next drag, which is macOS's own from end to end, has nothing carried")
    }

    // What is not carried.
    do {
        let (surface, snapper, _) = bench([one])
        drag(surface, snapper, to: inLeft, shift)
        snapper.handle(rightDown(at: inLeft, shift))
        surface.pointer = inRight
        snapper.handle(event(.dragged, shift))
        expect(surface.takenUp == 0 && surface.moved.isEmpty && surface.shown != nil,
               "unless the other buttons are in use, nothing is carried and the zones stay")
    }
    do {
        let (surface, snapper, _) = dragging(at: inLeft)
        surface.leftButtonDown = false
        snapper.handle(rightDown(at: inLeft))
        surface.leftButtonDown = true
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.takenUp == 0 && surface.moved.isEmpty && surface.shown == nil, "the right button pressed with the left one up is an ordinary click")
    }
    do {
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        surface.owners[7] = "com.example.left-alone"
        snapper.excluded = ["com.example.left-alone"]
        drag(surface, snapper, to: inLeft, 0)
        snapper.handle(rightDown(at: inLeft))
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.takenUp == 0 && surface.moved.isEmpty && surface.shown == nil, "a window of an app that is left alone is not carried either")
    }
    do {
        // An app that is slow to say where its window is.
        let (surface, snapper, _) = dragging(at: inLeft)
        surface.answerDelay = 0.2
        snapper.handle(rightDown(at: inLeft))
        surface.answerDelay = 0
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.shown != nil && surface.takenUp == 0 && surface.moved.isEmpty,
               "a window whose app is slow to say where it is has its zones, and is not carried, then or after")
        snapper.handle(rightDown(at: inRight))
        surface.pointer = inLeft
        snapper.handle(event(.dragged))
        expect(surface.shown == nil && surface.takenUp == 0 && surface.moved.isEmpty, "whatever is pressed in what is left of that drag")
    }
    do {
        let (surface, snapper, _) = dragging(at: inLeft)
        surface.frames[7] = nil
        snapper.handle(rightDown(at: inLeft))
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.takenUp == 0 && surface.moved.isEmpty, "nor is a window that is gone")
    }

    // An app that is slow to move its window would keep every movement of
    // the mouse waiting.
    for (took, carriedOn) in [(0.125, true), (0.13, false)] as [(TimeInterval, Bool)] {
        let (surface, snapper, _) = dragging(at: inLeft)
        snapper.handle(rightDown(at: inLeft))
        surface.moveTime = took
        surface.pointer = CGPoint(x: 210, y: 410)
        snapper.handle(event(.dragged))
        surface.pointer = CGPoint(x: 220, y: 420)
        snapper.handle(event(.dragged))
        expect(surface.moved.count == (carriedOn ? 2 : 1) && surface.putDown == (carriedOn ? 0 : 1) && surface.carrying == (carriedOn ? [7] : []),
               "a window that takes \(took) seconds to move is \(carriedOn ? "carried on" : "put down after the once")")
    }

    do {
        let (surface, snapper, lines) = dragging(at: inLeft)
        snapper.handle(rightDown(at: inLeft))
        surface.moveTime = 0.13
        surface.pointer = CGPoint(x: 210, y: 410)
        snapper.handle(event(.dragged))
        surface.moveTime = 0
        snapper.handle(rightDown(at: surface.pointer))
        surface.pointer = CGPoint(x: 220, y: 420)
        snapper.handle(event(.dragged))
        expect(surface.takenUp == 1 && surface.moved.count == 1 && lines.all.count == 1,
               "a window put down for being slow is not taken up again in that drag, whatever is pressed")
        release(surface, snapper, 0)
        surface.frames[7] = start
        drag(surface, snapper, to: inLeft, 0)
        snapper.handle(rightDown(at: inLeft))
        expect(surface.takenUp == 2 && surface.carrying == [7], "the next drag starts afresh")
    }

    do {
        // Put down for being slow, a window is still let go over a zone.
        let (surface, snapper, _) = dragging(at: inLeft)
        snapper.handle(rightDown(at: inLeft))
        surface.moveTime = 0.13
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        surface.moveTime = 0
        expect(surface.putDown == 1 && surface.highlighted?.frame == rightHalf, "a window put down for being slow keeps its zones")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.placed.first?.frame == rightHalf, "and still goes into the zone it is let go over")
    }

    // A window that is in a zone says for itself that it is dragged out of
    // it, and is given its old size back. After that, what it says of
    // itself is that it moved and changed size, which is nothing that
    // watching it could take for a drag. And once macOS has let go of it,
    // it does not move again.
    /// Window 7 in the right half, with the other buttons in use, pressed
    /// at the top of it with the mouse then moved once.
    func pressedInZone() -> (FakeSurface, WindowSnapper<FakeSurface>, Lines) {
        let (surface, snapper, lines) = bench([one])
        snapper.otherButtonsToggle = true
        snap(surface, snapper, at: inRight)
        surface.wait(2)
        surface.leftButtonDown = true
        surface.pointer = CGPoint(x: 750, y: 40)
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        lines.all = []
        return (surface, snapper, lines)
    }
    /// Where macOS has dragged window 7 to, out of the right half.
    let pulled = rightHalf.offsetBy(dx: -30, dy: 10)
    /// The same, at the size the window had before it was in its zone.
    let pulledSmall = CGRect(origin: pulled.origin, size: start.size)
    do {
        // A short pull and a pause: its app speaks with the mouse standing
        // still, and then the right button is pressed.
        let (surface, snapper, lines) = pressedInZone()
        surface.frames[7] = pulled
        surface.pointer = CGPoint(x: 720, y: 50)
        surface.report(7)
        expect(surface.resized.count == 1 && surface.resized.first?.size == start.size && surface.takenUp == 0,
               "a window pulled out of its zone gets its size back, and is macOS's to drag still")
        surface.frames[7] = pulledSmall
        surface.stands[7] = [pulledSmall]
        snapper.handle(rightDown(at: surface.pointer))
        expect(surface.shown != nil && surface.carrying == [7],
               "the right button then brings the zones up at once, and the window is taken up, though its app spoke with the mouse standing still")
        expect(lines.all == ["Gave a window dragged out of its zone its size back", "Carried on a window that macOS let go of at a right click"],
               "both of which are said: \(lines.all)")
        surface.pointer = inLeft
        snapper.handle(event(.dragged))
        expect(surface.moved.last?.origin == CGPoint(x: -50, y: 385), "and it is carried by where the pointer had it")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.placed.last?.frame == leftHalf, "into the zone it is let go over")
    }
    do {
        // The right button first, before its app has said anything.
        let (surface, snapper, lines) = pressedInZone()
        surface.pointer = CGPoint(x: 720, y: 50)
        snapper.handle(event(.dragged))
        snapper.handle(rightDown(at: surface.pointer))
        expect(surface.shown == nil && surface.takenUp == 0, "pressed before the window's app has said that it moved, the right button waits")
        surface.frames[7] = pulled
        surface.report(7)
        expect(surface.carrying == [7] && surface.resized.count == 1,
               "the window is taken up when its app says that it was dragged out of its zone, and given its size back")
        expect(lines.all == ["Carried on a window that macOS let go of at a right click", "Gave a window dragged out of its zone its size back"],
               "in that order: \(lines.all)")
        surface.frames[7] = pulledSmall
        surface.pointer = inLeft
        snapper.handle(event(.dragged))
        expect(surface.shown != nil && surface.highlighted?.frame == leftHalf && surface.moved.last?.origin == CGPoint(x: -50, y: 385),
               "at the next movement of the mouse the zones are up and it is carried, by where it stood at its zone's size")
    }
    do {
        // Its app speaks while it is being carried already.
        let (surface, snapper, _) = pressedInZone()
        surface.frames[7] = pulled
        surface.pointer = CGPoint(x: 720, y: 50)
        snapper.handle(event(.dragged))
        snapper.handle(rightDown(at: surface.pointer))
        expect(surface.carrying == [7] && surface.resized.isEmpty, "a window seen to move out of its zone is taken up at the right button")
        surface.report(7)
        expect(surface.resized.count == 1 && surface.takenUp == 1 && surface.putDown == 0,
               "word from its app while it is carried gives it its size back and leaves it carried")
        surface.frames[7] = pulledSmall
        surface.pointer = inLeft
        snapper.handle(event(.dragged))
        expect(surface.moved.last?.origin == CGPoint(x: -50, y: 385), "by the same place on it")
    }
    do {
        // The same with the key and no other button: a quick pull, its app
        // speaks, and the mouse stands still for longer than a window is
        // given to move in.
        let (surface, snapper, _) = bench([one])
        snap(surface, snapper, at: inRight)
        surface.wait(2)
        surface.leftButtonDown = true
        surface.pointer = CGPoint(x: 750, y: 40)
        snapper.handle(event(.down, shift))
        snapper.handle(event(.dragged, shift))
        surface.pointer = CGPoint(x: 690, y: 60)
        snapper.handle(event(.dragged, shift))
        surface.frames[7] = rightHalf.offsetBy(dx: -60, dy: 20)
        surface.report(7)
        surface.frames[7] = CGRect(origin: rightHalf.offsetBy(dx: -60, dy: 20).origin, size: start.size)
        surface.wait(0.6)
        expect(surface.shown == nil, "its app's word of a window dragged out of its zone brings up no zones by itself")
        surface.pointer = inLeft
        snapper.handle(event(.dragged, shift))
        expect(surface.shown != nil && surface.highlighted?.frame == leftHalf,
               "a window pulled out of its zone, and held still for a while, has its zones when the drag goes on")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.last?.frame == leftHalf, "and snaps")
    }
    do {
        // Word of a window dragged out of its zone is not word of the
        // window being watched, where that is another one.
        let (surface, snapper, _) = pressedInZone()
        release(surface, snapper, 0)
        surface.windowUnderPointer = 8
        surface.frames[8] = start
        surface.leftButtonDown = true
        surface.pointer = CGPoint(x: 720, y: 50)
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        surface.frames[7] = pulled
        surface.report(7)
        expect(surface.resized.count == 1 && surface.resized.first?.window == 7, "another window than the one pressed on is dragged out of its zone")
        // Looked up afresh, it is the one dragged out that is found.
        surface.windowUnderPointer = nil
        snapper.handle(rightDown(at: surface.pointer))
        surface.frames[8] = start.offsetBy(dx: 40, dy: 10)
        snapper.handle(event(.dragged))
        expect(surface.takenUp == 0 && surface.shown == nil,
               "which is not taken for word that the window pressed on is dragged, so nothing is carried")
    }

    // Given its old size back, a window dragged out of its zone may no
    // longer reach anywhere near the pointer that has it.
    do {
        /// Where window 7 is taken to stand, as with `taken` before, when
        /// it was small before it was put in the right half, was pressed
        /// on at the far end of its title bar, and has its size back.
        func takenSmall(_ stands: [CGRect]) -> CGPoint? {
            let (surface, snapper, _) = bench([one])
            snapper.otherButtonsToggle = true
            surface.frames[7] = CGRect(x: 100, y: 100, width: 200, height: 150)
            snap(surface, snapper, at: inRight)
            surface.wait(2)
            surface.leftButtonDown = true
            surface.pointer = CGPoint(x: 950, y: 40)
            snapper.handle(event(.down))
            snapper.handle(event(.dragged))
            surface.frames[7] = rightHalf.offsetBy(dx: 30, dy: 20)
            surface.pointer = CGPoint(x: 980, y: 60)
            snapper.handle(event(.dragged))
            surface.report(7)
            // Where its app says it is, which is behind.
            surface.frames[7] = CGRect(x: 520, y: 40, width: 200, height: 150)
            surface.stands[7] = stands
            snapper.handle(rightDown(at: CGPoint(x: 980, y: 75)))
            surface.pointer = CGPoint(x: 990, y: 85)
            snapper.handle(event(.dragged))
            return surface.moved.last.map { CGPoint(x: $0.origin.x - 10, y: $0.origin.y - 10) }
        }
        let stand = CGRect(x: 530, y: 60, width: 200, height: 150)
        expect(takenSmall([stand]) == stand.origin,
               "a window that no longer reaches the pointer, having got its size back, stands where the window server has it all the same")
        let underPointer = CGRect(x: 900, y: 50, width: 200, height: 150)
        expect(takenSmall([stand, underPointer]) == stand.origin, "and not where another of that size is that the pointer is on, behind it")
        expect(takenSmall([CGRect(x: 530, y: 60, width: 500, height: 775)]) == CGPoint(x: 520, y: 40),
               "though one of another size is still another window")
    }
    do {
        // That goes for the window dragged out of its zone, and no other.
        let (surface, snapper, _) = pressedInZone()
        release(surface, snapper, 0)
        surface.windowUnderPointer = 8
        surface.frames[8] = start
        drag(surface, snapper, to: CGPoint(x: 720, y: 50), 0)
        surface.frames[7] = pulled
        surface.report(7)
        // One of window 8's size, far from the pointer.
        surface.stands[8] = [CGRect(x: 0, y: 400, width: 400, height: 300)]
        snapper.handle(rightDown(at: surface.pointer))
        surface.pointer = CGPoint(x: 730, y: 60)
        snapper.handle(event(.dragged))
        expect(surface.carrying == [8] && surface.moved.last?.origin == CGPoint(x: 150, y: 120),
               "a window carried while another was dragged out of its zone is still looked for within reach of the pointer")
    }

    // What goes on around a window being carried leaves it carried.
    do {
        let (surface, snapper, _) = dragging(at: inLeft)
        snapper.handle(rightDown(at: inLeft))
        snapper.otherButtonsToggle = false
        surface.pointer = CGPoint(x: 210, y: 410)
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 1 && surface.carrying == [7] && surface.shown != nil,
               "the other buttons being taken out of use in the middle of a drag leaves the window carried, and the zones up")
        snapper.displaysChanged()
        surface.pointer = CGPoint(x: 220, y: 420)
        snapper.handle(event(.dragged))
        expect(surface.moved.count == 2 && surface.carrying == [7] && surface.shown != nil, "as do the displays changing")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.putDown == 1 && surface.placed.first?.frame == leftHalf, "until it is let go, and snapped")
    }
    do {
        // A window that is in a zone, dragged out of it and carried on.
        let (surface, snapper, _) = bench([one])
        snapper.otherButtonsToggle = true
        snap(surface, snapper, at: inRight)
        surface.wait(2)
        surface.leftButtonDown = true
        surface.pointer = CGPoint(x: 750, y: 40)
        snapper.handle(event(.down))
        snapper.handle(event(.dragged))
        surface.frames[7] = rightHalf.offsetBy(dx: -30, dy: 10)
        surface.pointer = CGPoint(x: 720, y: 50)
        snapper.handle(event(.dragged))
        surface.report(7)
        expect(surface.resized.count == 1 && surface.resized.first?.size == start.size && snapper.remembered == 0,
               "a window dragged out of its zone gets its size back with the other buttons in use as without")
        // Its old size, as its app and the window server then have it.
        let smaller = CGRect(x: 470, y: 35, width: 400, height: 300)
        surface.frames[7] = smaller
        surface.stands[7] = [smaller]
        snapper.handle(rightDown(at: surface.pointer))
        surface.pointer = inLeft
        snapper.handle(event(.dragged))
        expect(surface.carrying == [7] && surface.moved.last?.origin == CGPoint(x: -50, y: 385), "and is carried at that size")
        release(surface, snapper, 0)
        land(surface)
        surface.settle()
        surface.report(7)
        expect(surface.placed.last?.frame == leftHalf && snapper.remembered == 1, "to be snapped and remembered where it is let go")
        surface.wait(2)
        pull(surface)
        expect(surface.resized.count == 2 && surface.resized.last?.size == smaller.size, "with the size it was carried at as the one to give back")
    }

    // Every way a drag ends puts the window down.
    do {
        let (surface, snapper, _) = dragging(at: inLeft)
        snapper.handle(rightDown(at: inLeft))
        surface.leftButtonDown = false
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.moved.isEmpty && surface.putDown == 1 && surface.carrying.isEmpty,
               "word of the mouse moving that comes when the button is up already moves nothing, and the window is put down")
        expect(surface.highlighted?.frame == leftHalf, "nor does it light the zone the pointer has gone on to since")
        release(surface, snapper, 0)
        land(surface)
        expect(surface.putDown == 1 && surface.placed.first?.frame == leftHalf,
               "so the window snaps where the pointer was when the button was last known to be down")
    }
    do {
        let (surface, snapper, _) = dragging(at: inLeft)
        snapper.handle(rightDown(at: inLeft))
        surface.leftButtonDown = false
        snapper.handle(event(.flagsChanged, shift))
        expect(surface.putDown == 1 && surface.carrying.isEmpty && surface.shown == nil, "a button that came up without word of it puts the window down at the next key")
    }
    do {
        let (surface, snapper, _) = dragging(at: inLeft)
        snapper.handle(rightDown(at: inLeft))
        snapper.handle(event(.down))
        expect(surface.putDown == 1 && surface.carrying.isEmpty, "as does a new press")
        surface.pointer = inRight
        snapper.handle(event(.dragged))
        expect(surface.moved.isEmpty, "after which the window is not moved")
    }
    do {
        let (surface, snapper, _) = dragging(at: inLeft)
        snapper.handle(rightDown(at: inLeft))
        snapper.setActive(false)
        expect(surface.putDown == 1 && surface.carrying.isEmpty, "and the snapper being stopped")
    }

    // MARK: An app that is behind

    // What an app says of a window that macOS is dragging runs behind the
    // pointer. The snapper goes by its surface's clock in waiting for it.
    for (wait, known) in [(0.4, true), (0.6, false)] as [(TimeInterval, Bool)] {
        let (surface, snapper, _) = bench([one])
        surface.leftButtonDown = true
        surface.pointer = inLeft
        snapper.handle(event(.down, shift))
        snapper.handle(event(.dragged, shift))
        surface.pointer = CGPoint(x: inLeft.x + 70, y: inLeft.y)
        snapper.handle(event(.dragged, shift))
        surface.wait(wait)
        snapper.handle(event(.dragged, shift))
        expect(surface.shown == nil && surface.framesAsked == 3, "a window whose app has not said it moved brings up no zones yet")
        surface.frames[7] = start.offsetBy(dx: 70, dy: 0)
        snapper.handle(event(.dragged, shift))
        expect((surface.shown != nil) == known && surface.framesAsked == (known ? 4 : 3),
               "said \(wait) seconds after the pointer was 70 points on, it \(known ? "still does" : "comes too late")")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.count == (known ? 1 : 0), "and the window is \(known ? "snapped" : "left where it was dropped")")
    }

    // MARK: Space around the zones

    do {
        let (surface, snapper, _) = bench([one])
        snapper.spacing = ZoneSpacing(gap: 8, margin: 12)
        drag(surface, snapper, to: inLeft, shift)
        expect(surface.shown == [SnapScreen(uuid: "one", bounds: bounds, usable: usable, layout: .halves,
                                            spacing: ZoneSpacing(gap: 8, margin: 12))], "the zones are drawn with their spacing")
        release(surface, snapper, shift)
        land(surface)
        expect(surface.placed.last?.frame == CGRect(x: 12, y: 37, width: 484, height: 751),
               "and the window is set in from its zone: \(String(describing: surface.placed.last?.frame))")
    }
}
