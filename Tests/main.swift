// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Standalone tests for the parts of Doc Lock that do not need real displays:
// matching the Dock to a display, the guard strips and their corners, and the
// retry count. Run with ./build.sh test

import CoreGraphics
import Foundation

var checks = 0
var failures = 0

func expect(_ condition: Bool, _ message: @autoclosure () -> String) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL: \(message())")
    }
}

// MARK: - Layouts

struct Layout {
    let name: String
    let displays: [Display]

    subscript(name: String) -> Display { displays.first { $0.name == name }! }
}

func display(_ id: UInt32, _ name: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) -> Display {
    Display(id: id, uuid: "uuid-\(id)", name: name,
            bounds: CGRect(x: x, y: y, width: w, height: h), isMain: x == 0 && y == 0)
}

let laptopUnderExternal = Layout(name: "laptop under an external", displays: [
    display(1, "laptop", x: 0, y: 0, w: 1512, h: 982),
    display(2, "external", x: -524, y: -1440, w: 2560, h: 1440),
])
let sideBySide = Layout(name: "side by side", displays: [
    display(1, "left", x: 0, y: 0, w: 1920, h: 1080),
    display(2, "right", x: 1920, y: 0, w: 1920, h: 1080),
])
/// Three in a row with their bottom edges level.
let threeInARow = Layout(name: "three displays in a row", displays: [
    display(1, "laptop", x: 0, y: 0, w: 1512, h: 982),
    display(2, "left", x: -1920, y: -98, w: 1920, h: 1080),
    display(3, "right", x: 1512, y: -458, w: 2560, h: 1440),
])
/// One above the laptop and one beside it, with a lower bottom edge.
let threeInAnL = Layout(name: "three displays in an L", displays: [
    display(1, "laptop", x: 0, y: 0, w: 1512, h: 982),
    display(2, "above", x: -204, y: -1080, w: 1920, h: 1080),
    display(3, "beside", x: 1512, y: 0, w: 1920, h: 1080),
])
let ultrawideAboveLaptop = Layout(name: "ultrawide above a laptop", displays: [
    display(1, "laptop", x: 0, y: 0, w: 1512, h: 982),
    display(2, "ultrawide", x: -964, y: -1440, w: 3440, h: 1440),
])
/// The laptop is below the external but hangs off its right-hand end.
let offsetLaptop = Layout(name: "offset laptop", displays: [
    display(1, "external", x: 0, y: 0, w: 2560, h: 1440),
    display(2, "laptop", x: 1800, y: 1440, w: 1512, h: 982),
])
/// The upper display's whole bottom edge is covered by the lower one.
let smallAboveLarge = Layout(name: "small display above a large one", displays: [
    display(1, "large", x: 0, y: 0, w: 2560, h: 1440),
    display(2, "small", x: 768, y: -768, w: 1024, h: 768),
])

let layouts = [laptopUnderExternal, sideBySide, threeInARow, threeInAnL,
               ultrawideAboveLaptop, offsetLaptop, smallAboveLarge]

// MARK: - Which display is the Dock on?

/// The frame the Accessibility API reports for a bottom Dock. On macOS 27 a
/// shown Dock measures 52 points high and floats 10 points above the edge.
/// `revealed` runs from 1 (shown) to 0 (hidden); `drop` is how far below the
/// edge a hidden Dock rests, which has not been measured, so several are tried.
func dockFrame(on display: Display, width: CGFloat, height: CGFloat, revealed: CGFloat, drop: CGFloat = 0) -> CGRect {
    let gap: CGFloat = 10
    let shownY = display.bounds.maxY - gap - height
    let hiddenY = display.bounds.maxY + drop
    return CGRect(x: display.bounds.midX - width / 2, y: hiddenY + (shownY - hiddenY) * revealed,
                  width: width, height: height)
}

