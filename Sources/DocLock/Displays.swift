// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit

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

enum Displays {
    static func current() -> [Display] {
        let mainID = CGMainDisplayID()
        var found: [Display] = []
        for screen in NSScreen.screens {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { continue }
            let id = CGDirectDisplayID(number.uint32Value)
            var uuid = "display-\(id)"
            if let cfUUID = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
               let string = CFUUIDCreateString(nil, cfUUID) as String? {
                uuid = string
            }
            found.append(Display(id: id, uuid: uuid, name: screen.localizedName,
                                 bounds: CGDisplayBounds(id), isMain: id == mainID))
        }
        return disambiguated(found)
    }

    /// Two identical monitors report the same name; number them left to right.
    private static func disambiguated(_ displays: [Display]) -> [Display] {
        let counts = Dictionary(grouping: displays, by: \.name).mapValues(\.count)
        var seen: [String: Int] = [:]
        var renamed: [CGDirectDisplayID: String] = [:]
        for display in displays.sorted(by: { ($0.bounds.minX, $0.bounds.minY) < ($1.bounds.minX, $1.bounds.minY) })
        where (counts[display.name] ?? 0) > 1 {
            let index = (seen[display.name] ?? 0) + 1
            seen[display.name] = index
            renamed[display.id] = "\(display.name) (\(index))"
        }
        return displays.map {
            Display(id: $0.id, uuid: $0.uuid, name: renamed[$0.id] ?? $0.name,
                    bounds: $0.bounds, isMain: $0.isMain)
        }
    }
}

/// A strip along the bottom of a display where pointer movement is withheld
/// from the Dock so it cannot be summoned there.
struct GuardZone: Equatable, Sendable {
    /// Height of the strip, in points.
    static let thickness: CGFloat = 10

    let rect: CGRect
    /// The y coordinate of the display's bottom edge.
    let bottom: CGFloat
    let hasLeftCorner: Bool
    let hasRightCorner: Bool

    /// True for the single point in a real bottom corner of the display, which
    /// is where macOS hot corners live.
    func isCorner(_ point: CGPoint) -> Bool {
        guard point.y >= bottom - 1 else { return false }
        if hasLeftCorner && point.x < rect.minX + 1 { return true }
        if hasRightCorner && point.x >= rect.maxX - 1 { return true }
        return false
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
