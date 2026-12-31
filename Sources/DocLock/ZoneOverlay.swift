// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit

/// A clear window over the usable part of one display that draws its zones.
/// It takes no clicks and never becomes key, so it is invisible to everything
/// but the eye.
final class ZoneOverlay: NSWindow {
    private let zoneView: ZoneOverlayView
    private let area: SnapScreen

    /// `primaryHeight` is the height of the main display, which is what turns
    /// the screen's Core Graphics coordinates into the ones windows use.
    init(screen: SnapScreen, primaryHeight: CGFloat) {
        area = screen
        let frame = screen.usable.flipped(primaryHeight: primaryHeight)
        zoneView = ZoneOverlayView(frame: CGRect(origin: .zero, size: frame.size))
        zoneView.zones = screen.outlines.map { $0.offsetBy(dx: -screen.usable.minX, dy: -screen.usable.minY) }
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        animationBehavior = .none
        // Above ordinary and floating windows, below menus.
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        contentView = zoneView
    }

    /// Where the window would go, in the overlay's own coordinates.
    var highlighted: CGRect? { zoneView.highlighted }

    /// Lights up where a window dropped now would go, or nothing.
    func highlight(_ target: SnapTarget?) {
        let local = target.map { area.outline(of: $0).offsetBy(dx: -area.usable.minX, dy: -area.usable.minY) }
        guard zoneView.highlighted != local else { return }
        zoneView.highlighted = local
        zoneView.needsDisplay = true
    }
}

final class ZoneOverlayView: NSView {
    /// What to draw for each zone, in this view's coordinates, which run top
    /// down like Core Graphics.
    var zones: [CGRect] = []
    /// What to draw for where the window would go: one zone, or several
    /// stretched across.
    var highlighted: CGRect?

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        for zone in zones {
            let path = NSBezierPath(roundedRect: zone, xRadius: 12, yRadius: 12)
            NSColor.black.withAlphaComponent(0.12).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.6).setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }
        if let highlighted {
            let accent = NSColor.controlAccentColor
            let path = NSBezierPath(roundedRect: highlighted, xRadius: 12, yRadius: 12)
            accent.withAlphaComponent(0.35).setFill()
            path.fill()
            accent.setStroke()
            path.lineWidth = 3
            path.stroke()
        }
    }
}