/// What Doc Lock used to do: take the display nearest the middle of the Dock.
func nearestDisplay(to frame: CGRect, among displays: [Display]) -> Display? {
    func distance(_ r: CGRect) -> CGFloat {
        let dx = max(r.minX - frame.midX, 0, frame.midX - r.maxX)
        let dy = max(r.minY - frame.midY, 0, frame.midY - r.maxY)
        return dx * dx + dy * dy
    }
    return displays.min { distance($0.bounds) < distance($1.bounds) }
}

let dockStates: [(name: String, revealed: CGFloat, drop: CGFloat)] = [
    ("visible", 1, 0),
    ("three quarters visible", 0.75, 0),
    ("half visible", 0.5, 0),
    ("a quarter visible", 0.25, 0),
    ("hidden", 0, 0),
    ("hidden, 4 points below the edge", 0, 4),
    ("hidden, 20 points below the edge", 0, 20),
]
let dockSizes: [(width: CGFloat, height: CGFloat)] = [(304, 52), (900, 70), (1400, 96)]

var placements = 0
var misplacedBefore: [String] = []
for layout in layouts {
    for display in layout.displays {
        for size in dockSizes where size.width <= display.bounds.width {
            for state in dockStates {
                let frame = dockFrame(on: display, width: size.width, height: size.height,
                                      revealed: state.revealed, drop: state.drop)
                let what = "\(layout.name): \(Int(size.width))-point Dock \(state.name) on “\(display.name)”"
                let found = DockPlacement.display(holding: frame, among: layout.displays)
                expect(found?.id == display.id, "\(what) was placed on “\(found?.name ?? "nothing")”")
                placements += 1
                if nearestDisplay(to: frame, among: layout.displays)?.id != display.id {
                    misplacedBefore.append(what)
                }
            }
        }
    }
}
// The cases must include the ones the old rule got wrong, or they prove little.
expect(!misplacedBefore.isEmpty, "no case catches the old nearest-display rule")
expect(misplacedBefore.contains { $0.contains("hidden on “external”") && $0.contains("laptop under an external") },
       "the reported bug, a hidden Dock on a display with another below it, is not among the cases")
expect(DockPlacement.display(holding: .zero, among: []) == nil, "a Dock was placed with no displays connected")

// MARK: - Guard strips

func segments(_ layout: Layout, _ name: String) -> [[CGFloat]] {
    GuardZone.exposedBottomSegments(of: layout[name], among: layout.displays).map { [$0.start, $0.end] }
}
expect(segments(sideBySide, "left") == [[0, 1920]], "side by side: left edge segments \(segments(sideBySide, "left"))")
expect(segments(laptopUnderExternal, "external") == [[-524, 0], [1512, 2036]],
       "laptop under an external: the external's exposed edge is \(segments(laptopUnderExternal, "external"))")
expect(segments(laptopUnderExternal, "laptop") == [[0, 1512]],
       "laptop under an external: the laptop's exposed edge is \(segments(laptopUnderExternal, "laptop"))")
expect(segments(ultrawideAboveLaptop, "ultrawide") == [[-964, 0], [1512, 2476]],
       "ultrawide above a laptop: the ultrawide's exposed edge is \(segments(ultrawideAboveLaptop, "ultrawide"))")
expect(segments(offsetLaptop, "external") == [[0, 1800]],
       "offset laptop: the external's exposed edge is \(segments(offsetLaptop, "external"))")
// The display beside the laptop reaches up to the same row, so it covers the
// right-hand end of the upper display's edge.
expect(segments(threeInAnL, "above") == [[-204, 0]],
       "three displays in an L: the upper display's exposed edge is \(segments(threeInAnL, "above"))")
// Nowhere to push against: the Dock cannot be brought to this display.
expect(segments(smallAboveLarge, "small").isEmpty,
       "small above large: the small display's edge should be wholly covered, got \(segments(smallAboveLarge, "small"))")

