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
            let identity = DisplayIdentity(vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                                           serial: CGDisplaySerialNumber(id))
            found.append(Display(id: id, uuid: uuid(of: id), name: screen.localizedName,
                                 bounds: CGDisplayBounds(id), isMain: id == mainID, identity: identity))
        }
        return Display.disambiguated(found)
    }

    /// Stays the same across reboots and re-plugging, unlike the display's id.
    static func uuid(of id: CGDirectDisplayID) -> String {
        guard let cfUUID = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, cfUUID) as String? else { return "display-\(id)" }
        return string
    }
}
