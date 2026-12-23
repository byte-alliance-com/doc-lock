// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit

/// The displays connected right now. `Display` itself is in Geometry.swift.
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