func zones(_ layout: Layout, dockOn name: String) -> [GuardZone] {
    GuardZone.zones(for: layout.displays, exempt: [layout[name].id])
}
expect(zones(sideBySide, dockOn: "right").count == 1, "side by side: one strip expected on the display without the Dock")
expect(zones(laptopUnderExternal, dockOn: "laptop").count == 2,
       "laptop under an external: a strip either side of the laptop expected")
expect(zones(laptopUnderExternal, dockOn: "external").count == 1, "laptop under an external: one strip on the laptop expected")
expect(zones(smallAboveLarge, dockOn: "large").isEmpty, "small above large: nothing needs guarding")

// MARK: - Corners

/// Moves the pointer along `path` and returns the movements that were delivered.
func delivered(_ path: [CGPoint], zones: [GuardZone]) -> [CGPoint] {
    var filter = StripFilter()
    return path.filter { filter.admits($0, zones: zones) }
}

/// A slide along one row, a point at a time.
func slide(from: CGFloat, to: CGFloat, y: CGFloat) -> [CGPoint] {
    stride(from: from, through: to, by: from <= to ? 1 : -1).map { CGPoint(x: $0, y: y) }
}

func xs(_ points: [CGPoint]) -> [CGFloat] { points.map(\.x) }

// One guarded display, with the Dock's display to its right. Its bottom row is
// y = 1079 and its corners are at x = 0 and x = 1919.
do {
    let strip = zones(sideBySide, dockOn: "right")
    let row: CGFloat = 1079

    let across = delivered(slide(from: 0, to: 1919, y: row), zones: strip)
    expect(xs(across) == [0, 1919], "sliding along a strip should trigger both corners, delivered \(xs(across))")

    let back = delivered(slide(from: 1919, to: 0, y: row), zones: strip)
    expect(xs(back) == [1919, 0], "sliding back along a strip should trigger both corners, delivered \(xs(back))")

    let thereAndBack = delivered(slide(from: 0, to: 1919, y: row) + slide(from: 1918, to: 0, y: row), zones: strip)
    expect(xs(thereAndBack) == [0, 1919, 0], "a corner should trigger again after a trip to the other one, delivered \(xs(thereAndBack))")

    let resting = delivered(Array(repeating: CGPoint(x: 0, y: row), count: 200), zones: strip)
    expect(resting.count == 1, "pushing into a corner delivered \(resting.count) movements, not 1")

    var trembling: [CGPoint] = []
    for wobble in 0..<200 { trembling.append(CGPoint(x: CGFloat(wobble % 4), y: row - CGFloat(wobble % 3))) }
    expect(delivered(trembling, zones: strip).count == 1,
           "a hand trembling in a corner delivered \(delivered(trembling, zones: strip).count) movements, not 1")

    // Sideways along the strip and back: the pointer never left the edge as
    // far as the Dock can tell, so the corner must not trigger a second time.
    var wiggling: [CGPoint] = []
    for _ in 0..<20 { wiggling += slide(from: 0, to: 60, y: row) + slide(from: 59, to: 1, y: row) }
    expect(delivered(wiggling, zones: strip).count == 1,
           "wiggling along the strip beside a corner delivered \(delivered(wiggling, zones: strip).count) movements, not 1")

    // Up out of the strip and straight back down: the Dock saw the pointer
    // leave, so the corner triggers again.
    let lifted = delivered([CGPoint(x: 0, y: row), CGPoint(x: 0, y: row - 30), CGPoint(x: 0, y: row)], zones: strip)
    expect(lifted.count == 3, "leaving the strip and coming back to the corner should deliver everything, got \(lifted.count) of 3")

    // The shortest trip out of the strip still counts.
    let top = strip[0].rect.minY
    let justOut = delivered([CGPoint(x: 0, y: row), CGPoint(x: 0, y: top - 1), CGPoint(x: 0, y: row)], zones: strip)
    expect(justOut.count == 3, "any trip out of the strip should re-arm the corner, got \(justOut.count) of 3")
    let justIn = delivered([CGPoint(x: 0, y: row), CGPoint(x: 0, y: top), CGPoint(x: 0, y: row)], zones: strip)
    expect(justIn.count == 1, "a trip that stays in the strip should not re-arm the corner, got \(justIn.count) of 3")

    let aboveCorner = delivered([CGPoint(x: 0, y: row - 5)], zones: strip)
    expect(aboveCorner.isEmpty, "a movement in the strip above the corner should be withheld")

    let middle = delivered(slide(from: 400, to: 1500, y: row), zones: strip)
    expect(middle.isEmpty, "movements along the middle of a strip should all be withheld, delivered \(middle.count)")

    let elsewhere = delivered(slide(from: 0, to: 1919, y: 500), zones: strip)
    expect(elsewhere.count == 1920, "movements outside the strip should all be delivered")

    // The right corner touches the Dock's display, which is not guarded. Hopping
    // across the join and back must not turn into a stream at the corner.
    var hopping: [CGPoint] = []
    for _ in 0..<50 { hopping += [CGPoint(x: 1919, y: row), CGPoint(x: 1920, y: row)] }
    let hops = delivered(hopping, zones: strip)
    expect(hops.filter { $0.x == 1919 }.count == 1, "hopping across the join delivered \(hops.filter { $0.x == 1919 }.count) corner movements, not 1")
    expect(hops.filter { $0.x == 1920 }.count == 50, "movements on the Dock's own display should all be delivered")
}

