// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit
import ApplicationServices

/// Finds out where the Dock currently is, using the Accessibility API.
enum DockLocator {
    /// "bottom", "left" or "right".
    static var orientation: String {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue("orientation" as CFString, domain) as? String ?? "bottom"
    }

    /// The frame of the Dock's icon strip in global Core Graphics coordinates.
    static func dockFrame() -> CGRect? {
        guard let dock = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        // Never let a busy Dock stall this app for long.
        AXUIElementSetMessagingTimeout(app, 0.5)

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else { return nil }

        for child in children {
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &role)
            guard (role as? String) == (kAXListRole as String) else { continue }

            var positionValue: CFTypeRef?
            var sizeValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &positionValue) == .success,
                  AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeValue) == .success,
                  let positionValue, let sizeValue,
                  CFGetTypeID(positionValue) == AXValueGetTypeID(),
                  CFGetTypeID(sizeValue) == AXValueGetTypeID() else { continue }

            var origin = CGPoint.zero
            var size = CGSize.zero
            AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin)
            AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
            return CGRect(origin: origin, size: size)
        }
        return nil
    }

    /// The display the Dock is on, or nil if the Dock cannot be found.
    static func display(in displays: [Display], dockAtBottom: Bool) -> Display? {
        guard let frame = dockFrame() else { return nil }
        if dockAtBottom { return DockPlacement.display(holding: frame, among: displays) }
        // A Dock on the left or right is not locked, but its display is still
        // the one adopted on first run. A hidden one sits just off the edge of
        // its display, so this picks the nearest display, not only a containing one.
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return displays.min { distance(from: center, to: $0.bounds) < distance(from: center, to: $1.bounds) }
    }

    private static func distance(from p: CGPoint, to r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }
}
