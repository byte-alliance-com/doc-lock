// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit
import ApplicationServices

/// Finds out where the Dock currently is, using the Accessibility API.
enum DockLocator {
    /// Where the Dock that comes with macOS lives. Anything else that calls
    /// itself the Dock is not asked where it is.
    private static let dockPath = "/System/Library/CoreServices/Dock.app"
    /// Never let a busy Dock stall this app for longer than this, in seconds.
    private static let messagingTimeout: Float = 0.5
    /// The Dock has a handful of children at most. This many are looked at.
    private static let childLimit = 32

    /// The edge of the screen the Dock is kept at, which its own settings
    /// give as "bottom", "left" or "right".
    static var edge: DockEdge {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        return DockEdge(orientation: CFPreferencesCopyAppValue("orientation" as CFString, domain) as? String)
    }

    /// The frame of the Dock's icon strip in global Core Graphics coordinates.
    static func dockFrame() -> CGRect? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
            .first(where: { $0.bundleURL?.standardizedFileURL.path == dockPath }) else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AnyObject] else { return nil }

        for candidate in children.prefix(childLimit) {
            // Nothing is taken on trust about what came back.
            guard CFGetTypeID(candidate) == AXUIElementGetTypeID() else { continue }
            let child = candidate as! AXUIElement
            // The limit set on the Dock does not pass to its children.
            AXUIElementSetMessagingTimeout(child, messagingTimeout)

            var role: CFTypeRef?
            // A Dock that has stopped answering is not asked anything more.
            if AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &role) == .cannotComplete { return nil }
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
            guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin),
                  AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { continue }
            return CGRect(origin: origin, size: size)
        }
        return nil
    }

    /// The display the Dock is on, or nil if the Dock cannot be found.
    static func display(in displays: [Display], at edge: DockEdge) -> Display? {
        dockFrame().flatMap {
            DockPlacement.display(holding: $0, among: displays, at: edge)
        }
    }
}