// Three in a row with level bottom edges, Dock on the right-hand one. The left
// display's right corner (x = -1) touches the laptop's left corner (x = 0).
do {
    let strips = zones(threeInARow, dockOn: "right")
    let row: CGFloat = 981

    let rightwards = delivered(slide(from: -1920, to: 1511, y: row), zones: strips)
    expect(xs(rightwards) == [-1920, -1, 1511],
           "corners that touch should count once; sliding right delivered \(xs(rightwards))")

    let leftwards = delivered(slide(from: 1511, to: -1920, y: row), zones: strips)
    expect(xs(leftwards) == [1511, 0, -1920],
           "corners that touch should count once; sliding left delivered \(xs(leftwards))")

    var straddling: [CGPoint] = []
    for _ in 0..<50 { straddling += [CGPoint(x: -1, y: row), CGPoint(x: 0, y: row)] }
    expect(delivered(straddling, zones: strips).count == 1,
           "rocking between two touching corners delivered \(delivered(straddling, zones: strips).count) movements, not 1")
}

// Corners at different heights do not touch: each is its own corner.
do {
    let strips = zones(threeInAnL, dockOn: "above")
    // The laptop's right corner is at (1511, 981); the display beside it has its
    // left corner at (1512, 1079).
    let path = [CGPoint(x: 1511, y: 981), CGPoint(x: 1512, y: 1079)]
    expect(delivered(path, zones: strips).count == 2, "corners 98 points apart should each trigger")
}

// A strip that ends where a lower display begins has only its outer corner.
do {
    let strips = zones(laptopUnderExternal, dockOn: "laptop")
    let row: CGFloat = -1   // the external's bottom row
    let leftStrip = delivered(slide(from: -524, to: -1, y: row), zones: strips)
    expect(xs(leftStrip) == [-524], "only the display's own corner should trigger, delivered \(xs(leftStrip))")
    let rightStrip = delivered(slide(from: 1512, to: 2035, y: row), zones: strips)
    expect(xs(rightStrip) == [2035], "only the display's own corner should trigger, delivered \(xs(rightStrip))")
    // Over the laptop there is no strip: the pointer just crosses onto it.
    let overLaptop = delivered(slide(from: 0, to: 1511, y: row), zones: strips)
    expect(overLaptop.count == 1512, "movements above the lower display should all be delivered")
}

// MARK: - Drags

/// Drags along `path` and returns where each movement was reported to be.
func dragged(_ path: [CGPoint], zones: [GuardZone]) -> [CGPoint] {
    var filter = StripFilter()
    return path.map { filter.placeDrag($0, zones: zones) }
}

