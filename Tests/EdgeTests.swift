// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for a Dock kept at the left or right of the screen: the same strips,
// corners, pushes and keeping as for one at the bottom, turned on their side.
// Also for knowing the chosen display again when it comes back under another
// UUID.

import CoreGraphics
import Foundation

func runEdgeTests() {
    let sides: [DockEdge] = [.left, .right]

    // MARK: The edge itself

    expect(DockEdge.allCases == [.bottom, .left, .right], "the Dock can be at the bottom, the left or the right")
    expect(DockEdge.allCases.map(\.rawValue) == ["bottom", "left", "right"], "named as the Dock's own settings name them")
    expect(DockEdge(orientation: "left") == .left && DockEdge(orientation: "right") == .right
        && DockEdge(orientation: "bottom") == .bottom, "each of those names is read as its edge")
    expect(DockEdge(orientation: nil) == .bottom && DockEdge(orientation: "top") == .bottom
        && DockEdge(orientation: "") == .bottom, "a Dock whose settings say nothing, or nonsense, is at the bottom")
    expect(DockEdge.allCases.map(\.isLevel) == [true, false, false], "only the bottom edge runs from side to side")
    expect(DockEdge.allCases.map(\.isFar) == [true, false, true], "the bottom and the right are where coordinates are greatest")

    do {
        let p = CGPoint(x: 3, y: 7)
        expect(DockEdge.bottom.along(p) == 3 && DockEdge.bottom.across(p) == 7, "along the bottom is across the screen, and across it is down")
        for edge in sides {
            expect(edge.along(p) == 7 && edge.across(p) == 3, "along the \(edge) side is down the screen, and across it is sideways")
            expect(edge.point(along: 3, across: 7) == CGPoint(x: 7, y: 3), "a point given that way round for the \(edge)")
        }
        expect(DockEdge.bottom.point(along: 3, across: 7) == p, "and as it is for the bottom")

        let r = CGRect(x: 10, y: 20, width: 100, height: 50)
        expect(DockEdge.bottom.span(of: r) == (10, 110) && DockEdge.bottom.depth(of: r) == (20, 70),
               "a rectangle runs along the bottom from left to right, and across it from top to bottom")
        for edge in sides {
            expect(edge.span(of: r) == (20, 70) && edge.depth(of: r) == (10, 110), "and the other way about for the \(edge)")
        }
        expect(DockEdge.bottom.line(of: r) == 70 && DockEdge.left.line(of: r) == 10 && DockEdge.right.line(of: r) == 110,
               "each edge is where the rectangle ends on that side")

        // What lies beyond an edge: a rectangle that reaches the edge and
        // goes on past it.
        func beyondBottom(_ y: CGFloat) -> Bool {
            DockEdge.bottom.isCrossed(at: 70, by: CGRect(x: 0, y: y, width: 10, height: 10))
        }
        expect(beyondBottom(70), "a display that starts at the bottom edge is below it")
        expect(beyondBottom(65), "as is one that straddles it")
        expect(!beyondBottom(60), "one that ends at the edge is the display itself, or beside it")
        expect(!beyondBottom(71), "and one that starts further down does not touch it")
        func beyondRight(_ x: CGFloat) -> Bool {
            DockEdge.right.isCrossed(at: 110, by: CGRect(x: x, y: 0, width: 10, height: 10))
        }
        expect(beyondRight(110) && beyondRight(105) && !beyondRight(100) && !beyondRight(111),
               "the same goes for the right edge")
        func beyondLeft(_ x: CGFloat) -> Bool {
            DockEdge.left.isCrossed(at: 10, by: CGRect(x: x, y: 0, width: 10, height: 10))
        }
        expect(beyondLeft(0), "a display that ends at the left edge is beyond it")
        expect(beyondLeft(5), "as is one that straddles it")
        expect(!beyondLeft(10), "one that starts at the edge is the display itself")
        expect(!beyondLeft(-5), "and one that ends short of it does not touch it")
    }

    // MARK: Which display a Dock at the side is on

    let upper = display(1, "upper", x: 0, y: 0, w: 1920, h: 1080)
    let lower = display(2, "lower", x: 0, y: 1080, w: 1920, h: 1080)
    let stacked = [upper, lower]
    let left = sideBySide["left"], right = sideBySide["right"]

    do {
        func found(_ frame: CGRect, _ displays: [Display], _ edge: DockEdge) -> String? {
            DockPlacement.display(holding: frame, among: displays, at: edge)?.name
        }
        // One above the other, both with their left edges free.
        let shown = CGRect(x: 0, y: 340, width: 64, height: 400)
        expect(found(shown, stacked, .left) == "upper", "a Dock at the left of the upper display is on it")
        expect(found(shown.offsetBy(dx: 0, dy: 1080), stacked, .left) == "lower", "and one at the left of the lower display on that")
        expect(found(shown.offsetBy(dx: -68, dy: 0), stacked, .left) == "upper", "also when it is hidden, just off the edge")
        expect(found(shown.offsetBy(dx: 1856, dy: 1080), stacked, .right) == "lower", "a Dock at the right of the lower display is on it")
        expect(found(shown.offsetBy(dx: 1924, dy: 0), stacked, .right) == "upper", "and one hidden off the right of the upper on that")

        // Side by side: only the outer edges are free.
        expect(found(CGRect(x: 3772, y: 340, width: 64, height: 400), sideBySide.displays, .right) == "right",
               "a Dock at the right goes by the right edge it sits on")
        expect(found(CGRect(x: 3844, y: 340, width: 64, height: 400), sideBySide.displays, .right) == "right",
               "hidden off it too")
        expect(found(CGRect(x: 4, y: 340, width: 64, height: 400), sideBySide.displays, .left) == "left",
               "and one at the left by the left edge")

        // Hidden off the left of the display beside the laptop, the Dock lies
        // wholly inside the laptop, and still belongs to the display whose
        // edge it sits on.
        let hiddenInLaptop = CGRect(x: 1444, y: 1000, width: 64, height: 60)
        expect(found(hiddenInLaptop, threeInAnL.displays, .left) == "beside",
               "a hidden Dock belongs to the display whose edge it is on, not the one it is in")
        expect(found(hiddenInLaptop, threeInAnL.displays, .bottom) != "beside",
               "which edge that is depends on where the Dock is kept")

        // Astride the line between two displays, the Dock goes to the one
        // whose middle it is nearer: a Dock is centred on its display.
        let short = display(3, "short", x: 0, y: 1080, w: 1920, h: 600)
        let astride = CGRect(x: 0, y: 880, width: 64, height: 400)
        for displays in [[upper, short], [short, upper]] {
            expect(found(astride, displays, .left) == "short", "astride two displays, the nearer middle wins")
        }
        // With nothing to choose between them, the one listed first has it.
        for displays in [stacked, [lower, upper]] {
            expect(DockPlacement.display(holding: astride, among: displays, at: .left) == displays[0],
                   "a Dock exactly astride two displays that are alike goes to the first")
        }
        for edge in DockEdge.allCases {
            expect(found(shown, [], edge) == nil, "with no displays there is no answer for a Dock at the \(edge)")
        }
        // Level with the bottom of one display but beside it, and over
        // another whose bottom is further off.
        let low = display(4, "low", x: 0, y: 0, w: 1000, h: 800)
        let deep = display(5, "deep", x: 1000, y: 0, w: 1000, h: 900)
        expect(found(CGRect(x: 1400, y: 730, width: 200, height: 60), [low, deep], .bottom) == "deep",
               "being beside a display counts against it as much as being off its edge")
    }

    // MARK: The free stretches of a side

    // A short display with a tall one to its right.
    let short = display(1, "short", x: 0, y: 0, w: 1000, h: 500)
    let tall = display(2, "tall", x: 1000, y: 0, w: 1000, h: 1500)
    let stepped = [short, tall]

    do {
        func free(_ display: Display, _ displays: [Display], _ edge: DockEdge) -> [[CGFloat]] {
            GuardZone.exposedSegments(of: display, among: displays, along: edge).map { [$0.start, $0.end] }
        }
        expect(free(upper, stacked, .left) == [[0, 1080]] && free(lower, stacked, .left) == [[1080, 2160]],
               "one above the other: the whole left side of each is free")
        expect(free(upper, stacked, .right) == [[0, 1080]] && free(lower, stacked, .right) == [[1080, 2160]],
               "and the whole right side")
        expect(free(upper, stacked, .bottom).isEmpty && free(lower, stacked, .bottom) == [[0, 1920]],
               "while only the lower one has a free bottom edge")
        expect(free(left, sideBySide.displays, .left) == [[0, 1080]] && free(right, sideBySide.displays, .left).isEmpty,
               "side by side: only the left display has a free left side")
        expect(free(right, sideBySide.displays, .right) == [[0, 1080]] && free(left, sideBySide.displays, .right).isEmpty,
               "and only the right display a free right side")
        expect(free(tall, stepped, .left) == [[500, 1500]], "below a shorter neighbour the side is free: \(free(tall, stepped, .left))")
        expect(free(short, stepped, .right).isEmpty, "the shorter one's side is all covered")
        expect(free(tall, stepped, .right) == [[0, 1500]] && free(short, stepped, .left) == [[0, 500]],
               "and the outer sides are free from top to bottom")
        // A display above does not cover a side.
        expect(free(laptopUnderExternal["laptop"], laptopUnderExternal.displays, .left) == [[0, 982]],
               "a display above leaves the side free")
        // A free stretch has to be a point long to be worth anything.
        func freeBeside(neighbourTo y: CGFloat) -> [[CGFloat]] {
            let neighbour = Display(id: 3, uuid: "uuid-3", name: "neighbour",
                                    bounds: CGRect(x: -500, y: 0, width: 500, height: y), isMain: false)
            return free(short, [short, neighbour], .left)
        }
        expect(freeBeside(neighbourTo: 499) == [[499, 500]], "a single point of free side counts")
        expect(freeBeside(neighbourTo: 499.5).isEmpty, "half a point does not")
    }

    // MARK: Strips down a side

    do {
        let leftStrips = GuardZone.zones(for: stepped, exempt: [short.id], along: .left)
        expect(leftStrips == [GuardZone(rect: CGRect(x: 998, y: 500, width: 12, height: 1000), edge: .left, line: 1000,
                                        hasFirstCorner: false, hasLastCorner: true)],
               "a strip down the free part of the left side, from just outside it to ten points in: \(leftStrips)")
        let rightStrips = GuardZone.zones(for: stepped, exempt: [short.id], along: .right)
        expect(rightStrips == [GuardZone(rect: CGRect(x: 1990, y: 0, width: 12, height: 1500), edge: .right, line: 2000,
                                         hasFirstCorner: true, hasLastCorner: true)],
               "and one down the right side, from ten points in to just outside: \(rightStrips)")
        let bottomStrips = GuardZone.zones(for: stepped, exempt: [tall.id], along: .bottom)
        expect(bottomStrips == [GuardZone(rect: CGRect(x: 0, y: 490, width: 1000, height: 12), edge: .bottom, line: 500,
                                          hasFirstCorner: true, hasLastCorner: true)],
               "as along the bottom, from ten points above to just below: \(bottomStrips)")
        expect(GuardZone.zones(for: stacked, exempt: [], along: .left).map(\.rect)
            == [CGRect(x: -2, y: 0, width: 12, height: 1080), CGRect(x: -2, y: 1080, width: 12, height: 1080)],
               "with nothing exempt every display gets its strip")
        expect(GuardZone.zones(for: sideBySide.displays, exempt: [left.id], along: .left).isEmpty,
               "a display with no free side needs no strip")

        // The left strip of the tall display: its lower end is a corner of
        // the display, its upper end is not.
        let strip = leftStrips[0]
        expect(strip.corner(at: CGPoint(x: 1000, y: 1499)) == CGPoint(x: 1000, y: 1500), "the last point down the side is the corner")
        expect(strip.corner(at: CGPoint(x: 1000.5, y: 1499.5)) == CGPoint(x: 1000, y: 1500), "wherever in that point")
        expect(strip.corner(at: CGPoint(x: 999, y: 1499)) == CGPoint(x: 1000, y: 1500), "or just past the edge")
        expect(strip.corner(at: CGPoint(x: 1001, y: 1499)) == nil, "a point in from the side is not in the corner")
        expect(strip.corner(at: CGPoint(x: 1000, y: 1498.5)) == nil, "nor is one a little way up")
        expect(strip.corner(at: CGPoint(x: 1000, y: 500)) == nil, "the end that is not a corner of the display has none")

        // The right strip has a corner at each end.
        let far = rightStrips[0]
        expect(far.corner(at: CGPoint(x: 1999, y: 0)) == CGPoint(x: 2000, y: 0), "the top right corner")
        expect(far.corner(at: CGPoint(x: 1999, y: 0.5)) == CGPoint(x: 2000, y: 0), "wherever in its one point")
        expect(far.corner(at: CGPoint(x: 1999, y: 1499)) == CGPoint(x: 2000, y: 1500), "and the bottom right")
        expect(far.corner(at: CGPoint(x: 1998.5, y: 0)) == nil, "a point in from the side is not in the corner")
        expect(far.corner(at: CGPoint(x: 1999, y: 1)) == nil && far.corner(at: CGPoint(x: 1999, y: 1498.5)) == nil,
               "nor is one further along the side")
        let noCorners = GuardZone(rect: far.rect, edge: .right, line: 2000, hasFirstCorner: false, hasLastCorner: false)
        expect(noCorners.corner(at: CGPoint(x: 1999, y: 0)) == nil && noCorners.corner(at: CGPoint(x: 1999, y: 1499)) == nil,
               "a strip that ends short of the display's corners has none")

        // Drags against the side are reported just clear of it.
        expect(strip.offEdge(CGPoint(x: 1001, y: 700)) == CGPoint(x: 1002, y: 700), "a drag in the last two points is reported two points in")
        expect(strip.offEdge(CGPoint(x: 1001.5, y: 700)) == CGPoint(x: 1002, y: 700), "wherever in them")
        expect(strip.offEdge(CGPoint(x: 999, y: 700)) == CGPoint(x: 1002, y: 700), "or past the edge")
        expect(strip.offEdge(CGPoint(x: 1002, y: 700)) == nil, "one two points in is left alone")
        expect(strip.offEdge(CGPoint(x: 1000, y: 400)) == nil, "as is one beside the strip")
        expect(far.offEdge(CGPoint(x: 1998, y: 700)) == CGPoint(x: 1997, y: 700), "against the right side it is reported three points in")
        expect(far.offEdge(CGPoint(x: 1999.5, y: 700)) == CGPoint(x: 1997, y: 700), "wherever in the last two points")
        expect(far.offEdge(CGPoint(x: 1997.5, y: 700)) == nil, "and one further in is left alone")

        // What gets through a strip down a side: nothing but one movement
        // into each corner.
        var filter = StripFilter()
        expect(!filter.admits(CGPoint(x: 1000, y: 700), zones: leftStrips), "movement against a guarded side is withheld")
        expect(!filter.admits(CGPoint(x: 1009, y: 700), zones: leftStrips), "all the way across the strip")
        expect(filter.admits(CGPoint(x: 1010, y: 700), zones: leftStrips), "and delivered beyond it")
        expect(filter.admits(CGPoint(x: 1000, y: 1499), zones: leftStrips), "the corner gets one movement")
        expect(!filter.admits(CGPoint(x: 1000, y: 1499), zones: leftStrips), "and no second one")
        expect(filter.placeDrag(CGPoint(x: 1000, y: 700), zones: leftStrips) == CGPoint(x: 1002, y: 700),
               "a drag against the side is reported clear of it")
        expect(filter.placeDrag(CGPoint(x: 1005, y: 700), zones: leftStrips) == CGPoint(x: 1005, y: 700),
               "and one further in where it is")
    }

    // MARK: Pushing against a side

    do {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let toLeft = PushPlan.steps(against: .left, of: screen, at: 400, hold: 0.3)
        expect(toLeft.count == 1 + PushPlan.approach + 12, "a push against a side takes as many steps as one against the bottom")
        expect(toLeft[0] == PushStep(point: CGPoint(x: 50, y: 400), moved: nil, pause: 0.03),
               "it starts fifty points in from the left and is not reported: \(toLeft[0])")
        expect(toLeft[1] == PushStep(point: CGPoint(x: 43.75, y: 400), moved: PointerDelta(x: -6, y: 0), pause: 0.015),
               "the approach comes leftwards in equal strides: \(toLeft[1])")
        expect(toLeft[PushPlan.approach].point == CGPoint(x: 0, y: 400), "and ends on the first column")
        expect(toLeft.dropFirst(1 + PushPlan.approach).allSatisfy {
            $0 == PushStep(point: CGPoint(x: 0, y: 400), moved: PointerDelta(x: -4, y: 0), pause: PushPlan.pressInterval)
        }, "the rest press on leftwards against the edge")

        let toRight = PushPlan.steps(against: .right, of: screen, at: 400, hold: 0.3)
        expect(toRight[0] == PushStep(point: CGPoint(x: 950, y: 400), moved: nil, pause: 0.03),
               "a push against the right starts fifty points in from it: \(toRight[0])")
        expect(toRight[1] == PushStep(point: CGPoint(x: 956.125, y: 400), moved: PointerDelta(x: 6, y: 0), pause: 0.015),
               "and comes rightwards: \(toRight[1])")
        expect(toRight.dropFirst(1 + PushPlan.approach).allSatisfy {
            $0 == PushStep(point: CGPoint(x: 999, y: 400), moved: PointerDelta(x: 4, y: 0), pause: PushPlan.pressInterval)
        }, "pressing rightwards on the last column")
        for steps in [toLeft, toRight] {
            expect(steps.allSatisfy { screen.contains($0.point) }, "every step stays on the display")
        }
        expect(PushPlan.press == 4, "each press is said to have gone four points")

        // A display too narrow for the whole run-up.
        let narrow = CGRect(x: 100, y: 0, width: 30, height: 300)
        let cramped = PushPlan.steps(against: .left, of: narrow, at: 10, hold: 0.05)
        expect(cramped[0].point == CGPoint(x: 129, y: 10), "the run-up does not start beyond a narrow display: \(cramped[0].point)")
        expect(cramped.last?.point == CGPoint(x: 100, y: 10), "and still ends on its first column")
        let crampedRight = PushPlan.steps(against: .right, of: narrow, at: 10, hold: 0.05)
        expect(crampedRight[0].point == CGPoint(x: 100, y: 10) && crampedRight.last?.point == CGPoint(x: 129, y: 10),
               "nor before it, for a push against the right")
    }

    // MARK: Keeping a Dock at the side

    for edge in sides {
        let bench = KeeperBench(stacked, dockOn: upper)
        bench.mac.dockEdge = edge
        let keeper = bench.k
        keeper.start()
        expect(bench.preferences.anchorUUID == upper.uuid, "a Dock at the \(edge) has its display adopted")
        expect(bench.dockGuard.running, "and is guarded")
        expect(bench.dockGuard.zones == GuardZone.zones(for: stacked, exempt: [upper.id], along: edge),
               "with strips down the \(edge) of the other display: \(bench.dockGuard.zones)")
        expect(keeper.indication == (.locked, "Dock locked"), "the icon: \(keeper.indication)")
        expect(keeper.statusText == "Dock is locked to “upper”", "the menu: \(keeper.statusText)")

        // It gets away, and is brought back by a push against that side.
        bench.wait(5)
        bench.mac.dockDisplay = lower
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 1, "an idle Mac gets its Dock pushed back")
        if let push = bench.dockGuard.pushes.first {
            expect(push.edge == edge && push.bounds == upper.bounds, "against the \(edge) of the chosen display")
            expect(push.x == 540, "halfway down it: \(push.x)")
        }
        for _ in 0..<2 {
            bench.finishPush()
            bench.wait(4)
            keeper.refresh()
        }
        bench.finishPush()
        expect(bench.outlook == .gaveUp, "after three failures it stops trying")
        expect(keeper.statusText == "Dock is on “lower”. Doc Lock couldn’t move it. Push the pointer against the \(edge) side of “upper” to bring it over",
               "the menu says which side to push against: \(keeper.statusText)")
    }

    // Side by side, the display whose side is covered cannot have the Dock.
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        bench.mac.dockEdge = .left
        let keeper = bench.k
        keeper.start()
        expect(bench.dockGuard.running && bench.dockGuard.zones.isEmpty, "the other display has no free left side to guard")
        keeper.keepDock(onDisplay: right.uuid)
        expect(bench.outlook == .impossible && bench.dockGuard.pushes.isEmpty, "a Dock at the left cannot go to the display on the right")
        expect(keeper.indication == (.attention, "Dock is on the wrong display"), "the icon: \(keeper.indication)")
        expect(keeper.statusText == "Dock is on “left”. It can’t be moved to “right” because another display covers the whole left side of “right”",
               "the menu says why: \(keeper.statusText)")
    }
    do {
        let bench = KeeperBench([left, right], dockOn: left)
        bench.mac.dockEdge = .right
        let keeper = bench.k
        keeper.start()
        bench.mac.dockDisplay = right
        keeper.refresh()
        expect(bench.outlook == .impossible, "nor can a Dock at the right go to the display on the left")
        expect(keeper.statusText == "Dock is on “right”. It can’t be moved to “left” because another display covers the whole right side of “left”",
               "the menu says why: \(keeper.statusText)")
    }

    // A Dock moved to another edge of the screen is a fresh start.
    do {
        // Corner to corner, so that every edge of both displays is free.
        let first = display(1, "first", x: 0, y: 0, w: 1000, h: 800)
        let second = display(2, "second", x: 1000, y: 800, w: 1000, h: 800)
        let bench = KeeperBench([first, second], dockOn: first)
        let keeper = bench.k
        keeper.start()
        bench.wait(5)
        bench.mac.dockDisplay = second
        keeper.refresh()
        for _ in 0..<2 {
            bench.finishPush()
            bench.wait(4)
            keeper.refresh()
        }
        bench.finishPush()
        expect(bench.outlook == .gaveUp && bench.dockGuard.pushes.allSatisfy { $0.edge == .bottom },
               "three pushes against the bottom have failed")
        bench.wait(60)
        keeper.refresh()
        expect(bench.outlook == .gaveUp, "and time alone changes nothing")

        bench.mac.dockEdge = .left
        keeper.refresh()
        expect(bench.outlook == .waiting(3), "with the Dock moved to the left, trying starts afresh once things have settled: \(String(describing: bench.outlook))")
        bench.wait(3)
        keeper.refresh()
        expect(bench.dockGuard.pushes.count == 4 && bench.dockGuard.pushes.last?.edge == .left
            && bench.dockGuard.pushes.last?.hold == RetryPolicy.firstHold, "the next push is against the left, and a first try")
        expect(bench.dockGuard.pushes.last?.x == 400, "halfway down the first display: \(String(describing: bench.dockGuard.pushes.last?.x))")
        bench.mac.dockDisplay = first
        bench.finishPush()
        expect(bench.dockGuard.zones == [GuardZone(rect: CGRect(x: 998, y: 800, width: 12, height: 800), edge: .left, line: 1000,
                                                   hasFirstCorner: true, hasLastCorner: true)],
               "and once the Dock is back the strips are down that side: \(bench.dockGuard.zones)")
    }

    // MARK: The chosen display under another UUID

    do {
        let dell = DisplayIdentity(vendor: 0x10AC, model: 0xA0C4, serial: 1234)
        func monitor(_ id: UInt32, _ uuid: String, _ identity: DisplayIdentity, x: CGFloat = 1512) -> Display {
            Display(id: id, uuid: uuid, name: "Dell", bounds: CGRect(x: x, y: 0, width: 2560, height: 1440),
                    isMain: false, identity: identity)
        }
        let laptop = display(1, "laptop", x: 0, y: 0, w: 1512, h: 982)
        let external = monitor(2, "port-A", dell)

        /// A keeper that has chosen the external monitor and seen it unplugged.
        func unplugged(_ identity: DisplayIdentity = dell) -> KeeperBench {
            let chosen = monitor(2, "port-A", identity)
            let bench = KeeperBench([laptop, chosen], dockOn: chosen)
            bench.k.start()
            bench.mac.displays = [laptop]
            bench.mac.dockDisplay = laptop
            bench.k.refresh()
            return bench
        }

        do {
            let bench = KeeperBench([laptop, external], dockOn: external)
            bench.k.start()
            expect(bench.preferences.anchorUUID == "port-A" && bench.preferences.anchorIdentity == dell,
                   "the chosen display is remembered by what it says about itself as well")
        }
        do {
            let bench = unplugged()
            expect(bench.k.chosenDisplay == nil && bench.k.disconnectedName == "Dell", "unplugged, the chosen monitor is missed")
            // Back on another port: a new id and a new UUID.
            let moved = Display(id: 3, uuid: "port-B", name: "Dell (2)", bounds: external.bounds, isMain: false, identity: dell)
            bench.mac.displays = [laptop, moved]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == moved && bench.k.disconnectedName == nil,
                   "a monitor that says the same about itself, and was never connected along with it, is taken for it")
            expect(bench.preferences.anchorUUID == "port-A" && bench.preferences.anchorAliases == ["port-B"],
                   "under the UUID it has now, as well as the one it was chosen by")
            expect(bench.preferences.anchorName == "Dell (2)" && bench.preferences.anchorIdentity == dell,
                   "and is called what it is called now")
            let settings = SettingsContent(keeper: bench.k, preferences: bench.preferences,
                                           layouts: ZoneLayoutStore(defaults: scratchDefaults()),
                                           updates: UpdateChecker(feed: nil, current: nil, preferences: bench.preferences,
                                                                  fetch: { _, _ in }, now: { bench.clock }),
                                           runningApps: [], launchAtLogin: false,
                                           about: AboutContent(version: "2.0", build: "3", copyright: nil))
            expect(settings.chosenUUID == "port-B" && settings.disconnectedName == nil && settings.dockIndex == 1,
                   "the Settings window shows it as chosen where it is")
            expect(bench.outlook != nil && bench.k.stray?.target == moved, "and the Dock is to be brought to it")

            // From now on it is known under both, whichever turns up.
            bench.mac.displays = [laptop]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == nil && bench.k.disconnectedName == "Dell (2)", "unplugged again it is missed again")
            bench.mac.displays = [laptop, moved]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == moved, "and back under the newer UUID it is the chosen display")
            bench.mac.displays = [laptop, external]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == external && bench.preferences.anchorName == "Dell", "as it is under the one it was chosen by")

            // Choosing it again where it is changes nothing about it.
            bench.mac.displays = [laptop, moved]
            bench.k.refresh()
            bench.k.keepDock(onDisplay: "port-B")
            expect(bench.preferences.anchorUUID == "port-A" && bench.preferences.anchorAliases == ["port-B"],
                   "the chosen display, chosen again under its newer UUID, is still known by both")
            // Choosing another display does.
            bench.k.keepDock(onDisplay: laptop.uuid)
            expect(bench.preferences.anchorUUID == laptop.uuid && bench.preferences.anchorAliases.isEmpty
                && bench.preferences.anchorName == "laptop",
                   "another display chosen in its place takes nothing over from it")
            bench.mac.displays = [moved]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == nil, "so the monitor that was chosen before is no longer the chosen display")
        }
        do {
            // Taken for the chosen monitor, and then seen standing beside it.
            let bench = unplugged()
            let twin = monitor(3, "port-B", dell)
            bench.mac.displays = [laptop, twin]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == twin && bench.preferences.anchorAliases == ["port-B"],
                   "a monitor like the chosen one that turns up while it is away is taken for it")
            bench.mac.displays = [laptop, monitor(3, "port-B", dell, x: 4072), external]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == external, "with both connected, the one it was chosen by is it")
            bench.mac.displays = [laptop, twin]
            bench.mac.dockDisplay = laptop
            bench.k.refresh()
            expect(bench.k.chosenDisplay == nil && bench.k.disconnectedName == "Dell",
                   "having stood beside the chosen monitor, the other is another monitor, and is taken for it no longer")
            let settings = SettingsContent(keeper: bench.k, preferences: bench.preferences, layouts: bench.layouts,
                                           updates: UpdateChecker(feed: nil, current: nil, preferences: bench.preferences,
                                                                  fetch: { _, _ in }, now: { bench.clock }),
                                           runningApps: [], launchAtLogin: false,
                                           about: AboutContent(version: "2.0", build: "3", copyright: nil))
            expect(settings.chosenUUID == nil && settings.disconnectedName == "Dell" && settings.dockIndex == 2,
                   "the Settings window shows the chosen one as disconnected, and not the one like it as chosen")
            // Nor does it stand in the chosen monitor's way on a third port.
            let third = monitor(4, "port-C", dell, x: 4072)
            bench.mac.displays = [laptop, twin, third]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == third && bench.preferences.anchorAliases == ["port-C"],
                   "beside it, a monitor never seen with the chosen one is taken for that, and the other dropped from its names: \(bench.preferences.anchorAliases)")
        }
        do {
            // Taken for it on two other ports, one after the other, which
            // then turn up at once: two monitors, and only one can be it.
            let bench = unplugged()
            let onB = monitor(3, "port-B", dell), onC = monitor(4, "port-C", dell, x: 4072)
            bench.mac.displays = [laptop, onB]
            bench.k.refresh()
            bench.mac.displays = [laptop]
            bench.k.refresh()
            bench.mac.displays = [laptop, onC]
            bench.k.refresh()
            expect(bench.preferences.anchorAliases == ["port-B", "port-C"] && bench.k.chosenDisplay == onC, "the chosen monitor is known on two other ports")
            for displays in [[laptop, onC, onB], [laptop, onB, onC]] {
                bench.mac.displays = displays
                bench.k.refresh()
                expect(bench.k.chosenDisplay == onB, "with both of those connected, it is the one it was taken for first, however they are listed")
            }
            bench.mac.displays = [laptop, onC]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == nil && bench.k.disconnectedName == "Dell", "the other, having stood beside that one, is not it again")
            bench.mac.displays = [laptop, onB]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == onB, "while the first still is")
        }
        do {
            // A chosen display that says nothing about itself, for once or
            // to begin with.
            let silent = monitor(2, "port-A", .unknown)
            let bench = KeeperBench([laptop, external], dockOn: external)
            bench.k.start()
            bench.mac.displays = [laptop, silent]
            bench.k.refresh()
            expect(bench.preferences.anchorIdentity == dell, "a chosen display that says nothing for once is still known by what it said before")
            bench.mac.displays = [laptop]
            bench.mac.dockDisplay = laptop
            bench.k.refresh()
            let moved = monitor(3, "port-B", dell)
            bench.mac.displays = [laptop, moved]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == moved, "and so is known again on another port")

            let late = KeeperBench([laptop, silent], dockOn: silent)
            late.k.start()
            expect(late.preferences.anchorUUID == "port-A" && late.preferences.anchorIdentity == .unknown, "one that says nothing as it is chosen is known by nothing")
            late.mac.displays = [laptop, external]
            late.k.refresh()
            expect(late.preferences.anchorIdentity == dell, "until it says who made it, which is taken up then")
        }
        do {
            // Its twin, which stood beside it, is another monitor.
            let twin = monitor(3, "port-B", dell, x: 4072)
            let bench = KeeperBench([laptop, external, twin], dockOn: external)
            bench.k.start()
            bench.mac.displays = [laptop, twin]
            bench.mac.dockDisplay = laptop
            bench.k.refresh()
            expect(bench.preferences.anchorAliases.isEmpty && bench.k.chosenDisplay == nil && bench.k.disconnectedName == "Dell",
                   "a monitor that was connected along with the chosen one is not taken for it, however alike")
            // Nor is it once Doc Lock has quit and started again.
            bench.mac.displays = [laptop]
            bench.k.refresh()
            bench.mac.displays = [laptop, twin]
            bench.k.refresh()
            expect(bench.preferences.anchorAliases.isEmpty && bench.k.chosenDisplay == nil, "nor when it is plugged in again later")
        }
        do {
            // A monitor that was on its other port before it was chosen.
            // First the laptop is the chosen display, and the monitor only
            // one that has been seen.
            let onB = monitor(3, "port-B", dell)
            let bench = KeeperBench([laptop, onB], dockOn: laptop)
            bench.k.start()
            expect(bench.preferences.anchorUUID == laptop.uuid, "to begin with the Dock is kept where it is, on the laptop")
            // Then it is on port A, and chosen there.
            bench.mac.displays = [laptop, external]
            bench.k.refresh()
            bench.k.keepDock(onDisplay: "port-A")
            expect(bench.preferences.anchorUUID == "port-A" && bench.preferences.anchorAliases.isEmpty, "the monitor is chosen on one port")
            // Back on port B, under a UUID seen before.
            bench.mac.displays = [laptop, onB]
            bench.mac.dockDisplay = laptop
            bench.k.refresh()
            expect(bench.k.chosenDisplay == onB && bench.k.disconnectedName == nil && bench.preferences.anchorAliases == ["port-B"],
                   "on its other port it is known for the chosen display, though that UUID was seen before it was chosen")
            // Chosen again there by hand, it is still known on the first port.
            bench.k.keepDock(onDisplay: laptop.uuid)
            bench.k.keepDock(onDisplay: "port-B")
            expect(bench.preferences.anchorUUID == "port-B" && bench.preferences.anchorAliases.isEmpty, "chosen afresh on the second port")
            bench.mac.displays = [laptop, external]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == external && bench.preferences.anchorAliases == ["port-A"],
                   "it is known on the first as well, and so on at every change of port")
            bench.mac.displays = [laptop, onB]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == onB, "whichever it is on")
        }
        do {
            // What says it is the chosen display's kind, with nothing chosen.
            let bench = KeeperBench([laptop], dockOn: nil)
            bench.preferences.anchorIdentity = dell
            bench.mac.displays = [laptop, external]
            bench.k.start()
            expect(bench.preferences.anchorUUID == nil && bench.preferences.anchorAliases.isEmpty && bench.k.chosenDisplay == nil,
                   "a kind of monitor kept with no display chosen makes no display the chosen one")
        }
        do {
            // One of the UUIDs it goes by was beside the newcomer once.
            let bench = unplugged()
            let moved = monitor(3, "port-B", dell)
            bench.mac.displays = [laptop, moved]
            bench.k.refresh()
            expect(bench.preferences.anchorAliases == ["port-B"], "the chosen monitor is known on a second port")
            // A third that stands beside it there is not it.
            let third = monitor(4, "port-C", dell, x: 4072)
            bench.mac.displays = [laptop, moved, third]
            bench.k.refresh()
            bench.mac.displays = [laptop, third]
            bench.k.refresh()
            expect(bench.preferences.anchorAliases == ["port-B"] && bench.k.chosenDisplay == nil,
                   "a monitor that stood beside the chosen one under any of its UUIDs is another monitor")
        }
        do {
            // Two at once that say the same: no telling which it is.
            let bench = unplugged()
            bench.mac.displays = [laptop, monitor(3, "port-B", dell), monitor(4, "port-C", dell, x: 4072)]
            bench.k.refresh()
            expect(bench.preferences.anchorAliases.isEmpty && bench.k.chosenDisplay == nil, "of two new monitors alike, neither is taken")
        }
        do {
            let bench = unplugged()
            bench.mac.displays = [laptop, monitor(3, "port-B", DisplayIdentity(vendor: 0x10AC, model: 0xA0C4, serial: 99))]
            bench.k.refresh()
            expect(bench.preferences.anchorAliases.isEmpty && bench.k.chosenDisplay == nil,
                   "a new monitor with another serial number is not the chosen one")
        }
        do {
            // A monitor that does not say who made it cannot be known again.
            let bench = unplugged(.unknown)
            expect(bench.preferences.anchorIdentity == .unknown, "what little it says is still kept")
            bench.mac.displays = [laptop, monitor(3, "port-B", .unknown)]
            bench.k.refresh()
            expect(bench.preferences.anchorAliases.isEmpty && bench.k.chosenDisplay == nil,
                   "a monitor that says nothing about itself is never taken for another")
        }
        do {
            // While the chosen monitor is connected, nothing takes its place.
            let bench = KeeperBench([laptop, external], dockOn: external)
            bench.k.start()
            bench.mac.displays = [laptop, external, monitor(3, "port-B", dell, x: 4072)]
            bench.k.refresh()
            expect(bench.preferences.anchorAliases.isEmpty && bench.k.chosenDisplay == external,
                   "with the chosen monitor connected, its twin is only its twin")
        }
        do {
            // The same kind of monitor in two places, saying the same.
            let bench = unplugged()
            let office = monitor(5, "office", dell)
            bench.mac.displays = [laptop, office]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == office, "at the office the monitor there is taken for the chosen one")
            bench.mac.displays = [laptop, external]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == external && bench.preferences.anchorUUID == "port-A",
                   "and at home the one that was chosen still is")
            bench.mac.displays = [laptop, office]
            bench.k.refresh()
            expect(bench.k.chosenDisplay == office, "each in its place, time after time")
            // A third and a fourth place.
            for (number, place) in ["client", "library"].enumerated() {
                bench.mac.displays = [laptop]
                bench.k.refresh()
                bench.mac.displays = [laptop, monitor(UInt32(6 + number), place, dell)]
                bench.k.refresh()
            }
            expect(bench.preferences.anchorAliases == ["office", "client", "library"], "however many there come to be: \(bench.preferences.anchorAliases)")
        }

        // What is kept about it between launches.
        let defaults = scratchDefaults()
        let preferences = Preferences(defaults: defaults)
        expect(preferences.anchorIdentity == nil, "nothing is known about the chosen display to begin with")
        preferences.anchorIdentity = dell
        expect(Preferences(defaults: defaults).anchorIdentity == dell, "what it says about itself is kept")
        preferences.anchorIdentity = nil
        expect(Preferences(defaults: defaults).anchorIdentity == nil, "and can be forgotten")
        defaults.set(Data("not what was saved".utf8), forKey: "anchorDisplayIdentity")
        expect(preferences.anchorIdentity == nil, "something else saved in its place is not read as an identity")
        defaults.set("a string", forKey: "anchorDisplayIdentity")
        expect(preferences.anchorIdentity == nil, "whatever kind of thing it is")
        // No more of it is read than Doc Lock ever saves.
        expect(Preferences.longestIdentity == 256, "how many bytes of it are read at most")
        let most = DisplayIdentity(vendor: .max, model: .max, serial: .max)
        preferences.anchorIdentity = most
        let written = defaults.data(forKey: "anchorDisplayIdentity") ?? Data()
        expect(preferences.anchorIdentity == most && written.count < 100, "at its longest it is far shorter: \(written.count)")
        let padded = written + Data(repeating: 0x20, count: 256 - written.count)
        defaults.set(padded, forKey: "anchorDisplayIdentity")
        expect(preferences.anchorIdentity == most, "just that many bytes are read")
        defaults.set(padded + Data([0x20]), forKey: "anchorDisplayIdentity")
        expect(preferences.anchorIdentity == nil, "a byte more is not")
        preferences.anchorIdentity = nil

        // Nor of its UUID and its name.
        expect(Preferences.longestUUID == 64 && Preferences.longestName == 100, "how long a display's UUID and name may be")
        let longest = String(repeating: "u", count: 64)
        expect(preferences.anchorUUID == nil && preferences.anchorName == nil, "to begin with no display is chosen")
        preferences.anchorUUID = longest
        expect(Preferences(defaults: defaults).anchorUUID == longest, "a UUID as long as one may be is kept")
        defaults.set(longest + "u", forKey: "anchorDisplayUUID")
        expect(preferences.anchorUUID == nil, "a longer one is not a display's, and is not read")
        preferences.anchorUUID = nil
        expect(defaults.object(forKey: "anchorDisplayUUID") == nil, "and it can be forgotten")
        let name = String(repeating: "n", count: 100)
        preferences.anchorName = name
        expect(Preferences(defaults: defaults).anchorName == name, "a name as long as is kept is kept whole")
        preferences.anchorName = name + "n"
        expect(defaults.string(forKey: "anchorDisplayName") == name, "a longer one is cut as it is written")
        defaults.set(name + "n", forKey: "anchorDisplayName")
        expect(preferences.anchorName == nil, "and one written longer by something else is not read")
        preferences.anchorName = nil
        expect(defaults.object(forKey: "anchorDisplayName") == nil, "and it can be forgotten too")

        expect(Preferences.mostAliases == 8, "how many other UUIDs are kept for it")
        expect(preferences.anchorAliases.isEmpty, "to begin with it is known by one UUID only")
        preferences.anchorAliases = ["port-B", "port-C"]
        expect(Preferences(defaults: defaults).anchorAliases == ["port-B", "port-C"], "the others it turns up under are kept, in order")
        preferences.anchorAliases.append("port-D")
        expect(Preferences(defaults: defaults).anchorAliases == ["port-B", "port-C", "port-D"], "with each new one after the rest")
        let many = (1...10).map { "port-\($0)" }
        preferences.anchorAliases = many
        expect(defaults.array(forKey: "anchorDisplayAliases") as? [String] == Array(many.suffix(8)), "only the newest eight are written")
        let long = String(repeating: "u", count: 64)
        defaults.set(["port-B", "", 7, "port-B", long, long + "u", "port-C"], forKey: "anchorDisplayAliases")
        expect(preferences.anchorAliases == ["port-B", long, "port-C"],
               "what is not a UUID, is listed twice or is too long to be one is left out as they are read: \(preferences.anchorAliases)")
        defaults.set(many + ["port-11"], forKey: "anchorDisplayAliases")
        expect(preferences.anchorAliases == Array((many + ["port-11"]).suffix(8)), "and only the newest eight are read")
        // Only the end of a list is gone through, however long it is.
        defaults.set(["port-A", "port-B", "", 7, "port-B", long, long + "u", "port-C", "port-D"], forKey: "anchorDisplayAliases")
        expect(preferences.anchorAliases == ["port-B", long, "port-C", "port-D"],
               "what comes before the last eight is not looked at, whatever the eight turn out to be: \(preferences.anchorAliases)")
        defaults.set((1...8).map { "port-\($0)" }, forKey: "anchorDisplayAliases")
        expect(preferences.anchorAliases == (1...8).map { "port-\($0)" }, "a list of just eight is read whole")
        defaults.set([String](), forKey: "anchorDisplayAliases")
        expect(preferences.anchorAliases.isEmpty, "and one of none is none")
        let half = String(repeating: "🔒", count: 32)
        expect(Preferences.sound(aliases: [half, half + "u"]) == [half], "a UUID is measured as other text is")
        defaults.set("port-B", forKey: "anchorDisplayAliases")
        expect(preferences.anchorAliases.isEmpty, "something else saved in their place is no list")
        preferences.anchorAliases = []
        expect(Preferences(defaults: defaults).anchorAliases.isEmpty, "and they can be forgotten")
    }
}
