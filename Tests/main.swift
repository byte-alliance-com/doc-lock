// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Standalone tests for the parts of Doc Lock that do not need real displays:
// matching the Dock to a display, the guard strips and their corners, the
// retry count, and the snap zones and their editing. Run with ./build.sh test

import CoreGraphics
import Foundation

// Each line is written out as it is printed, so that what failed before a
// crash is not lost with it.
setvbuf(stdout, nil, _IOLBF, 0)

var checks = 0
var failures = 0

func expect(_ condition: Bool, _ message: @autoclosure () -> String) {
    checks += 1
    if !condition {
        failures += 1
        print("FAIL: \(message())")
    }
}

/// Preferences kept in memory and nowhere else, so that nothing is left among
/// the person's own preferences, and no check depends on the part of macOS
/// that keeps preferences in files.
///
/// They were suites of `UserDefaults`, each kept in a file among the
/// temporary files. A suite kept at a path loses a removal now and then: the
/// value taken away is still there afterwards, and stays there. It was seen
/// about once in ten thousand times, which made a check fail for no reason
/// once in some thousands of runs. A suite known by a name, as the app's own
/// preferences are, was not seen to do it.
///
/// What is kept is a copy of what is set, made as a property list is written
/// and read, which is what a real store gives back. A question asked by type,
/// such as `bool(forKey:)`, is answered by a real store: Foundation turns one
/// kind of value into another differently for a `UserDefaults` of one's own
/// making, to which "12" is true, than for a real one, to which it is not.
/// The value is registered with the real store, which keeps it in memory and
/// writes nothing, and the question is put to that.
final class ScratchDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    private var registered: [String: Any] = [:]

    /// The real store that answers by type, and the one key it is asked
    /// about. Nothing is ever set in it, so it has no file.
    private static let real = UserDefaults(suiteName: "DocLockTests-\(UUID().uuidString)")!
    private static let slot = "DocLockTestsValue"

    init() {
        // The preferences this would otherwise have are never read or
        // written: everything that reads or writes is replaced below.
        super.init(suiteName: nil)!
    }

    /// As a real store keeps it. What is no property list stops the tests,
    /// as it would stop the app.
    private static func kept(_ value: Any) -> Any {
        guard PropertyListSerialization.propertyList(value, isValidFor: .binary),
              let data = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0),
              let copy = try? PropertyListSerialization.propertyList(from: data, format: nil)
        else { fatalError("Preferences cannot hold \(value), which is no property list") }
        return copy
    }

    /// What a real store says of the value kept for `key`, or nil if there
    /// is none.
    private func answer<Answer>(_ key: String, _ question: (UserDefaults) -> Answer) -> Answer? {
        guard let value = object(forKey: key) else { return nil }
        Self.real.register(defaults: [Self.slot: value])
        return question(Self.real)
    }

    override func object(forKey defaultName: String) -> Any? { values[defaultName] ?? registered[defaultName] }
    override func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value.map(Self.kept) }
    override func removeObject(forKey defaultName: String) { values[defaultName] = nil }
    override func set(_ value: Int, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    override func set(_ value: Float, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    override func set(_ value: Double, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    override func set(_ value: Bool, forKey defaultName: String) { set(value as Any?, forKey: defaultName) }
    override func set(_ url: URL?, forKey defaultName: String) {
        // This is what Swift takes `set(nil, forKey:)` to mean, and nothing
        // takes a value away. An address itself a real store keeps in a way
        // of its own, and Doc Lock keeps none.
        guard url == nil else { fatalError("These preferences have not been taught to keep an address") }
        removeObject(forKey: defaultName)
    }
    override func register(defaults registrationDictionary: [String: Any]) {
        registered.merge(registrationDictionary.mapValues(Self.kept)) { $1 }
    }

    override func string(forKey defaultName: String) -> String? { answer(defaultName) { $0.string(forKey: Self.slot) } ?? nil }
    override func array(forKey defaultName: String) -> [Any]? { answer(defaultName) { $0.array(forKey: Self.slot) } ?? nil }
    override func dictionary(forKey defaultName: String) -> [String: Any]? {
        answer(defaultName) { $0.dictionary(forKey: Self.slot) } ?? nil
    }
    override func data(forKey defaultName: String) -> Data? { answer(defaultName) { $0.data(forKey: Self.slot) } ?? nil }
    override func stringArray(forKey defaultName: String) -> [String]? {
        answer(defaultName) { $0.stringArray(forKey: Self.slot) } ?? nil
    }
    override func url(forKey defaultName: String) -> URL? { answer(defaultName) { $0.url(forKey: Self.slot) } ?? nil }
    override func integer(forKey defaultName: String) -> Int { answer(defaultName) { $0.integer(forKey: Self.slot) } ?? 0 }
    override func float(forKey defaultName: String) -> Float { answer(defaultName) { $0.float(forKey: Self.slot) } ?? 0 }
    override func double(forKey defaultName: String) -> Double { answer(defaultName) { $0.double(forKey: Self.slot) } ?? 0 }
    override func bool(forKey defaultName: String) -> Bool { answer(defaultName) { $0.bool(forKey: Self.slot) } ?? false }
    override func dictionaryRepresentation() -> [String: Any] { registered.merging(values) { $1 } }
    override func synchronize() -> Bool { true }
}

/// Preferences with nothing in them, thrown away when the tests are over.
func scratchDefaults() -> UserDefaults {
    ScratchDefaults()
}

/// Everything else leans on the preferences above, so they are held to what
/// a real store does.
func runScratchDefaultsTests() {
    let defaults = scratchDefaults()
    expect(defaults.object(forKey: "word") == nil && defaults.string(forKey: "word") == nil && !defaults.bool(forKey: "word")
           && defaults.integer(forKey: "word") == 0 && defaults.double(forKey: "word") == 0,
           "preferences with nothing in them say nothing, whatever kind of thing is asked for")
    let date = Date(timeIntervalSinceReferenceDate: 800_000_000)
    defaults.set("weekly", forKey: "word")
    defaults.set(true, forKey: "switch")
    defaults.set(3, forKey: "count")
    defaults.set(7.5, forKey: "amount")
    defaults.set(date, forKey: "when")
    defaults.set(["a": ["b": [1, 2]]], forKey: "table")
    expect(defaults.string(forKey: "word") == "weekly" && defaults.bool(forKey: "switch") && defaults.integer(forKey: "count") == 3
           && defaults.double(forKey: "amount") == 7.5 && defaults.object(forKey: "when") as? Date == date,
           "what is set is read back, as the kind of thing it was")
    expect((defaults.dictionary(forKey: "table")?["a"] as? [String: [Int]]) == ["b": [1, 2]] && defaults.array(forKey: "table") == nil,
           "a table within a table as well, which is no list")
    expect(defaults.object(forKey: "switch") is Bool && !(defaults.object(forKey: "count") is Bool) && defaults.object(forKey: "count") is Int,
           "and a switch stays a switch, where a number stays a number")

    // The answers by type are a real store's, which is stricter than a
    // store of one's own making would be left to be.
    let read: [(String, Bool, Int)] = [
        ("1", true, 1), ("YES", true, 0), ("true", true, 0), ("0", false, 0), ("NO", false, 0),
        ("12", false, 12), ("2.5", false, 0), ("007", false, 7), ("junk", false, 0), ("", false, 0),
    ]
    for (word, asSwitch, asNumber) in read {
        defaults.set(word, forKey: "odd")
        expect(defaults.bool(forKey: "odd") == asSwitch && defaults.integer(forKey: "odd") == asNumber,
               "\"\(word)\" is read as a real store reads it: \(defaults.bool(forKey: "odd")), \(defaults.integer(forKey: "odd"))")
    }
    defaults.set(2, forKey: "odd")
    expect(defaults.bool(forKey: "odd") && defaults.string(forKey: "odd") == "2" && defaults.data(forKey: "odd") == nil,
           "a number is a switch that is on, and words, and is not data")

    // Taken away is gone, at once and for good.
    defaults.set(nil, forKey: "word")
    defaults.removeObject(forKey: "when")
    expect(defaults.object(forKey: "word") == nil && defaults.object(forKey: "when") == nil && defaults.integer(forKey: "count") == 3,
           "what is taken away is gone, and nothing else with it")
    defaults.register(defaults: ["word": "daily", "count": 9])
    expect(defaults.string(forKey: "word") == "daily" && defaults.integer(forKey: "count") == 3,
           "what is registered is read where nothing is set, and only there")
    defaults.removeObject(forKey: "count")
    expect(defaults.integer(forKey: "count") == 9, "and again once what was set is taken away")

    let other = scratchDefaults()
    expect(other.object(forKey: "switch") == nil && other.string(forKey: "word") == nil && !other.bool(forKey: "odd"),
           "and each lot of preferences is its own, with nothing of another's in it")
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

// Most of what follows is about a Dock at the bottom of the screen, which is
// where it usually is. Docks at the sides have Tests/EdgeTests.swift.
extension DockPlacement {
    static func display(holding frame: CGRect, among displays: [Display]) -> Display? {
        display(holding: frame, among: displays, at: .bottom)
    }
}

extension GuardZone {
    static func zones(for displays: [Display], exempt: Set<CGDirectDisplayID>) -> [GuardZone] {
        zones(for: displays, exempt: exempt, along: .bottom)
    }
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

// A frame as near to two displays is taken to be on the one it is nearer
// the middle of, since a Dock is centred on its display.
do {
    let wide = display(1, "wide", x: 0, y: 0, w: 2560, h: 1440)
    let narrow = display(2, "narrow", x: 2560, y: 360, w: 1920, h: 1080)
    // Astride the join of two displays whose bottom edges are level.
    let astride = CGRect(x: 2560 - 152, y: 1440 - 62, width: 304, height: 52)
    for displays in [[wide, narrow], [narrow, wide]] {
        expect(DockPlacement.display(holding: astride, among: displays)?.name == "narrow",
               "a frame astride two displays should go to the one whose middle is nearer")
    }
    // The same to the left of the main display, where x is below nought.
    let wideLeft = display(3, "wide", x: -2560, y: 0, w: 2560, h: 1440)
    let narrowLeft = display(4, "narrow", x: -4480, y: 360, w: 1920, h: 1080)
    for displays in [[wideLeft, narrowLeft], [narrowLeft, wideLeft]] {
        expect(DockPlacement.display(holding: astride.offsetBy(dx: -5120, dy: 0), among: displays)?.name == "narrow",
               "and so should one astride two displays to the left of the main display")
    }
    // With nothing at all to choose between two displays, the one listed
    // first has it. Nothing depends on which, only on its being settled.
    let left = sideBySide["left"], right = sideBySide["right"]
    let level = CGRect(x: 1920 - 152, y: 1080 - 62, width: 304, height: 52)
    for displays in [[left, right], [right, left]] {
        expect(DockPlacement.display(holding: level, among: displays) == displays[0],
               "a bottom Dock exactly astride two displays that are alike goes to the first")
    }
}

// MARK: - Guard strips

func segments(_ layout: Layout, _ name: String) -> [[CGFloat]] {
    GuardZone.exposedSegments(of: layout[name], among: layout.displays, along: .bottom).map { [$0.start, $0.end] }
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

// A display further down that does not reach up to the edge is not below it.
do {
    let stepped = Layout(name: "stepped", displays: [
        display(1, "top", x: 0, y: 0, w: 1000, h: 500),
        display(2, "tall", x: 1000, y: 0, w: 1000, h: 1500),
        display(3, "low", x: 0, y: 1000, w: 1000, h: 500),
    ])
    expect(segments(stepped, "top") == [[0, 1000]], "a display that does not touch the edge leaves it free: \(segments(stepped, "top"))")
    expect(segments(stepped, "tall") == [[1000, 2000]] && segments(stepped, "low") == [[0, 1000]],
           "and the others have theirs: \(segments(stepped, "tall")) \(segments(stepped, "low"))")
}
// A free stretch has to be a point long to be worth anything.
do {
    func free(belowFrom x: CGFloat) -> [[CGFloat]] {
        segments(Layout(name: "nearly covered", displays: [
            display(1, "upper", x: 0, y: 0, w: 1000, h: 500),
            Display(id: 2, uuid: "uuid-2", name: "lower", bounds: CGRect(x: x, y: 500, width: 1000 - x, height: 500), isMain: false),
        ]), "upper")
    }
    expect(free(belowFrom: 1) == [[0, 1]], "a single point of free edge counts: \(free(belowFrom: 1))")
    expect(free(belowFrom: 0.5).isEmpty, "half a point does not: \(free(belowFrom: 0.5))")
}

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

    // How far across the join is far enough. The corner is where the edges
    // meet, at (1920, 1080), and the pointer is clear of it once it is more
    // than the strip's own thickness away, to the side or upwards.
    let reach = StripFilter.cornerReach
    for clear in [CGPoint(x: 1920 + reach, y: row - 3), CGPoint(x: 1925, y: 1080 - reach)] {
        let near = delivered([CGPoint(x: 1919, y: row), clear, CGPoint(x: 1919, y: row)], zones: strip)
        expect(near.count == 2, "\(reach) points from the corner is not clear of it: \(near)")
    }
    for clear in [CGPoint(x: 1920.5 + reach, y: row - 3), CGPoint(x: 1925, y: 1079.5 - reach)] {
        let far = delivered([CGPoint(x: 1919, y: row), clear, CGPoint(x: 1919, y: row)], zones: strip)
        expect(far.count == 3, "any further is, and the corner can be used again: \(far)")
    }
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

// Strips at different heights: a drag against one is lifted off that one.
do {
    // The laptop's edge is at y = 982, that of the display beside it at 1080.
    let strips = zones(threeInAnL, dockOn: "above")
    expect(strips.map(\.line) == [982, 1080], "a strip along each of the two lower edges: \(strips.map(\.line))")
    expect(dragged([CGPoint(x: 2000, y: 1079)], zones: strips) == [CGPoint(x: 2000, y: 1080 - GuardZone.dragReach - 1)],
           "a drag against the lower edge should be lifted just above that edge")
    expect(dragged([CGPoint(x: 700, y: 981)], zones: strips) == [CGPoint(x: 700, y: 982 - GuardZone.dragReach - 1)],
           "and one against the higher edge just above that one")
    expect(strips[0].offEdge(CGPoint(x: 2000, y: 981)) == nil && strips[0].offEdge(CGPoint(x: 2000, y: 1079)) == nil,
           "a point beside a strip, or below it, is not against its edge")
    expect(strips[0].offEdge(CGPoint(x: 700, y: 979)) == nil && strips[0].offEdge(CGPoint(x: 700, y: 980)) != nil,
           "nor is one in the strip more than \(GuardZone.dragReach) points above the edge")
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
    expect(retry.generation == old + 1, "each start has a number one higher than the last")

    // A push the person asks for is made even after Doc Lock has stopped
    // trying on its own, so the failures can go on mounting.
    var stubborn = RetryPolicy()
    expect(RetryPolicy.limit == 3 && RetryPolicy.firstHold == 0.3, "three tries, the first of three tenths of a second")
    var held: [TimeInterval] = []
    for _ in 0..<6 {
        held.append(stubborn.hold)
        stubborn.recordFailure(from: stubborn.generation)
    }
    expect(held == [0.3, 0.6, 1.2, 1.2, 1.2, 1.2], "the push gets no longer than the last of the three: \(held)")
    expect(stubborn.failures == 6 && stubborn.hasGivenUp, "however many fail")
}

// MARK: - Snap zones

do {
    // A usable area that does not start at zero and does not divide evenly.
    let usable = CGRect(x: -1920, y: 25, width: 1921, height: 1001)
    for layout in ZoneLayout.presets {
        let zones = layout.zones(in: usable)
        if layout == .none {
            expect(zones.isEmpty, "the None layout should have no zones")
            continue
        }
        let area = zones.reduce(0) { $0 + $1.width * $1.height }
        expect(area == usable.width * usable.height, "\(layout.name) zones should cover the usable area exactly")
        for (i, a) in zones.enumerated() {
            expect(usable.contains(a), "\(layout.name) zone \(i) spills out of the usable area")
            expect(a.minX == a.minX.rounded() && a.minY == a.minY.rounded(), "\(layout.name) zone \(i) is not on whole points")
            for b in zones[(i + 1)...] {
                expect(a.intersection(b).isNull || a.intersection(b).isEmpty, "\(layout.name) zones overlap")
            }
        }
    }
    let main = ZoneLayout.mainAndSide.zones(in: CGRect(x: 0, y: 0, width: 3000, height: 1000))
    expect(main.map(\.width) == [2000, 1000], "two-thirds and one-third should be 2000 and 1000 wide, got \(main.map(\.width))")
    let wide = ZoneLayout.wideCenter.zones(in: CGRect(x: 0, y: 0, width: 4000, height: 1000))
    expect(wide.map(\.width) == [1000, 2000, 1000], "wide center should be 1000, 2000, 1000, got \(wide.map(\.width))")
    let grid = ZoneLayout.quarters.zones(in: CGRect(x: 0, y: 0, width: 100, height: 100))
    expect(grid.first == CGRect(x: 0, y: 0, width: 50, height: 50), "the grid should start at the top left")
    expect(Set(ZoneLayout.presets.map(\.id)).count == ZoneLayout.presets.count, "preset ids should be unique")
    // The ids saved for displays before layouts could be made.
    for id in ["none", "halves", "thirds", "wideCenter", "mainAndSide", "grid", "rows"] {
        expect(ZoneLayout.presets.contains { $0.id == id }, "the preset saved as \(id) has gone")
    }

    // A usable area that starts between points: its own edges are kept as
    // they are, so the zones fill it exactly, and the lines between zones
    // fall on whole points.
    let between = CGRect(x: 0.5, y: 25.5, width: 1000, height: 775)
    expect(ZoneLayout.quarters.zones(in: between) == [
        CGRect(x: 0.5, y: 25.5, width: 500.5, height: 387.5), CGRect(x: 501, y: 25.5, width: 499.5, height: 387.5),
        CGRect(x: 0.5, y: 413, width: 500.5, height: 387.5), CGRect(x: 501, y: 413, width: 499.5, height: 387.5),
    ], "only the lines between zones are put on whole points: \(ZoneLayout.quarters.zones(in: between))")
    // An edge a hair from the side of the layout is the side.
    let nearly = ZoneLayout(id: "nearly", name: "Nearly", zones: [CGRect(x: 1e-7, y: 1e-7, width: 1 - 2e-7, height: 1 - 2e-7)])
    expect(nearly.zones(in: between) == [between], "a zone that all but fills the layout fills the usable area: \(nearly.zones(in: between))")
    // The far sides between points as well: they too are kept as they are.
    let ragged = CGRect(x: 10.5, y: 20.25, width: 1000, height: 700.5)
    expect(ZoneLayout.quarters.zones(in: ragged) == [
        CGRect(x: 10.5, y: 20.25, width: 500.5, height: 350.75), CGRect(x: 511, y: 20.25, width: 499.5, height: 350.75),
        CGRect(x: 10.5, y: 371, width: 500.5, height: 349.75), CGRect(x: 511, y: 371, width: 499.5, height: 349.75),
    ], "the far sides of the usable area are not rounded either: \(ZoneLayout.quarters.zones(in: ragged))")
    expect(nearly.zones(in: ragged) == [ragged], "nor for a zone a hair from them: \(nearly.zones(in: ragged))")
    // Exactly a hair from the side still counts as the side; beyond it does not.
    let whisker = ZoneEditing.epsilon
    let low = ZoneLayout(id: "low", name: "Low", zones: [CGRect(x: whisker, y: whisker, width: 0.5, height: 0.5)])
    expect(low.zones(in: ragged) == [CGRect(x: 10.5, y: 20.25, width: 500.5, height: 350.75)],
           "a zone exactly a hair from the near sides starts at them: \(low.zones(in: ragged))")
    // Half and a bit added to a half comes to exactly a hair short of one.
    let high = ZoneLayout(id: "high", name: "High", zones: [CGRect(x: 0.5, y: 0.5, width: (1 - whisker) - 0.5, height: (1 - whisker) - 0.5)])
    expect(high.zones[0].maxX == 1 - whisker && high.zones[0].maxY == 1 - whisker, "the zone ends exactly a hair short")
    expect(high.zones(in: ragged) == [CGRect(x: 511, y: 371, width: 499.5, height: 349.75)],
           "a zone exactly a hair from the far sides ends at them: \(high.zones(in: ragged))")
    let wellIn = ZoneLayout(id: "well", name: "Well", zones: [CGRect(x: 0.0013, y: 0.002, width: 0.9974, height: 0.996)])
    expect(wellIn.zones(in: ragged) == [CGRect(x: 12, y: 22, width: 997, height: 697)],
           "one further in than that is put on whole points: \(wellIn.zones(in: ragged))")

    // An edge two zones share, which the sums it was arrived at by left a
    // hair apart. Each rounded on its own would land on a different point.
    let hair: CGFloat = 1e-9
    let split = CGRect(x: 0, y: 0, width: 775, height: 775)
    expect((775 * (0.4999995 - hair)).rounded() == 387 && (775 * 0.5).rounded() == 388, "the two would be put a point apart")
    for edges in [(0.4999995 - hair, 0.4999995 + hair), (0.4999995 + hair, 0.4999995 - hair), (0.5 - hair, 0.5), (0.5, 0.5 - hair)]
        as [(CGFloat, CGFloat)] {
        let across = ZoneLayout(id: "a", name: "A", zones: [CGRect(x: 0, y: 0, width: edges.0, height: 1),
                                                         CGRect(x: edges.1, y: 0, width: 1 - edges.1, height: 1)])
        let placed = across.zones(in: split)
        expect(placed[0].maxX == placed[1].minX && placed[0].minX == 0 && placed[1].maxX == 775,
               "zones side by side should meet on one line: \(placed)")
        let down = ZoneLayout(id: "d", name: "D", zones: [CGRect(x: 0, y: edges.1, width: 1, height: 1 - edges.1),
                                                       CGRect(x: 0, y: 0, width: 1, height: edges.0)])
        let stacked = down.zones(in: split)
        expect(stacked[1].maxY == stacked[0].minY && stacked[1].minY == 0 && stacked[0].maxY == 775,
               "and so should zones one above the other, in whatever order they are listed: \(stacked)")
    }
    // Edges further apart than that are two edges.
    let apart = ZoneLayout(id: "g", name: "G", zones: [CGRect(x: 0, y: 0, width: 0.499, height: 1), CGRect(x: 0.501, y: 0, width: 0.499, height: 1)])
    expect(apart.zones(in: CGRect(x: 0, y: 0, width: 1000, height: 100)).map(\.minX) == [0, 501]
        && apart.zones(in: CGRect(x: 0, y: 0, width: 1000, height: 100)).map(\.maxX) == [499, 1000], "a gap between zones is kept")

    expect(ZoneLayout.suggested(for: CGRect(x: 0, y: 0, width: 1920, height: 1080)) == .halves, "a wide display should get halves")
    expect(ZoneLayout.suggested(for: CGRect(x: 0, y: 0, width: 3440, height: 1440)) == .thirds, "an ultrawide should get thirds")
    expect(ZoneLayout.suggested(for: CGRect(x: 0, y: 0, width: 1080, height: 1920)) == .rows, "a display on its side should get rows")
    expect(ZoneLayout.suggested(for: CGRect(x: 0, y: 0, width: 1000, height: 1000)) == .halves, "a square display is not on its side")
    expect(ZoneLayout.suggested(for: CGRect(x: 0, y: 0, width: 1000, height: 1001)) == .rows, "one a point taller than wide is")
    expect(ZoneLayout.suggested(for: CGRect(x: 0, y: 0, width: 2000, height: 1000)) == .thirds, "twice as wide as tall is an ultrawide")
    expect(ZoneLayout.suggested(for: CGRect(x: 0, y: 0, width: 1999, height: 1000)) == .halves, "a point less is not")
}

do {
    func screen(_ uuid: String, _ bounds: CGRect, _ layout: ZoneLayout) -> SnapScreen {
        // A menu bar along the top and a Dock along the bottom.
        let usable = CGRect(x: bounds.minX, y: bounds.minY + 25, width: bounds.width, height: bounds.height - 100)
        return SnapScreen(uuid: uuid, bounds: bounds, usable: usable, layout: layout)
    }
    let screens = [
        screen("left", CGRect(x: 0, y: 0, width: 1920, height: 1080), .halves),
        screen("right", CGRect(x: 1920, y: 0, width: 1920, height: 1080), .thirds),
        screen("off", CGRect(x: 0, y: 1080, width: 1920, height: 1080), .none),
        screen("grid", CGRect(x: 1920, y: 1080, width: 1920, height: 1080), .quarters),
    ]
    func pick(_ x: CGFloat, _ y: CGFloat) -> [Int]? {
        ZonePicker.target(at: CGPoint(x: x, y: y), on: screens).map { [$0.screen] + $0.zones }
    }
    let reach = ZonePicker.borderReach
    expect(pick(100, 500) == [0, 0], "the left half of the left display")
    expect(pick(960 - reach - 1, 500) == [0, 0], "short of the border is still the left half")
    expect(pick(960 + reach + 1, 500) == [0, 1], "past the border is the right half")
    expect(pick(960, 500) == [0, 0, 1], "on the border of the halves should span both")
    expect(pick(960 - reach, 500) == [0, 0, 1], "within reach of the border should span both")
    expect(pick(1920, 500) == [1, 0], "the left edge of the right display is its first third")
    expect(pick(3839, 500) == [1, 2], "the right edge of the right display is its last third")
    expect(pick(2560, 500) == [1, 0, 1], "between the first two thirds should span them")
    expect(pick(1500, 5) == [0, 1], "over the menu bar counts as the zone below it")
    expect(pick(300, 1070) == [0, 0], "over the Dock counts as the zone above it")
    expect(pick(500, 1500) == nil, "a display with no zones snaps nothing")
    expect(pick(-10, 500) == nil, "off every display snaps nothing")
    expect(pick(2880, 1080 + 25 + 490) == [3, 0, 1, 2, 3], "where four zones meet should span all four")

    // The same reach up and down as from side to side. The grid's display
    // is at (1920, 1080); its zones meet at (2880, 1595).
    expect(pick(2400, 1595 - reach) == [3, 0, 2] && pick(2400, 1594.5 + reach) == [3, 0, 2], "within reach above and below a line across")
    expect(pick(2400, 1594 - reach) == [3, 0] && pick(2400, 1595 + reach) == [3, 2], "a step further is one zone")
    // Towards a corner the reach is measured in a straight line.
    expect(pick(2880 + 13.5, 1595 + 13.5) == [3, 0, 1, 2, 3], "14 points along and 14 down from a zone is within 20 of it")
    expect(pick(2880 + 15, 1595 + 15) == [3, 1, 2, 3], "15.5 along and 15.5 down is not: \(String(describing: pick(2895, 1610)))")
    expect(pick(2880 - 15.5, 1595 - 15.5) == [3, 0, 1, 2], "from whichever corner")

    let both = ZonePicker.target(at: CGPoint(x: 960, y: 500), on: screens)
    expect(both?.frame == screens[0].usable, "spanning both halves should fill the display, got \(String(describing: both?.frame))")

    // Over the menu bar or the Dock the pointer counts as being at the
    // nearest place a window may be.
    expect(pick(960, 0) == [0, 0, 1], "at the very top of the screen the border of the halves still spans both")
    expect(pick(960 + reach + 1, 0) == [0, 1] && pick(960 - reach - 1, 0) == [0, 0], "and either side of it is one half")
    expect(pick(960, 1079) == [0, 0, 1], "as at the very bottom, over the Dock")
    // A Dock at the left, and one at the right.
    for (inset, name) in [(CGFloat(80), "left"), (0, "right")] {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let usable = CGRect(x: inset, y: 25, width: 920, height: 775)
        let sideways = [SnapScreen(uuid: "s", bounds: bounds, usable: usable, layout: .halves)]
        let over = ZonePicker.target(at: CGPoint(x: inset == 0 ? 990 : 10, y: 400), on: sideways)
        expect(over?.zones == [inset == 0 ? 1 : 0], "over a Dock at the \(name) counts as the zone beside it: \(String(describing: over))")
    }

    // The middle third deleted: zones from 0 to 640 and from 1280 to 1920.
    let thirds = ZoneLayout.thirds.zones
    let holed = [screen("holed", CGRect(x: 0, y: 0, width: 1920, height: 1080),
                        ZoneLayout(id: "holed", name: "Holed", zones: [thirds[0], thirds[2]]))]
    func drop(_ x: CGFloat, _ y: CGFloat) -> [Int]? {
        ZonePicker.target(at: CGPoint(x: x, y: y), on: holed).map(\.zones)
    }
    expect(drop(960, 500) == nil, "a window dropped in the gap a deleted zone left stays where it is")
    expect(drop(639.5 + reach, 500) == [0] && drop(1280 - reach, 500) == [1], "within reach of a zone beside the gap, that zone is filled")
    expect(drop(640 + reach, 500) == nil && drop(1279 - reach, 500) == nil, "a step further is the gap")
    expect(drop(960, 5) == nil && drop(960, 1075) == nil, "the menu bar and the Dock beside a gap are the gap too")
    expect(drop(300, 5) == [0] && drop(1500, 1075) == [1], "beside a zone they are that zone")
    // A gap too narrow to be out of reach of both its neighbours.
    let slit = [screen("slit", CGRect(x: 0, y: 0, width: 1000, height: 800),
                       ZoneLayout(id: "slit", name: "Slit", zones: [CGRect(x: 0, y: 0, width: 0.49, height: 1),
                                                                   CGRect(x: 0.51, y: 0, width: 0.49, height: 1)]))]
    expect(ZonePicker.target(at: CGPoint(x: 500, y: 400), on: slit)?.frame == slit[0].usable,
           "a narrow gap is stretched across like a border")
}

// MARK: - Editing zones

do {
    let whole = [CGRect(x: 0, y: 0, width: 1, height: 1)]
    let halves = ZoneEditing.split(whole, zone: 0, at: 0.5, vertical: true)
    expect(halves == ZoneLayout.halves.zones, "splitting down the middle should make halves, got \(String(describing: halves))")
    expect(ZoneEditing.split(whole, zone: 0, at: 0.01, vertical: true) == nil, "a split leaving a sliver should be refused")
    let rows = ZoneEditing.split(whole, zone: 0, at: 0.5, vertical: false)
    expect(rows == ZoneLayout.rows.zones, "splitting across should make top and bottom")

    // A zone away from the top left is measured from its own sides.
    let corner = [CGRect(x: 0.5, y: 0.25, width: 0.5, height: 0.75)]
    expect(ZoneEditing.split(corner, zone: 0, at: 0.75, vertical: true)
        == [CGRect(x: 0.5, y: 0.25, width: 0.25, height: 0.75), CGRect(x: 0.75, y: 0.25, width: 0.25, height: 0.75)],
           "split from top to bottom, each part keeps its place")
    expect(ZoneEditing.split(corner, zone: 0, at: 0.5, vertical: false)
        == [CGRect(x: 0.5, y: 0.25, width: 0.5, height: 0.25), CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)],
           "and split from side to side")
    expect(ZoneEditing.split(corner, zone: 0, at: 0.52, vertical: true) == nil && ZoneEditing.split(corner, zone: 0, at: 0.98, vertical: true) == nil,
           "a line too near its left or its right side is refused")
    expect(ZoneEditing.split(corner, zone: 0, at: 0.27, vertical: false) == nil && ZoneEditing.split(corner, zone: 0, at: 0.98, vertical: false) == nil,
           "as is one too near its top or its bottom")
    // A part exactly as small as is allowed is allowed.
    let least = ZoneEditing.minimumSize
    expect(ZoneEditing.split(whole, zone: 0, at: least, vertical: true)?.first?.width == least
        && ZoneEditing.split(whole, zone: 0, at: 1 - least, vertical: true) != nil, "a part of exactly the smallest size is made")
    expect(ZoneEditing.split(whole, zone: 0, at: least - 0.001, vertical: true) == nil
        && ZoneEditing.split(whole, zone: 0, at: 1 - least + 0.001, vertical: true) == nil, "one any smaller is not")

    // Halves, with the left one split top and bottom.
    let three = ZoneEditing.split(halves!, zone: 0, at: 0.5, vertical: false)!
    expect(three.count == 3 && three[2] == CGRect(x: 0.5, y: 0, width: 0.5, height: 1), "the split zone should take its place in the list")

    // The line down the middle runs past both left zones, so it moves all three.
    let reach = CGSize(width: 0.01, height: 0.01)
    let middle = ZoneEditing.divider(near: CGPoint(x: 0.505, y: 0.2), in: three, reach: reach)
    expect(middle?.vertical == true && middle?.before == [0, 1] && middle?.after == [2], "the middle line should move all three zones, got \(String(describing: middle))")
    if let middle {
        let moved = ZoneEditing.move(middle, to: 0.6, in: three)
        expect(moved[0].maxX == 0.6 && moved[1].maxX == 0.6 && moved[2].minX == 0.6 && moved[2].maxX == 1,
               "moving the middle line should move every edge on it, got \(moved)")
        let far = ZoneEditing.move(middle, to: 0.999, in: three)
        expect(abs(far[2].width - ZoneEditing.minimumSize) < 1e-9, "a line should stop before a zone gets too small, got \(far[2])")
    }
    // The line across the left half moves only the two zones there.
    let across = ZoneEditing.divider(near: CGPoint(x: 0.25, y: 0.502), in: three, reach: reach)
    expect(across?.vertical == false && across?.before == [0] && across?.after == [1], "the left line should move the left zones, got \(String(describing: across))")
    expect(ZoneEditing.divider(near: CGPoint(x: 0.002, y: 0.3), in: three, reach: reach) == nil, "the outer edge is not a line to move")
    expect(ZoneEditing.divider(near: CGPoint(x: 0.3, y: 0.3), in: three, reach: reach) == nil, "far from any line, none should be found")

    // In a grid, each row's part of the middle line moves on its own.
    let quarters = ZoneLayout.quarters.zones
    let topMiddle = ZoneEditing.divider(near: CGPoint(x: 0.5, y: 0.25), in: quarters, reach: reach)
    expect(topMiddle?.before == [0] && topMiddle?.after == [1], "only the top row should move, got \(String(describing: topMiddle))")
    if let topMiddle {
        expect(ZoneEditing.limits(of: topMiddle, in: quarters) == least...(1 - least),
               "and the row below, which it only meets at a corner, is not in its way: \(ZoneEditing.limits(of: topMiddle, in: quarters))")
    }

    typealias Divider = ZoneEditing.Divider
    func line(_ x: CGFloat, _ y: CGFloat, in zones: [CGRect], reach: CGSize = reach) -> Divider? {
        ZoneEditing.divider(near: CGPoint(x: x, y: y), in: zones, reach: reach)
    }
    // A grid whose rows are not as tall as its columns are wide, so that
    // nothing measured along a line can pass for something measured across it.
    let uneven = ZoneLayout.grid(id: "u", name: "U", columns: [1, 1], rows: [1, 3]).zones
    expect(line(0.5, 0.1, in: uneven) == Divider(vertical: true, position: 0.5, before: [0], after: [1], span: 0...0.25),
           "the upper part of the line down the middle: \(String(describing: line(0.5, 0.1, in: uneven)))")
    expect(line(0.5, 0.6, in: uneven) == Divider(vertical: true, position: 0.5, before: [2], after: [3], span: 0.25...1),
           "its lower part: \(String(describing: line(0.5, 0.6, in: uneven)))")
    expect(line(0.2, 0.25, in: uneven) == Divider(vertical: false, position: 0.25, before: [0], after: [2], span: 0...0.5),
           "the left part of the line across: \(String(describing: line(0.2, 0.25, in: uneven)))")
    expect(line(0.8, 0.25, in: uneven) == Divider(vertical: false, position: 0.25, before: [1], after: [3], span: 0.5...1),
           "its right part: \(String(describing: line(0.8, 0.25, in: uneven)))")
    // Where two lines cross, the one from top to bottom is picked up, by the
    // part of it that belongs to the first zone there.
    expect(line(0.5, 0.25, in: uneven) == Divider(vertical: true, position: 0.5, before: [0], after: [1], span: 0...0.25),
           "at a crossing: \(String(describing: line(0.5, 0.25, in: uneven)))")
    // A line is found from anywhere along it, its very ends included.
    expect(line(0.5, 0, in: halves!) != nil && line(0.5, 1, in: halves!) != nil, "at the top and the bottom of a line down")
    expect(line(0, 0.5, in: rows!) != nil && line(1, 0.5, in: rows!) != nil, "and at either end of a line across")
    // But not from beyond its end.
    let roofed = [CGRect(x: 0, y: 0, width: 1, height: 0.5), CGRect(x: 0, y: 0.5, width: 0.25, height: 0.5),
                  CGRect(x: 0.25, y: 0.5, width: 0.75, height: 0.5)]
    expect(line(0.25, 0.2, in: roofed) == nil, "above the top of a line that starts halfway down")
    expect(line(0.25, 0.7, in: roofed) == Divider(vertical: true, position: 0.25, before: [1], after: [2], span: 0.5...1),
           "beside it, it is found: \(String(describing: line(0.25, 0.7, in: roofed)))")
    let floored = [CGRect(x: 0, y: 0, width: 0.25, height: 0.5), CGRect(x: 0.25, y: 0, width: 0.75, height: 0.5),
                   CGRect(x: 0, y: 0.5, width: 1, height: 0.5)]
    expect(line(0.25, 0.8, in: floored) == nil, "below the bottom of a line that stops halfway down")
    // A line found beside a short zone runs as far as the long zone on its
    // other side, and takes in the zones beside that.
    expect(line(0.7, 0.5, in: floored) == Divider(vertical: false, position: 0.5, before: [0, 1], after: [2], span: 0...1),
           "the whole line across, found from its right-hand part: \(String(describing: line(0.7, 0.5, in: floored)))")
    // A tall zone beside both parts of a line does not join them into one.
    let pillared = [CGRect(x: 0, y: 0, width: 0.25, height: 0.5), CGRect(x: 0.25, y: 0, width: 0.25, height: 0.5),
                    CGRect(x: 0.5, y: 0, width: 0.5, height: 1),
                    CGRect(x: 0, y: 0.5, width: 0.25, height: 0.5), CGRect(x: 0.25, y: 0.5, width: 0.25, height: 0.5)]
    expect(line(0.25, 0.2, in: pillared) == Divider(vertical: true, position: 0.25, before: [0], after: [1], span: 0...0.5),
           "the upper part of a line, with a tall zone beside both its parts: \(String(describing: line(0.25, 0.2, in: pillared)))")

    // How near is near enough is given for each direction.
    let lopsided = CGSize(width: 0.01, height: 0.2)
    expect(line(0.55, 0.3, in: halves!, reach: lopsided) == nil && line(0.3, 0.55, in: rows!, reach: lopsided) != nil,
           "a short reach sideways and a long one up and down")
    let other = CGSize(width: 0.2, height: 0.01)
    expect(line(0.55, 0.3, in: halves!, reach: other) != nil && line(0.3, 0.55, in: rows!, reach: other) == nil,
           "and the other way about")
    expect(line(0.75, 0.5, in: halves!, reach: CGSize(width: 0.25, height: 0.25)) != nil
        && line(0.5, 0.25, in: rows!, reach: CGSize(width: 0.25, height: 0.25)) != nil, "exactly as far as the reach is within it")
    // Of two lines within reach the nearer is the one found.
    let columns = ZoneLayout.grid(id: "c", name: "C", columns: [1, 1, 2], rows: [1]).zones
    let wideReach = CGSize(width: 0.5, height: 0.5)
    expect(line(0.3, 0.5, in: columns, reach: wideReach)?.position == 0.25 && line(0.45, 0.5, in: columns, reach: wideReach)?.position == 0.5,
           "the nearer of two lines down")
    let layers = ZoneLayout.grid(id: "l", name: "L", columns: [1], rows: [1, 1, 2]).zones
    expect(line(0.5, 0.3, in: layers, reach: wideReach)?.position == 0.25 && line(0.5, 0.45, in: layers, reach: wideReach)?.position == 0.5,
           "and of two lines across")

    // A line with a zone before it that does not start at the side.
    if let second = line(0.5, 0.5, in: columns) {
        expect(second == Divider(vertical: true, position: 0.5, before: [1], after: [2], span: 0...1), "the second line of three columns: \(second)")
        expect(ZoneEditing.limits(of: second, in: columns) == (0.25 + least)...(1 - least), "it can go from near the first line to near the side")
        expect(ZoneEditing.move(second, to: 0.625, in: columns)
            == [columns[0], CGRect(x: 0.25, y: 0, width: 0.375, height: 1), CGRect(x: 0.625, y: 0, width: 0.375, height: 1)],
               "moving it leaves the first column alone: \(ZoneEditing.move(second, to: 0.625, in: columns))")
    } else {
        expect(false, "the second line of three columns should be found")
    }
    if let second = line(0.5, 0.5, in: layers) {
        expect(second == Divider(vertical: false, position: 0.5, before: [1], after: [2], span: 0...1), "the second line of three rows: \(second)")
        expect(ZoneEditing.limits(of: second, in: layers) == (0.25 + least)...(1 - least), "it can go from near the first line to near the bottom")
        expect(ZoneEditing.move(second, to: 0.625, in: layers)
            == [layers[0], CGRect(x: 0, y: 0.25, width: 1, height: 0.375), CGRect(x: 0, y: 0.625, width: 1, height: 0.375)],
               "moving it leaves the first row alone: \(ZoneEditing.move(second, to: 0.625, in: layers))")
    } else {
        expect(false, "the second line of three rows should be found")
    }

    // A line beside a gap can move into it, but not into the zone past it.
    let gapped = [CGRect(x: 0, y: 0, width: 0.3, height: 1), CGRect(x: 0.7, y: 0, width: 0.3, height: 1)]
    if let edge = ZoneEditing.divider(near: CGPoint(x: 0.3, y: 0.5), in: gapped, reach: reach) {
        expect(ZoneEditing.limits(of: edge, in: gapped).upperBound == 0.7, "a line should stop at the next zone, got \(ZoneEditing.limits(of: edge, in: gapped))")
    } else {
        expect(false, "the edge beside a gap should be movable")
    }

    // Lines across the display move up and down.
    let rowsLine = ZoneEditing.divider(near: CGPoint(x: 0.5, y: 0.5), in: ZoneLayout.rows.zones, reach: reach)!
    let lowered = ZoneEditing.move(rowsLine, to: 0.7, in: ZoneLayout.rows.zones)
    expect(lowered[0].maxY == 0.7 && lowered[1].minY == 0.7 && lowered[1].maxY == 1 && lowered[0].width == 1,
           "moving the line across should resize the rows, got \(lowered)")

    // A line beside a gap stops at the zone past the gap on that side too,
    // and zones beside the line but not along it are no limit.
    let leftGap = [CGRect(x: 0, y: 0, width: 0.2, height: 0.5), CGRect(x: 0.6, y: 0, width: 0.4, height: 0.5),
                   CGRect(x: 0, y: 0.5, width: 1, height: 0.5)]
    if let edge = ZoneEditing.divider(near: CGPoint(x: 0.6, y: 0.25), in: leftGap, reach: reach) {
        let range = ZoneEditing.limits(of: edge, in: leftGap)
        expect(edge.before.isEmpty && edge.after == [1], "only the right zone should be on the line, got \(edge)")
        expect(range == 0.2...0.95, "the line should run from the left zone to the minimum size, got \(range)")
    } else {
        expect(false, "the edge of a zone beside a gap should be movable")
    }
    // Zones before and after the gaps, at once: each is as far as the line goes.
    let islands = [CGRect(x: 0, y: 0, width: 0.125, height: 1), CGRect(x: 0.25, y: 0, width: 0.25, height: 1),
                   CGRect(x: 0.5, y: 0, width: 0.25, height: 1), CGRect(x: 0.875, y: 0, width: 0.125, height: 1)]
    if let between = line(0.5, 0.5, in: islands) {
        expect(between == Divider(vertical: true, position: 0.5, before: [1], after: [2], span: 0...1), "the line between the middle two: \(between)")
        expect(ZoneEditing.limits(of: between, in: islands) == (0.25 + least)...(0.75 - least),
               "it is held by its own zones before the ones past the gaps: \(ZoneEditing.limits(of: between, in: islands))")
    } else {
        expect(false, "the line between the middle zones should be found")
    }
    if let edge = line(0.25, 0.5, in: islands) {
        expect(edge == Divider(vertical: true, position: 0.25, before: [], after: [1], span: 0...1), "the edge beside the first gap: \(edge)")
        expect(ZoneEditing.limits(of: edge, in: islands) == 0.125...(0.5 - least),
               "it can go back as far as the zone before the gap: \(ZoneEditing.limits(of: edge, in: islands))")
    } else {
        expect(false, "the edge beside the first gap should be found")
    }
    // When only one place leaves the zones on both sides big enough, the line
    // may go there, and nowhere else.
    let cramped = [CGRect(x: 0, y: 0, width: 0.0625, height: 1), CGRect(x: 0.0625, y: 0, width: 0.1 - 0.0625, height: 1),
                   CGRect(x: 0.1, y: 0, width: 0.9, height: 1)]
    if let tight = line(0.0625, 0.5, in: cramped) {
        expect(cramped[1].maxX - least == least && tight.position != least, "there is one such place, and the line is not at it")
        expect(ZoneEditing.limits(of: tight, in: cramped) == least...least, "the one place: \(ZoneEditing.limits(of: tight, in: cramped))")
    } else {
        expect(false, "the line between cramped zones should be found")
    }

    // Zones already smaller than the minimum on both sides leave the line
    // nowhere to go.
    let sliver = [CGRect(x: 0, y: 0, width: 0.02, height: 1), CGRect(x: 0.02, y: 0, width: 0.02, height: 1),
                  CGRect(x: 0.04, y: 0, width: 0.96, height: 1)]
    if let edge = ZoneEditing.divider(near: CGPoint(x: 0.02, y: 0.5), in: sliver, reach: reach) {
        expect(ZoneEditing.limits(of: edge, in: sliver) == 0.02...0.02, "a line hemmed in should stay put")
        expect(ZoneEditing.move(edge, to: 0.5, in: sliver) == sliver, "a line hemmed in should not move")
    } else {
        expect(false, "the edge of a sliver should be found")
    }

    // Asked about zones that are not there, as by a menu left open while the
    // layout changed under it: nothing is done, and nothing falls over.
    expect(ZoneEditing.split(three, zone: 3, at: 0.5, vertical: true) == nil, "there is no fourth zone to split")
    expect(ZoneEditing.split(three, zone: -1, at: 0.5, vertical: false) == nil, "nor one before the first")
    expect(ZoneEditing.split([], zone: 0, at: 0.5, vertical: true) == nil, "nor any at all in a layout with none")
    expect(ZoneEditing.side(of: 3, from: 0, in: three) == nil && ZoneEditing.side(of: 0, from: 3, in: three) == nil,
           "a zone that is not there is on no side of another")
    expect(ZoneEditing.side(of: -1, from: 0, in: three) == nil && ZoneEditing.side(of: 0, from: -1, in: three) == nil,
           "whichever of the two it is")
    expect(ZoneEditing.merge(three, 0, 3) == nil && ZoneEditing.merge(three, 3, 0) == nil && ZoneEditing.merge([], 0, 1) == nil,
           "and merges with nothing")
    // A line picked up among three zones, when two are left.
    for stale in [ZoneEditing.Divider(vertical: true, position: 0.5, before: [0, 1], after: [2], span: 0...1),
                  ZoneEditing.Divider(vertical: true, position: 0.5, before: [2], after: [1], span: 0...1),
                  ZoneEditing.Divider(vertical: false, position: 0.5, before: [-1], after: [], span: 0...1)] {
        expect(ZoneEditing.limits(of: stale, in: halves!) == 0.5...0.5, "a line left over from zones that are gone stays put: \(stale)")
        expect(ZoneEditing.move(stale, to: 0.7, in: halves!) == halves, "and moves nothing")
    }

    // A zone is on no side of itself, even one with no width to it, whose
    // left and right edges are one.
    let flat = [CGRect(x: 0.5, y: 0, width: 0, height: 1), CGRect(x: 0, y: 0.5, width: 1, height: 0)]
    for index in flat.indices {
        expect(ZoneEditing.side(of: index, from: index, in: flat) == nil && ZoneEditing.merge(flat, index, index) == nil,
               "a zone does not merge with itself, whatever its shape")
    }

    // The sides of the layout are not lines between zones.
    let hairline = ZoneEditing.epsilon
    expect(!ZoneEditing.isInner(0) && !ZoneEditing.isInner(1), "the sides of the layout are not inside it")
    expect(!ZoneEditing.isInner(hairline) && !ZoneEditing.isInner(1 - hairline), "nor is an edge a hair from them")
    expect(ZoneEditing.isInner(2 * hairline) && ZoneEditing.isInner(1 - 2 * hairline) && ZoneEditing.isInner(0.5),
           "anything further in is")

    // Edges a whole hair apart are two edges; any closer and they are one.
    for (gap, joined) in [(hairline, false), (hairline / 2, true)] {
        let stepped = [CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: gap, width: 0.5, height: 1 - gap)]
        expect((ZoneEditing.side(of: 1, from: 0, in: stepped) == .right) == joined,
               "zones whose tops are \(gap) apart \(joined ? "are" : "are not") level")
    }
    // Zones one above the other have to be as wide as each other, on both sides.
    let ledge = [CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5), CGRect(x: 0, y: 0.5, width: 1, height: 0.5),
                 CGRect(x: 0, y: 0, width: 0.5, height: 0.5)]
    expect(ZoneEditing.side(of: 1, from: 0, in: ledge) == nil, "a wider zone below, level only on the right, is not a neighbour to merge with")
    expect(ZoneEditing.side(of: 1, from: 2, in: ledge) == nil, "nor one level only on the left")
    expect(ZoneEditing.side(of: 0, from: 1, in: ledge) == nil && ZoneEditing.side(of: 2, from: 1, in: ledge) == nil, "from below either")
    // Nor are zones side by side neighbours unless they are as tall as each other.
    let shelf = [CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5), CGRect(x: 0.5, y: 0, width: 0.5, height: 1),
                 CGRect(x: 0, y: 0, width: 0.5, height: 0.5)]
    expect(ZoneEditing.side(of: 1, from: 0, in: shelf) == nil && ZoneEditing.side(of: 1, from: 2, in: shelf) == nil,
           "a taller zone beside, level only at the bottom or only at the top")

    expect(ZoneEditing.side(of: 0, from: 1, in: halves!) == .left, "the left half is to the left of the right one")
    expect(ZoneEditing.side(of: 0, from: 1, in: three) == .above, "the top-left zone is above the bottom-left one")
    expect(ZoneEditing.side(of: 1, from: 0, in: gapped) == nil, "zones in a row with a gap between them should not merge")
    let stacked = [CGRect(x: 0, y: 0, width: 1, height: 0.3), CGRect(x: 0, y: 0.7, width: 1, height: 0.3)]
    expect(ZoneEditing.side(of: 1, from: 0, in: stacked) == nil, "zones in a column with a gap between them should not merge")
    expect(ZoneEditing.merge(three, 1, 1) == nil, "a zone should not merge with itself")
    expect(ZoneEditing.merge(three, 0, 1) == halves, "merging the left zones should give back halves")
    expect(ZoneEditing.merge(three, 0, 2) == nil, "zones that do not make a rectangle should not merge")
    expect(ZoneEditing.side(of: 2, from: 1, in: three) == nil, "a zone sharing only part of a side is not mergeable")
    expect(ZoneEditing.side(of: 1, from: 0, in: three) == .below, "the bottom-left zone is below the top-left one")
    expect(ZoneEditing.side(of: 1, from: 0, in: halves!) == .right, "the right half is to the right of the left one")
}

// MARK: - Saved layouts

do {
    let defaults = scratchDefaults()
    let wide = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    let store = ZoneLayoutStore(defaults: defaults)
    expect(store.layout(forDisplay: "a", bounds: wide) == .halves, "an unchosen display should get the suggested layout")
    expect(store.canAdd, "there is room for layouts of one's own")
    var made = store.duplicate(.thirds)!
    expect(made.zones == ZoneLayout.thirds.zones && !made.isPreset, "a copy should have the zones and be editable")
    expect(made.name == "Custom Layout 1", "and a name of its own: \(made.name)")
    let blank = store.duplicate(.none)!
    expect(blank.zones == [CGRect(x: 0, y: 0, width: 1, height: 1)], "a copy of None should start with one zone")
    expect(blank.name == "Custom Layout 2" && blank.id != made.id, "each copy gets the next name that is free: \(blank.name)")
    made.name = "Custom Layout 3"
    store.update(made)
    expect(store.duplicate(made)?.name == "Custom Layout 1", "a name given up is free again")
    expect(store.duplicate(made)?.name == "Custom Layout 4", "and one taken by hand is not handed out")
    made.name = "Mine"
    made.zones = ZoneLayout.quarters.zones
    store.update(made)
    expect(store.custom.first == made && store.custom.count == 4, "a change is kept in place of what was there: \(store.custom.map(\.name))")
    store.choose(made.id, forDisplay: "a")
    store.choose(blank.id, forDisplay: "b")
    store.choose("thirds", forDisplay: "c")
    store.update(ZoneLayout(id: "halves", name: "Changed", zones: []))
    store.update(ZoneLayout(id: "never made", name: "Unknown", zones: []))
    expect(store.custom.count == 4 && store.layout(id: "halves") == .halves, "neither a preset nor a layout never made can be changed")

    let reopened = ZoneLayoutStore(defaults: defaults)
    expect(reopened.custom == store.custom, "the layouts people made should be remembered: \(reopened.custom.map(\.name))")
    expect(reopened.layout(forDisplay: "a", bounds: wide) == made, "and the display each is used on")
    reopened.delete(id: made.id)
    expect(reopened.layout(forDisplay: "a", bounds: wide) == .halves, "a display whose layout was deleted should go back to the suggested one")
    expect(reopened.layout(forDisplay: "b", bounds: wide) == blank && reopened.layout(forDisplay: "c", bounds: wide) == .thirds,
           "the other displays keep theirs")
    expect(!reopened.custom.contains(made) && reopened.custom.count == 3, "only that layout is deleted")
    reopened.delete(id: "thirds")
    expect(reopened.layout(id: "thirds") == .thirds, "a preset cannot be deleted")
    expect(reopened.layout(forDisplay: "c", bounds: wide) == .thirds, "and stays chosen where it was")
    let again = ZoneLayoutStore(defaults: defaults)
    expect(again.custom == reopened.custom && again.layout(id: made.id) == nil, "the deleted layout should stay deleted")
    expect(again.layout(forDisplay: "b", bounds: wide) == blank, "and the others stay chosen")
}

// MARK: - The rest, each in a file of its own

runTapTests()
runScratchDefaultsTests()
runEdgeTests()
runSpacingTests()
runMemoryTests()
runKeeperTests()
runSnapTests()
runSnapperMemoryTests()
runEditorTests()
runMenuTests()
runDisplayTests()
runStoreTests()
runWordsTests()
runUpdateTests()
runUpdaterTests()
runDiagnosticsTests()
runSetupTests()
runPreferencesTests()
runSettingsTests()
runTransferTests()
runSnapEventTests()
runIndicatorTests()
runSystemTests()
runViewTests()

// MARK: - Result

print("\(placements) Dock placements across \(layouts.count) layouts; the old nearest-display rule gets \(misplacedBefore.count) of them wrong.")
print(failures == 0 ? "All \(checks) checks passed." : "\(failures) of \(checks) checks failed.")
exit(failures == 0 ? 0 : 1)