// The same guarded display: bottom edge at y = 1080, bottom row y = 1079.
do {
    let strip = zones(sideBySide, dockOn: "right")
    let up: CGFloat = 1080 - GuardZone.dragReach - 1

    let pressed = slide(from: 400, to: 900, y: 1079)
    let reported = dragged(pressed, zones: strip)
    expect(reported.count == pressed.count, "every drag movement should be delivered")
    expect(reported.allSatisfy { $0.y == up }, "a drag along the bottom row should be reported at y = \(up)")
    expect(xs(reported) == xs(pressed), "a drag along the edge should keep its place along the edge")

    let pastEdge = dragged([CGPoint(x: 500, y: 1080.5)], zones: strip)
    expect(pastEdge == [CGPoint(x: 500, y: up)], "a drag reported just past the edge should be lifted too")

    let higher = slide(from: 400, to: 900, y: 1080 - GuardZone.dragReach - 1)
    expect(dragged(higher, zones: strip) == higher, "a drag in the strip but off the edge should be left as it is")

    let above = slide(from: 400, to: 900, y: 600)
    expect(dragged(above, zones: strip) == above, "a drag outside the strip should be left as it is")

    let ownDisplay = slide(from: 1920, to: 2400, y: 1079)
    expect(dragged(ownDisplay, zones: strip) == ownDisplay, "a drag along the Dock's own display should be left as it is")

    let intoCorner = dragged(Array(repeating: CGPoint(x: 0, y: 1079), count: 50), zones: strip)
    expect(intoCorner.first == CGPoint(x: 0, y: 1079), "a drag into a corner should reach the corner once")
    expect(intoCorner.dropFirst().allSatisfy { $0.y == up }, "a drag held in a corner should then be reported above the edge")

    // Dragging down onto the edge and back up again.
    let down = stride(from: CGFloat(1060), through: 1079, by: 1).map { CGPoint(x: 700, y: $0) }
    let path = down + down.reversed()
    let seen = dragged(path, zones: strip)
    expect(seen.map(\.y).max() == up, "a drag should never be reported on the edge, got as low as \(seen.map(\.y).max() ?? 0)")
    expect(zip(path, seen).allSatisfy { $0.y >= 1080 - GuardZone.dragReach || $0 == $1 },
           "only movements on the edge should be changed")
}

// With no strips nothing is changed.
do {
    let path = slide(from: 0, to: 300, y: 1079)
    expect(dragged(path, zones: []) == path, "with nothing guarded a drag should be left as it is")
}

// MARK: - Retries

do {
    var retry = RetryPolicy()
    var holds: [TimeInterval] = []
    while !retry.hasGivenUp {
        holds.append(retry.hold)
        retry.recordFailure(from: retry.generation)
    }
    expect(holds.count == RetryPolicy.limit, "gave up after \(holds.count) failures, not \(RetryPolicy.limit)")
    expect(zip(holds, holds.dropFirst()).allSatisfy { $0 < $1 }, "each try should push for longer, got \(holds)")
    expect(holds.first == RetryPolicy.firstHold, "the first try should use the normal push")

    let old = retry.generation
    retry.startOver()
    expect(!retry.hasGivenUp && retry.failures == 0, "starting over should forget the failures")
    expect(retry.hold == RetryPolicy.firstHold, "starting over should go back to the normal push")
    retry.recordFailure(from: old)
    expect(retry.failures == 0, "a push that was running when the count started over was counted")
    retry.recordFailure(from: retry.generation)
    expect(retry.failures == 1, "a push from the current start was not counted")
}

// MARK: - Result

print("\(placements) Dock placements across \(layouts.count) layouts; the old nearest-display rule gets \(misplacedBefore.count) of them wrong.")
print(failures == 0 ? "All \(checks) checks passed." : "\(failures) of \(checks) checks failed.")
exit(failures == 0 ? 0 : 1)
