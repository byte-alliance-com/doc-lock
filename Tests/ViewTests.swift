// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// Tests for the parts of Doc Lock that draw: the menu, the zones drawn over
// a display, the zone editor's window and the Settings window. Nothing is
// put on screen: the windows are made, used and drawn into pictures without
// ever being shown.
// Making a window takes a login session, so without one these are skipped.

import AppKit

/// Draws a view into a picture, as it would be drawn on screen.
private func picture(of view: NSView) -> NSBitmapImageRep? {
    view.layoutSubtreeIfNeeded()
    guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
    view.cacheDisplay(in: view.bounds, to: picture)
    return picture
}

/// How opaque a picture is at a point given in the view's own coordinates,
/// measured from the top left.
private func opacity(of picture: NSBitmapImageRep?, at point: CGPoint) -> CGFloat {
    guard let picture, picture.size.width > 0 else { return -1 }
    let scale = CGFloat(picture.pixelsWide) / picture.size.width
    return picture.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.alphaComponent ?? -1
}

func runViewTests() {
    // MARK: What is watched

    // Neither the tap nor the snapper has any business with the keyboard
    // beyond the modifier keys. These fail if a key event is ever added.
    let keys: [CGEventType] = [.keyDown, .keyUp]
    expect(EventTap.watched.allSatisfy { !keys.contains($0) } && !EventTap.watched.contains(.flagsChanged),
           "the event tap should see nothing of the keyboard")
    expect(!LiveSnapSurface.watched.contains(.keyDown) && !LiveSnapSurface.watched.contains(.keyUp),
           "the snapper should see no keys but the modifiers")
    expect(LiveSnapSurface.watched == [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .flagsChanged],
           "and of the mouse only the left button")
    expect(LiveSnapSurface.watchedWithOtherButtons.subtracting(LiveSnapSurface.watched) == [.rightMouseDown, .otherMouseDown],
           "to which, when asked, only presses of the other buttons are added")
    expect(LiveSnapSurface.changes.count == 4 && !LiveSnapSurface.changes.contains(LiveSnapSurface.closing),
           "a window in a zone is followed for moving, changing size and closing, and nothing else")

    guard CGSessionCopyCurrentDictionary() != nil else {
        print("View tests skipped: there is no login session to draw in.")
        return
    }
    // Never activated and never in the Dock.
    NSApplication.shared.setActivationPolicy(.accessory)

    // MARK: The menu

    do {
        let renderer = MenuRenderer()
        var chosen: [Command] = []
        renderer.onCommand = { chosen.append($0) }
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Left over", action: nil, keyEquivalent: ""))
        let entries: [MenuEntry] = [
            .note("How things stand"),
            .separator,
            .option("Lock Dock", .toggleLock, checked: true),
            .option("Snap Windows to Zones", .toggleSnap, checked: false),
            .plain("Check for Updates…", .checkForUpdates),
            .command("Quit", .quit, checked: false, key: "q"),
        ]
        renderer.fill(menu, with: entries)
        let items = menu.items
        expect(items.count == entries.count && !menu.autoenablesItems, "the menu has a line for each entry, and no others")
        expect(items[0].title == "How things stand" && !items[0].isEnabled && items[0].state == .off && items[0].action == nil,
               "a note cannot be chosen")
        expect(items[1].isSeparatorItem, "a separator is a separator")
        expect(items[2].title == "Lock Dock" && items[2].state == .on && items[2].isEnabled && items[2].target === renderer,
               "a command can be chosen, and may be ticked")
        expect(items[3].state == .off && items[3].isEnabled && items[4].state == .off && items[4].keyEquivalent.isEmpty,
               "or not, and need have no key")
        expect(items[5].title == "Quit" && items[5].keyEquivalent == "q", "a command may have a key")
        expect(items.allSatisfy { $0.submenu == nil }, "and no line opens another menu")

        // Choosing.
        let choose = { (item: NSMenuItem?) in _ = item?.target?.perform(item?.action, with: item) }
        choose(items[2])
        choose(items[3])
        choose(items[5])
        expect(chosen == [.toggleLock, .toggleSnap, .quit], "what is chosen comes back as a command: \(chosen)")
        items[4].representedObject = "not a command"
        choose(items[4])
        expect(chosen.count == 3, "a line that stands for no command does nothing")

        // The menu bar menu itself, at its fullest.
        let whole = MenuContent(statusText: "Dock is locked to “left”", offersAccessibilitySetup: true, newerVersion: "2.1",
                                canUpdate: true, lockEnabled: true, snapEnabled: false, offersUpdates: true)
        renderer.fill(menu, with: whole.entries)
        expect(menu.items.map(\.title) == ["Dock is locked to “left”", "Set Up Accessibility Access…", "Doc Lock 2.1 Is Available…",
                                           "Update Now", "", "Lock Dock", "Snap Windows to Zones", "", "Settings…",
                                           "Check for Updates…", "", "Quit"],
               "the menu holds what is wanted often, and the ways to the rest: \(menu.items.map(\.title))")
        expect(menu.items.map(\.state) == [.off, .off, .off, .off, .off, .on, .off, .off, .off, .off, .off, .off],
               "with a tick at what is switched on")
        expect(menu.items[8].keyEquivalent == "," && menu.items[11].keyEquivalent == "q", "and the keys macOS has for settings and quitting")
        choose(menu.items[8])
        expect(chosen.last == .showSettings && chosen.count == 4, "choosing Settings asks for the window")

        renderer.fill(menu, with: [.plain("Only this", .quit)])
        expect(menu.items.map(\.title) == ["Only this"], "filling a menu again replaces what was there")
        MenuRenderer().fill(menu, with: [.plain("Nobody listening", .quit)])
        choose(menu.items[0])
        expect(chosen.count == 4, "a renderer with nobody listening does nothing")
    }

    // MARK: The menu bar that is never shown

    do {
        let bar = HiddenMenuBar.make()
        expect(bar.items.map(\.title) == ["Edit", "Window"], "the hidden menu bar has an Edit and a Window menu")
        let edit = bar.items.first?.submenu, windowMenu = bar.items.last?.submenu
        expect(edit?.title == "Edit" && windowMenu?.title == "Window", "each under its own name")
        expect(edit?.items.map(\.title) == ["Undo", "Redo", "Cut", "Copy", "Paste", "Select All"], "Edit has what a text field needs")
        expect(edit?.items.map(\.keyEquivalent) == ["z", "z", "x", "c", "v", "a"], "on the usual keys")
        expect(edit?.items.map(\.keyEquivalentModifierMask) == [.command, [.command, .shift], .command, .command, .command, .command],
               "with Command, and Shift as well to redo")
        expect(edit?.items.map { $0.action.map(NSStringFromSelector) } == ["undo:", "redo:", "cut:", "copy:", "paste:", "selectAll:"],
               "each sending what a text field answers to")
        expect(windowMenu?.items.map(\.title) == ["Close"] && windowMenu?.items.first?.keyEquivalent == "w"
                && windowMenu?.items.first?.keyEquivalentModifierMask == .command
                && windowMenu?.items.first?.action == #selector(NSWindow.performClose(_:)), "Window closes the window in front, on Command-W")
        let commands = (edit?.items ?? []) + (windowMenu?.items ?? [])
        expect(commands.count == 7 && commands.allSatisfy { $0.target == nil }, "all of them go to whatever has the keyboard")
        // A text field's editor does answer to them.
        let fieldEditor = NSTextView()
        expect((edit?.items ?? []).dropFirst(2).allSatisfy { $0.action.map(fieldEditor.responds(to:)) == true },
               "and a text field's editor answers to cut, copy, paste and select all")
    }

    // MARK: The zones drawn over a display

    do {
        let usable = CGRect(x: 0, y: 25, width: 1000, height: 775)
        let screen = SnapScreen(uuid: "one", bounds: CGRect(x: 0, y: 0, width: 1000, height: 800), usable: usable,
                                layout: .halves)
        let overlay = ZoneOverlay(screen: screen, primaryHeight: 800)
        expect(overlay.frame == CGRect(x: 0, y: 0, width: 1000, height: 775), "the overlay covers the usable part: \(overlay.frame)")
        expect(overlay.ignoresMouseEvents && !overlay.canBecomeKey && !overlay.isOpaque && !overlay.hasShadow,
               "it takes no clicks, never has the keyboard and is clear")
        expect(overlay.level == .statusBar && !overlay.isVisible, "it sits above windows, and is not shown until asked")
        expect(overlay.highlighted == nil, "nothing is lit to begin with")

        let view = overlay.contentView
        let plain = view.flatMap(picture(of:))
        let inLeft = CGPoint(x: 250, y: 300), inRight = CGPoint(x: 750, y: 300), between = CGPoint(x: 500, y: 300)
        expect(opacity(of: plain, at: inLeft) > 0 && opacity(of: plain, at: inRight) > 0, "each zone is tinted")
        expect(opacity(of: plain, at: between) == 0, "with a clear gap between them: \(opacity(of: plain, at: between))")

        let rightHalf = SnapTarget(screen: 0, zones: [1], frame: screen.frames[1])
        overlay.highlight(rightHalf)
        expect(overlay.highlighted == CGRect(x: 506, y: 6, width: 488, height: 763),
               "the lit place is kept in the overlay's own terms, a little inside its zone: \(String(describing: overlay.highlighted))")
        let lit = view.flatMap(picture(of:))
        expect(opacity(of: lit, at: inRight) > opacity(of: plain, at: inRight) + 0.1, "the lit zone stands out")
        expect(opacity(of: lit, at: inLeft) == opacity(of: plain, at: inLeft), "and the other does not")
        overlay.highlight(rightHalf)
        expect(overlay.highlighted == CGRect(x: 506, y: 6, width: 488, height: 763), "lighting the same place again changes nothing")
        overlay.highlight(nil)
        expect(overlay.highlighted == nil, "and it can be put out")

        // With space between the zones, what is drawn is where a window
        // would go.
        let spaced = SnapScreen(uuid: "one", bounds: CGRect(x: 0, y: 0, width: 1000, height: 800), usable: usable,
                                layout: .halves, spacing: ZoneSpacing(gap: 48, margin: 0))
        let spacedOverlay = ZoneOverlay(screen: spaced, primaryHeight: 800)
        let apart = spacedOverlay.contentView.flatMap(picture(of:))
        let nearBorder = CGPoint(x: 485, y: 300)
        expect(opacity(of: plain, at: nearBorder) > 0 && opacity(of: apart, at: nearBorder) == 0,
               "zones set apart are drawn apart: \(opacity(of: apart, at: nearBorder))")
        expect(opacity(of: apart, at: inLeft) > 0 && opacity(of: apart, at: inRight) > 0, "and tinted all the same")
        spacedOverlay.highlight(SnapTarget(screen: 0, zones: [0], frame: spaced.frames[0]))
        expect(spacedOverlay.highlighted == CGRect(x: 6, y: 6, width: 470, height: 763),
               "and the lit place ends where the window would: \(String(describing: spacedOverlay.highlighted))")

        // A display that is not the main one, to the right of it and higher up.
        let far = SnapScreen(uuid: "two", bounds: CGRect(x: 1000, y: -200, width: 800, height: 600),
                             usable: CGRect(x: 1000, y: -200, width: 800, height: 600),
                             layout: ZoneLayout(id: "", name: "", zones: [CGRect(x: 0, y: 0, width: 1, height: 1)]))
        let farOverlay = ZoneOverlay(screen: far, primaryHeight: 800)
        expect(farOverlay.frame == CGRect(x: 1000, y: 400, width: 800, height: 600), "another display's overlay is where it is: \(farOverlay.frame)")
        farOverlay.highlight(SnapTarget(screen: 0, zones: [0], frame: far.frames[0]))
        expect(farOverlay.highlighted == CGRect(x: 6, y: 6, width: 788, height: 588),
               "and lights up in its own terms: \(String(describing: farOverlay.highlighted))")
    }

    // MARK: The zone editor

    do {
        let store = ZoneLayoutStore(defaults: scratchDefaults())
        let main = EditorScreen(uuid: "a", name: "Dell", bounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                usable: CGSize(width: 1920, height: 1055))
        let tall = EditorScreen(uuid: "b", name: "Dell", bounds: CGRect(x: 1920, y: 0, width: 1080, height: 1920),
                                usable: CGSize(width: 1080, height: 1920))
        var connected = [main, tall]
        let editor = ZoneEditor(store: store, screens: { connected })
        guard let window = editor.window, let content = window.contentView else {
            expect(false, "the editor should have a window")
            return
        }
        expect(!window.isRestorable, "macOS is not to bring the editor back at the next start, nor keep a picture of it")
        let presets = ZoneLayout.presets
        let row = { (layout: ZoneLayout) in presets.firstIndex(of: layout)! }
        let click = { (control: NSControl) in _ = control.sendAction(control.action, to: control.target) }
        /// Clicks the plus or the minus. A control that only holds a segment
        /// down for as long as it is clicked cannot be told which one that
        /// is, so for the click it is made one that can.
        func press(segment: Int) {
            editor.addRemove.trackingMode = .selectOne
            editor.addRemove.selectedSegment = segment
            click(editor.addRemove)
            editor.addRemove.trackingMode = .momentary
        }
        expect(ZoneEditor(coder: NSCoder()) == nil, "the editor is not made from an archive")

        editor.load(display: "a")
        content.layoutSubtreeIfNeeded()
        expect(!window.isVisible, "loading the editor does not show it")
        expect(editor.displayPopup.numberOfItems == 2 && editor.displayPopup.indexOfSelectedItem == 0 && editor.displayPopup.isEnabled,
               "both displays are listed, though they share a name")
        expect(editor.table.numberOfRows == presets.count && editor.table.selectedRow == row(.halves),
               "the layouts are listed, with the display's own selected: \(editor.table.selectedRow)")
        expect(store.layout(forDisplay: "a", bounds: main.bounds) == .halves, "and listing them chooses nothing")
        expect(editor.nameField.stringValue == "Halves" && !editor.nameField.isEnabled && !editor.resetButton.isEnabled,
               "a preset's name and zones cannot be changed")
        expect(editor.addRemove.isEnabled(forSegment: 0) && !editor.addRemove.isEnabled(forSegment: 1), "it can be copied, not deleted")
        expect(editor.hint.stringValue == ZoneEditorModel.presetHint, "and the hint says so")
        expect(editor.canvas.model.zones == ZoneLayout.halves.zones && !editor.canvas.model.editable
                && editor.canvas.model.screenSize == main.usable, "the canvas shows it in the display's shape")

        // A row of the list.
        let cell = editor.tableView(editor.table, viewFor: nil, row: row(.thirds)) as? NSTableCellView
        expect(cell?.textField?.stringValue == "Thirds" && cell?.imageView?.image != nil, "each row has the layout's name and picture")
        expect(editor.tableView(editor.table, viewFor: nil, row: presets.count) == nil && editor.tableView(editor.table, viewFor: nil, row: -1) == nil,
               "a row that is not there has no view")
        let thumbnail = ZoneEditor.thumbnail(of: .halves, size: CGSize(width: 32, height: 20))
        let thumbnailView = NSImageView(frame: CGRect(x: 0, y: 0, width: 32, height: 20))
        thumbnailView.image = thumbnail
        expect(thumbnail.size == CGSize(width: 32, height: 20) && opacity(of: picture(of: thumbnailView), at: CGPoint(x: 8, y: 10)) > 0,
               "the picture shows the zones")

        // The other display.
        editor.displayPopup.selectItem(at: 1)
        click(editor.displayPopup)
        expect(editor.table.selectedRow == row(.rows) && editor.canvas.model.screenSize == tall.usable,
               "picking the other display shows its layout, in its shape")
        expect(editor.model.screen == tall, "and the editor is on that display")
        editor.table.selectRowIndexes([row(.thirds)], byExtendingSelection: false)
        expect(store.layout(forDisplay: "b", bounds: tall.bounds) == .thirds, "selecting a layout puts it to use on that display")
        expect(store.layout(forDisplay: "a", bounds: main.bounds) == .halves, "and on no other")
        expect(editor.nameField.stringValue == "Thirds", "and shows it")
        editor.displayPopup.selectItem(at: 0)
        click(editor.displayPopup)
        expect(editor.table.selectedRow == row(.halves), "going back shows the first display's again")

        // A copy to edit.
        press(segment: 0)
        expect(store.custom.count == 1 && editor.table.numberOfRows == presets.count + 1 && editor.table.selectedRow == presets.count,
               "the plus button makes a copy and selects it")
        expect(editor.nameField.isEnabled && editor.resetButton.isEnabled && editor.addRemove.isEnabled(forSegment: 1),
               "which can be renamed, started over and deleted")
        expect(editor.canvas.model.editable && editor.hint.stringValue == ZoneEditorModel.customHint, "and edited, as the hint says")

        editor.nameField.stringValue = "Coding "
        editor.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: editor.nameField))
        expect(store.custom.first?.name == "Coding", "typing a name saves it, tidied")
        expect(editor.nameField.stringValue == "Coding ", "and leaves what was typed alone")
        let renamed = editor.tableView(editor.table, viewFor: nil, row: presets.count) as? NSTableCellView
        expect(renamed?.textField?.stringValue == "Coding", "the list follows")

        // The canvas, with the mouse.
        let canvas = editor.canvas
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            var model = canvas.model
            model.viewSize = canvas.bounds.size
            let r = model.screenRect
            return CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height)
        }
        func mouse(_ type: NSEvent.EventType, _ point: CGPoint, shift: Bool = false) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: canvas.convert(point, to: nil), modifierFlags: shift ? .shift : [],
                               timestamp: 0, windowNumber: window.windowNumber, context: nil,
                               eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func modifiers(_ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: 0,
                             windowNumber: window.windowNumber, context: nil, characters: "",
                             charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56)!
        }
        expect(canvas.bounds.width > 300 && canvas.bounds.height > 200, "the canvas has room: \(canvas.bounds)")
        expect(!canvas.acceptsFirstMouse(for: mouse(.leftMouseDown, at(0.5, 0.5))),
               "a click that only brings the editor to the front edits nothing")
        canvas.updateTrackingAreas()
        canvas.updateTrackingAreas()
        expect(canvas.trackingAreas.count == 1, "the canvas follows the mouse, with one tracking area")

        // Hovering previews a split; Shift turns it, by way of the window.
        canvas.mouseMoved(with: mouse(.mouseMoved, at(0.2, 0.4)))
        expect(canvas.model.litZone == 0 && canvas.model.splitLine != nil, "hovering over a zone previews a split")
        if case .split(_, _, let vertical, _) = canvas.model.hover { expect(vertical, "side by side") }
        window.sendEvent(modifiers(.shift))
        if case .split(_, _, let vertical, _) = canvas.model.hover {
            expect(!vertical, "Shift, pressed while the mouse is still, turns the split")
        } else {
            expect(false, "the preview should still be there: \(canvas.model.hover)")
        }
        editor.flagsChanged(with: modifiers([]))
        if case .split(_, _, let vertical, _) = canvas.model.hover { expect(vertical, "and letting go turns it back") }
        let hovering = picture(of: content)
        expect(hovering != nil, "the editor can be drawn with a preview showing")
        canvas.mouseExited(with: mouse(.mouseMoved, at(0.2, 0.4)))
        expect(canvas.model.hover == .none, "the preview goes when the pointer leaves")

        // A Shift-click splits the left half top and bottom.
        canvas.mouseDown(with: mouse(.leftMouseDown, at(0.25, 0.49), shift: true))
        canvas.mouseUp(with: mouse(.leftMouseUp, at(0.25, 0.49), shift: true))
        expect(store.custom.first?.zones.count == 3, "a click splits a zone and saves the layout: \(String(describing: store.custom.first?.zones))")
        expect(canvas.model.zones == store.custom.first?.zones, "and the canvas shows what was saved")

        // Dragging the line between the columns.
        canvas.mouseMoved(with: mouse(.mouseMoved, at(0.5, 0.75)))
        canvas.mouseDown(with: mouse(.leftMouseDown, at(0.5, 0.75)))
        expect(canvas.model.drag != nil, "a line can be picked up")
        expect(picture(of: content) != nil, "the editor can be drawn with a line picked up")
        canvas.mouseDragged(with: mouse(.leftMouseDragged, at(0.26, 0.75)))
        expect(store.custom.first?.zones.contains { abs($0.maxX - 0.25) < 1e-9 } == false, "nothing is saved in the middle of a drag")
        canvas.mouseUp(with: mouse(.leftMouseUp, at(0.26, 0.75)))
        expect(store.custom.first?.zones.contains { abs($0.maxX - 0.25) < 1e-9 } == true,
               "letting go saves the line where it snapped to: \(String(describing: store.custom.first?.zones))")

        // The pointer turns into arrows over the lines.
        window.resetCursorRects()
        expect(!canvas.model.cursorRects.isEmpty, "there are lines for the pointer to change over")

        // A right-click.
        let menu = canvas.menu(for: mouse(.rightMouseDown, at(0.75, 0.5)))
        expect(menu?.items.map(\.title) == ["Delete Zone"] || menu?.items.last?.title == "Delete Zone",
               "a right-click offers to delete the zone: \(String(describing: menu?.items.map(\.title)))")
        expect(canvas.menu(for: mouse(.rightMouseDown, CGPoint(x: 1, y: 1))) == nil, "off the display there is no menu")
        let zonesBefore = store.custom.first?.zones.count ?? 0
        let wholeMenu = canvas.menu(for: mouse(.rightMouseDown, at(0.75, 0.5)))
        let delete = wholeMenu?.items.last
        _ = delete?.target?.perform(delete?.action, with: delete)
        expect(store.custom.first?.zones.count == zonesBefore - 1, "choosing it deletes the zone and saves")

        // Merging, with the separator that sets deleting apart.
        click(editor.resetButton)
        expect(store.custom.first?.zones == [CGRect(x: 0, y: 0, width: 1, height: 1)] && canvas.model.zones.count == 1,
               "the reset button starts over from one zone")
        canvas.mouseDown(with: mouse(.leftMouseDown, at(0.5, 0.5)))
        canvas.mouseUp(with: mouse(.leftMouseUp, at(0.5, 0.5)))
        expect(store.custom.first?.zones == ZoneLayout.halves.zones, "a click in the middle makes halves")

        // A line picked up, and another display chosen before it is let go.
        canvas.mouseMoved(with: mouse(.mouseMoved, at(0.5, 0.5)))
        canvas.mouseDown(with: mouse(.leftMouseDown, at(0.5, 0.5)))
        expect(canvas.model.drag != nil, "the line between the halves is picked up")
        editor.displayPopup.selectItem(at: 1)
        click(editor.displayPopup)
        expect(canvas.model.drag == nil && canvas.model.zones == ZoneLayout.thirds.zones, "showing the other display's layout drops it")
        canvas.mouseDragged(with: mouse(.leftMouseDragged, at(0.3, 0.5)))
        canvas.mouseUp(with: mouse(.leftMouseUp, at(0.3, 0.5)))
        expect(store.custom.first?.zones == ZoneLayout.halves.zones && canvas.model.zones == ZoneLayout.thirds.zones
                && store.layout(forDisplay: "b", bounds: tall.bounds) == .thirds,
               "and letting go of it then moves nothing, in either layout")
        editor.displayPopup.selectItem(at: 0)
        click(editor.displayPopup)
        expect(canvas.model.zones == ZoneLayout.halves.zones, "the first display's layout is as it was")
        let mergeMenu = canvas.menu(for: mouse(.rightMouseDown, at(0.25, 0.5)))
        expect(mergeMenu?.items.map(\.title) == ["Merge with Zone on the Right", "", "Delete Zone"]
                && mergeMenu?.items[1].isSeparatorItem == true,
               "merging is offered first, deleting apart: \(String(describing: mergeMenu?.items.map(\.title)))")

        // A menu left open while another layout is shown does nothing to it.
        let stale = mergeMenu?.items.first
        editor.displayPopup.selectItem(at: 1)
        click(editor.displayPopup)
        _ = stale?.target?.perform(stale?.action, with: stale)
        expect(store.custom.first?.zones == ZoneLayout.halves.zones && canvas.model.zones == ZoneLayout.thirds.zones,
               "a choice from a menu opened on another layout does nothing")
        expect(canvas.menu(for: mouse(.rightMouseDown, at(0.25, 0.5))) == nil, "a preset has no menu")
        editor.displayPopup.selectItem(at: 0)
        click(editor.displayPopup)
        let fresh = canvas.menu(for: mouse(.rightMouseDown, at(0.25, 0.5)))?.items.first
        _ = fresh?.target?.perform(fresh?.action, with: fresh)
        expect(store.custom.first?.zones == [CGRect(x: 0, y: 0, width: 1, height: 1)], "choosing to merge merges, and saves")

        // Drawn, light and dark, with nothing and with zones.
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: name)
            let drawn = picture(of: content)
            let middle = canvas.convert(at(0.5, 0.5), to: content)
            // The picture counts from the top, the window's content from the bottom.
            let fromTop = CGPoint(x: middle.x, y: content.bounds.height - middle.y)
            expect(opacity(of: drawn, at: fromTop) > 0, "the editor draws its canvas (\(name.rawValue))")
        }
        let last = canvas.menu(for: mouse(.rightMouseDown, at(0.5, 0.5)))?.items.last
        _ = last?.target?.perform(last?.action, with: last)
        expect(store.custom.first?.zones.isEmpty == true, "the last zone can be deleted too")
        expect(picture(of: content) != nil, "and the editor draws a layout with no zones")
        // On a display too narrow for the words that say so, they are left out.
        editor.displayPopup.selectItem(at: 1)
        click(editor.displayPopup)
        editor.table.selectRowIndexes([presets.count], byExtendingSelection: false)
        expect(editor.canvas.model.zones.isEmpty && editor.canvas.model.editable, "the other display can use the empty layout too")
        expect(picture(of: content) != nil, "and the editor draws it in that display's shape")
        // A zone too small for its number is drawn without one.
        if var thin = store.custom.first {
            thin.zones = [CGRect(x: 0, y: 0, width: 1, height: 0.05), CGRect(x: 0, y: 0.05, width: 0.05, height: 0.95),
                          CGRect(x: 0.05, y: 0.05, width: 0.95, height: 0.95)]
            store.update(thin)
        }
        expect(editor.canvas.model.zones.count == 3, "a change made elsewhere to the layout on show is shown at once")
        editor.load(display: "a")
        expect(editor.canvas.model.zones.count == 3, "as it is on the other display that uses it")
        expect(picture(of: content) != nil, "and the editor draws zones too small to number")

        // A layout chosen for the display from the menu while the editor is
        // open. The editor shows it, and what is then done in the editor is
        // done to it, and to no other.
        let mine = store.custom[0]
        let second = store.duplicate(.halves)!
        expect(editor.table.numberOfRows == presets.count + 2 && editor.table.selectedRow == presets.count,
               "a layout made elsewhere joins the list, and the display's own stays selected")
        store.choose(second.id, forDisplay: "a")
        expect(editor.table.selectedRow == presets.count + 1 && editor.nameField.stringValue == second.name
                && canvas.model.zones == ZoneLayout.halves.zones,
               "a layout chosen elsewhere for the display on show is shown at once: \(editor.nameField.stringValue)")
        canvas.mouseDown(with: mouse(.leftMouseDown, at(0.25, 0.5)))
        canvas.mouseUp(with: mouse(.leftMouseUp, at(0.25, 0.5)))
        expect(store.custom[0] == mine && store.custom[1].zones.count == 3,
               "a click on the canvas then splits a zone of that layout, and of no other")
        editor.nameField.stringValue = "Second"
        editor.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: editor.nameField))
        expect(store.custom[0] == mine && store.custom[1].name == "Second", "and a name typed then names it")
        store.choose(ZoneLayout.thirds.id, forDisplay: "b")
        expect(editor.table.selectedRow == presets.count + 1 && editor.nameField.stringValue == "Second",
               "a layout chosen for another display changes nothing here")
        store.delete(id: second.id)
        expect(editor.table.numberOfRows == presets.count + 1 && editor.table.selectedRow == row(.halves) && !editor.nameField.isEnabled,
               "deleted elsewhere, it leaves the list, and the display's suggested layout is shown")
        store.choose(mine.id, forDisplay: "a")
        expect(editor.table.selectedRow == presets.count && editor.nameField.isEnabled, "and the first layout, chosen again, is shown again")

        // Deleting the layout.
        press(segment: 1)
        expect(store.custom.isEmpty && editor.table.numberOfRows == presets.count, "the minus button deletes the layout")
        expect(editor.table.selectedRow == row(.halves) && !editor.nameField.isEnabled, "and the display goes back to the suggested one")

        // No room for another layout.
        while store.canAdd { _ = store.duplicate(.halves) }
        expect(editor.table.numberOfRows == presets.count + ZoneLayoutStore.mostLayouts && !editor.addRemove.isEnabled(forSegment: 0),
               "with as many layouts made as there is room for, the plus button is off")
        press(segment: 0)
        expect(store.custom.count == ZoneLayoutStore.mostLayouts, "and does nothing")
        for layout in store.custom { store.delete(id: layout.id) }
        expect(editor.table.numberOfRows == presets.count && editor.addRemove.isEnabled(forSegment: 0), "until there is room again")

        // The displays change.
        connected = [tall]
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        expect(editor.displayPopup.numberOfItems == 1 && !editor.displayPopup.isEnabled && editor.model.screen == tall,
               "a display that is unplugged leaves the list")
        canvas.mouseMoved(with: mouse(.mouseMoved, at(0.5, 0.5)))
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        expect(editor.displayPopup.numberOfItems == 1, "word that nothing changed changes nothing")
        connected = []
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        expect(editor.displayPopup.numberOfItems == 0 && editor.nameField.stringValue.isEmpty,
               "with no display left there is nothing to name")
        expect(!editor.addRemove.isEnabled(forSegment: 0) && editor.canvas.model.zones.isEmpty, "or to copy or draw")
        expect(picture(of: content) != nil, "and the editor still draws")
        expect(!window.isVisible, "the editor's window was never shown")
    }

    // MARK: The window that asks for access

    do {
        let setup = SetupWindow()
        expect(SetupWindow(coder: NSCoder()) == nil, "the window is not made from an archive")
        var presses = 0
        setup.onButton = { presses += 1 }
        guard let window = setup.window, let content = window.contentView else {
            expect(false, "the window that asks for access should have a window")
            return
        }
        expect(window.title == "Doc Lock" && window.styleMask.contains(.closable) && !window.styleMask.contains(.resizable),
               "it can be closed and not resized")
        expect(!window.isReleasedWhenClosed, "and opened again after it is closed")
        expect(!window.isRestorable, "macOS is not to bring it back at the next start, nor keep a picture of it")

        let needed = SetupModel.content(trusted: false, tapFailed: false)
        setup.show(needed)
        expect(setup.shown.heading == needed.heading && setup.shown.button == needed.button, "it says what it is given to say")
        expect(setup.shown.body == needed.body.joined(separator: "\n\n"), "paragraph by paragraph")
        let asking = window.contentRect(forFrameRect: window.frame).size
        expect(asking.width == SetupWindow.textWidth + 48, "it is as wide as its words and their margins: \(asking.width)")
        expect(asking.height > 150, "and tall enough for them: \(asking.height)")
        expect(opacity(of: picture(of: content), at: CGPoint(x: 30, y: 30)) >= 0, "and it draws")

        let buttons = content.subviews.compactMap { $0 as? NSButton }
        expect(buttons.count == 1 && buttons.first?.title == "Open Accessibility Settings…" && buttons.first?.keyEquivalent == "\r",
               "its one button is the one Return presses")
        if let button = buttons.first { _ = button.sendAction(button.action, to: button.target) }
        expect(presses == 1, "pressing it is passed on")

        setup.show(SetupModel.content(trusted: true, tapFailed: false))
        expect(setup.shown.heading == "Doc Lock is ready" && setup.shown.button == "Done", "what it says can change while it is open")
        expect(window.contentRect(forFrameRect: window.frame).height < asking.height, "and it shrinks to fit when there is less to say")
        expect(!window.isVisible, "the window was never shown")

        let silent = SetupWindow()
        silent.show(needed)
        if let button = silent.window?.contentView?.subviews.compactMap({ $0 as? NSButton }).first {
            _ = button.sendAction(button.action, to: button.target)
        }
        expect(presses == 1, "a window with nobody listening does nothing")
    }

    // MARK: The window about updates

    do {
        let updates = UpdateWindow()
        expect(UpdateWindow(coder: NSCoder()) == nil, "the window about updates is not made from an archive")
        var actions: [UpdateAction] = []
        var closes = 0
        updates.onAction = { actions.append($0) }
        updates.onClose = { closes += 1 }
        guard let window = updates.window, let content = window.contentView, let two = Version("2.1") else {
            expect(false, "the window about updates should have a window")
            return
        }
        expect(window.title == "Doc Lock" && window.styleMask.contains(.closable) && !window.styleMask.contains(.resizable),
               "it can be closed and not resized")
        expect(!window.isReleasedWhenClosed, "and opened again after it is closed")
        expect(!window.isRestorable, "macOS is not to bring it back at the next start, nor keep a picture of it")

        updates.show(UpdateContent.available(two, current: "2.0", notes: "## New\n\n- One\nMore", installs: true, obstacle: nil))
        expect(updates.shown.heading == "Doc Lock 2.1 is available" && updates.shown.detail == "You have version 2.0." && !updates.shown.busy,
               "it says what it is given to say: \(updates.shown)")
        expect(updates.shown.notes == "New\n\n•\tOne\nMore", "with what is new set out line by line: \(updates.shown.notes.debugDescription)")
        expect(updates.shown.buttons == ["Update Now", "Not Now"], "and the buttons it is given: \(updates.shown.buttons)")
        func textView(in view: NSView) -> NSTextView? {
            (view as? NSTextView) ?? view.subviews.lazy.compactMap { textView(in: $0) }.first
        }
        let set = textView(in: content)
        expect((set?.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont) == NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
            && (set?.textStorage?.attribute(.font, at: 7, effectiveRange: nil) as? NSFont) == NSFont.systemFont(ofSize: NSFont.systemFontSize),
               "its heading in bold, as the window sets it out, and the rest not")
        expect(set?.isEditable == false && set?.isSelectable == true && set?.isAutomaticLinkDetectionEnabled == false && set?.importsGraphics == false,
               "which can be selected, and not changed, added to or followed anywhere")
        let offered = updates.buttonViews
        expect(offered.first?.keyEquivalent == "\r" && offered.last?.keyEquivalent == "", "the first of which is the one Return presses")
        /// Where a view is in the window.
        func place(of view: NSView?) -> CGRect { view.map { $0.convert($0.bounds, to: content) } ?? .null }
        let first = place(of: offered.first)
        let second = place(of: offered.last)
        expect(abs(first.maxX - (content.bounds.maxX - 24)) < 1, "which stands at the right of the window, as in a dialog: \(first)")
        expect(second.maxX <= first.minX - 8 && second.minX > content.bounds.midX, "with the other at its left, and not at the far side: \(second)")
        expect(abs(first.midY - second.midY) < 1 && first.width > 40 && second.width > 40, "in one row, each as wide as its words")
        offered.forEach { _ = $0.sendAction($0.action, to: $0.target) }
        expect(actions == [.install, .close], "pressing a button is passed on as what it does: \(actions)")
        let offering = window.contentRect(forFrameRect: window.frame).size
        expect(offering.width == UpdateWindow.textWidth + 48, "it is as wide as its words and their margins: \(offering.width)")
        expect(offering.height > UpdateWindow.notesHeight + 100, "and tall enough for what is new: \(offering.height)")
        expect(opacity(of: picture(of: content), at: CGPoint(x: 30, y: 30)) >= 0, "and it draws")

        // How what is new is set out.
        let size = NSFont.systemFontSize
        let lines = [NotesLine(kind: .heading, text: "New"), NotesLine(kind: .space, text: ""), NotesLine(kind: .item, text: "One"),
                     NotesLine(kind: .text, text: "More")]
        let text = UpdateWindow.text(of: lines)
        func font(at index: Int) -> NSFont? { text.attribute(.font, at: index, effectiveRange: nil) as? NSFont }
        func paragraph(at index: Int) -> NSParagraphStyle? { text.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle }
        expect(text.string == "New\n\n•\tOne\nMore" && UpdateWindow.text(of: []).length == 0, "each line on a line of its own")
        expect(font(at: 0) == NSFont.boldSystemFont(ofSize: size) && font(at: 6) == NSFont.systemFont(ofSize: size)
            && font(at: 12) == NSFont.systemFont(ofSize: size), "headings in bold and the rest not")
        expect(paragraph(at: 6)?.headIndent == UpdateWindow.itemIndent && paragraph(at: 6)?.tabStops.first?.location == UpdateWindow.itemIndent
            && paragraph(at: 0) == nil && paragraph(at: 12) == nil, "and the words of a list standing in from its dots")
        expect((text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor) == NSColor.labelColor
            && text.attribute(.link, at: 6, effectiveRange: nil) == nil, "in the colour of the window's other words, and with nothing to follow")

        updates.show(UpdateContent.working(.installing(two)) ?? UpdateContent.notes("", of: two))
        expect(updates.shown.heading == "Updating Doc Lock" && updates.shown.detail == "Checking version 2.1 and putting it in place…"
            && updates.shown.busy && updates.shown.buttons.isEmpty && updates.shown.notes.isEmpty,
               "what it says can change while it is open, to something with no buttons and nothing new to show: \(updates.shown)")
        let working = window.contentRect(forFrameRect: window.frame).size
        expect(working.height < offering.height - UpdateWindow.notesHeight, "and it shrinks to fit: \(working.height)")
        updates.show(UpdateContent.working(.looking) ?? UpdateContent.notes("", of: two))
        expect(updates.shown.buttons == ["Cancel"] && updates.shown.busy, "or to something that can be called off")
        func views<T: NSView>(_ kind: T.Type, in view: NSView) -> [T] {
            ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(kind, in: $0) }
        }
        let spinner = place(of: views(NSProgressIndicator.self, in: content).first)
        let words = place(of: views(NSTextField.self, in: content).first { $0.stringValue == updates.shown.detail })
        expect(spinner.minX == 24 && words.minX >= spinner.maxX && abs(spinner.midY - words.midY) < 2,
               "what is going on is said beside the spinner: \(spinner) \(words)")
        expect(abs(place(of: updates.buttonViews.first).maxX - (content.bounds.maxX - 24)) < 1, "a button by itself stands at the right too")
        func seen(_ buttons: [NSButton]) -> [String] { buttons.filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.title) }
        expect(updates.buttonViews.first === offered.first && seen(views(NSButton.self, in: content)) == ["Cancel"],
               "it is the button there was before, saying something else, and the other is not to be seen: \(views(NSButton.self, in: content).map(\.title))")
        if let gone = offered.last { _ = gone.sendAction(gone.action, to: gone.target) }
        expect(actions.count == 2, "a button that is no longer shown does nothing if it is pressed all the same")
        updates.buttonViews.forEach { _ = $0.sendAction($0.action, to: $0.target) }
        expect(actions.last == .cancel && actions.count == 3, "which that button does")

        updates.show(UpdateContent.updated(to: two, hasNotes: true))
        expect(updates.shown.heading == "Doc Lock was updated" && updates.shown.detail == "Version 2.1 is now installed." && !updates.shown.busy
            && updates.shown.buttons == ["Close", "Release Notes"], "after an update it says so: \(updates.shown)")
        let said = place(of: views(NSTextField.self, in: content).first { $0.stringValue == updates.shown.detail })
        let title = place(of: views(NSTextField.self, in: content).first { $0.stringValue == updates.shown.heading })
        expect(said.minX == title.minX && said.minX < 26 && Set(seen(views(NSButton.self, in: content))) == ["Close", "Release Notes"],
               "with its words under its heading where no spinner is, and only the buttons it now has: \(said) \(title)")
        expect(updates.buttonViews.last === offered.last && abs(place(of: offered.first).maxX - (content.bounds.maxX - 24)) < 1
            && place(of: offered.last).maxX <= place(of: offered.first).minX - 8,
               "the second button is back at the left of the first, which is still the one at the far right")
        if let notes = updates.buttonViews.last { _ = notes.sendAction(notes.action, to: notes.target) }
        expect(actions.last == .showNotes && actions.count == 4, "and its second button shows what is new")
        updates.show(UpdateContent.notes("Faster", of: two))
        expect(updates.shown.heading == "What’s New in Doc Lock 2.1" && updates.shown.detail.isEmpty && updates.shown.notes == "Faster"
            && updates.shown.buttons == ["Close"], "which has no words of its own above it: \(updates.shown)")

        window.close()
        expect(closes == 1, "closing the window is passed on too")
        expect(!window.isVisible, "the window was never shown")

        let silent = UpdateWindow()
        silent.show(UpdateContent.updated(to: two, hasNotes: false))
        silent.buttonViews.forEach { _ = $0.sendAction($0.action, to: $0.target) }
        silent.window?.close()
        expect(actions.count == 4 && closes == 1, "a window with nobody listening does nothing")
    }

    // MARK: The Settings window

    do {
        let left = sideBySide["left"], right = sideBySide["right"]
        let calculator = ExcludedApp(id: "com.example.calculator", name: "Calculator")
        let chess = ExcludedApp(id: "com.example.chess", name: "Chess")
        let editor = ExcludedApp(id: "com.example.editor", name: "Editor")
        let thisCopy = AboutContent(version: "2.0", build: "3", copyright: "Copyright © 2026 Byte Alliance")
        func content(login: Bool = false, updates: Bool = true, frequency: UpdateFrequency = .never, lock: Bool = true,
                     displays: [Display] = [left, right], chosen: String? = "uuid-1", disconnected: String? = nil,
                     dock: String? = "uuid-1", edge: DockEdge = .bottom, status: String = "Dock is locked to “left”",
                     snap: Bool = true, modifier: SnapModifier = .shift, otherButton: Bool = false, pointerOnly: Bool = false,
                     restores: Bool = true, putsBack: Bool = true, excluded: [ExcludedApp] = [], running: [ExcludedApp] = [],
                     layouts: [ZoneLayout] = ZoneLayout.presets, ids: [String: String] = ["uuid-1": "halves", "uuid-2": "thirds"],
                     spacing: ZoneSpacing = .none, about: AboutContent = thisCopy) -> SettingsContent {
            SettingsContent(launchAtLogin: login, offersUpdates: updates, updateFrequency: frequency, lockEnabled: lock,
                            displays: displays, chosenUUID: chosen, disconnectedName: disconnected, dockUUID: dock, dockEdge: edge,
                            statusText: status, snapEnabled: snap, snapModifier: modifier, otherButtonToggles: otherButton,
                            pointerDisplayOnly: pointerOnly, restoresSize: restores, putsWindowsBack: putsBack, excluded: excluded,
                            runningApps: running, layouts: layouts, layoutIDs: ids, spacing: spacing, about: about)
        }
        func all<T: NSView>(_ kind: T.Type, in view: NSView) -> [T] {
            ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { all(kind, in: $0) }
        }
        let click = { (control: NSControl) in _ = control.sendAction(control.action, to: control.target) }
        /// Chooses a line of a list, as picking it from the open list does.
        let choose = { (item: NSMenuItem?) in _ = item?.target?.perform(item?.action, with: item) }
        /// Clicks on a picture of the displays: the button goes down at one
        /// point of it and comes up at another.
        func point(at map: DisplayMapView, down: CGPoint, up: CGPoint) {
            func mouse(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: map.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                   windowNumber: map.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1,
                                   pressure: 1)!
            }
            map.mouseDown(with: mouse(.leftMouseDown, down))
            map.mouseUp(with: mouse(.leftMouseUp, up))
        }

        var asked: [Command] = []
        var looks = 0
        var offered: [NSMenu] = []
        var besides: [NSView] = []
        var icons: [String] = []
        let settings = SettingsWindow(icon: { id in
            icons.append(id)
            return NSImage(size: NSSize(width: 18, height: 18))
        }, popUp: { menu, view in
            offered.append(menu)
            besides.append(view)
        })
        expect(SettingsWindow(coder: NSCoder()) == nil, "the Settings window is not made from an archive")
        settings.onCommand = { asked.append($0) }
        settings.onLook = { looks += 1 }
        guard let window = settings.window, let frame = window.contentView?.superview else {
            expect(false, "the Settings window should have a window")
            return
        }
        /// Clicks the plus or the minus under the list of apps. See the
        /// zone editor's, above, for why the control is changed for it.
        func press(segment: Int, of settings: SettingsWindow) {
            settings.addRemove.trackingMode = .selectOne
            settings.addRemove.selectedSegment = segment
            click(settings.addRemove)
            settings.addRemove.trackingMode = .momentary
        }
        func size() -> CGSize { window.contentRect(forFrameRect: window.frame).size }
        /// What the pane on show says, in the words that can be seen.
        func words() -> [String] { all(NSTextField.self, in: frame).filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.stringValue) }

        expect(window.styleMask.contains(.closable) && window.styleMask.contains(.miniaturizable) && !window.styleMask.contains(.resizable),
               "it can be closed and put away, and not resized")
        expect(!window.isReleasedWhenClosed, "and opened again after it is closed")
        expect(!window.isRestorable, "macOS is not to bring it back at the next start, nor keep a picture of it")
        expect(window.toolbarStyle == .preference
            && window.toolbar?.items.map(\.label) == ["General", "Dock", "Snapping", "Zones", "About"],
               "its panes are switched between in its toolbar, the one about Doc Lock itself at the far right: "
                + String(describing: window.toolbar?.items.map(\.label)))
        expect(settings.pane == .general && window.title == "General", "it opens at the first of them, and is called what that is called")
        expect(settings.shown == nil, "and shows nothing until it is given something to show")

        // Before anything is shown there is nothing to add or take away.
        press(segment: 0, of: settings)
        expect(looks == 1 && offered.count == 1 && offered.last?.items.isEmpty == true && besides.last === settings.addRemove,
               "the plus button looks at what is open and opens a menu beside itself, which is empty before anything is known")
        press(segment: 1, of: settings)
        expect(asked.isEmpty, "and the minus button takes nothing away")
        expect(settings.aboutText.string.isEmpty && settings.aboutVersion.stringValue.isEmpty, "nor is anything said about Doc Lock yet")
        expect(settings.updateFrequencyPopup.numberOfItems == 0 && settings.gapValue.stringValue.isEmpty && settings.marginValue.stringValue.isEmpty,
               "or about how often it looks for a newer one, or how much space it leaves")
        expect(settings.textView(settings.aboutText, clickedOnLink: AboutPlace.support.url, at: 0) && asked.isEmpty,
               "so there is nowhere for a link to lead")

        // MARK: General

        let usual = content()
        settings.show(usual)
        expect(settings.shown == usual, "it shows what it is given")
        expect(settings.launchAtLoginCheck.state == .off, "what is off is shown as off")
        let often = settings.updateFrequencyPopup
        expect(!often.isHiddenOrHasHiddenAncestor, "where there is somewhere to ask, how often to look for updates can be chosen")
        expect(often.itemTitles == ["Daily", "Weekly", "Monthly", "Never"] && often.indexOfSelectedItem == 3,
               "from daily to never, which is what it is to begin with: \(often.itemTitles)")
        expect(words().contains("Updates:") && words().contains { $0.hasPrefix("How often Doc Lock looks for a newer version.") },
               "it is called what it is about, and says under it what it does")
        let general = size()
        expect(general.width == SettingsWindow.width, "the window is as wide as it is meant to be: \(general.width)")
        expect(general.height > 150 && general.height < 320, "and as tall as its first pane needs: \(general.height)")
        expect(opacity(of: picture(of: frame), at: CGPoint(x: 320, y: 100)) > 0, "and it draws")

        settings.show(content(login: true, frequency: .weekly))
        expect(settings.launchAtLoginCheck.state == .on, "and what is on as on")
        expect(often.indexOfSelectedItem == 1 && often.titleOfSelectedItem == "Weekly", "how often it looks shows in its list")
        settings.launchAtLoginCheck.state = .off
        often.selectItem(at: 0)
        settings.show(content(login: true, frequency: .weekly))
        expect(settings.launchAtLoginCheck.state == .on && often.indexOfSelectedItem == 1,
               "a switch that was clicked says what is so, whether or not the click came to anything, and so does a list")
        expect(size() == general, "showing the same again changes nothing about the window")

        settings.show(content(updates: false))
        expect(often.isHiddenOrHasHiddenAncestor, "with nowhere to ask, there is no choosing how often to")
        expect(!words().contains("Updates:") && !words().contains { $0.hasPrefix("How often") }, "nor anything said about it")
        expect(size().height < general.height - 30 && size().width == general.width, "and the pane is shorter by that: \(size().height)")
        settings.show(usual)
        expect(size() == general && !often.isHiddenOrHasHiddenAncestor, "which it gets back")

        // How often to look for a newer version: each line asks for what
        // it says, and what is chosen then shows, in the list there was.
        let lines = often.menu
        for (index, frequency) in UpdateFrequency.allCases.enumerated() {
            choose(lines?.items[index])
            expect(asked.last == .setUpdateFrequency(frequency) && asked.count == index + 1,
                   "“\(frequency.title)” asks for that: \(String(describing: asked.last))")
            settings.show(content(frequency: frequency))
            expect(often.indexOfSelectedItem == index && often.titleOfSelectedItem == frequency.title && often.menu === lines && size() == general,
                   "and then shows as chosen, with nothing else about the window changed")
        }
        settings.show(usual)
        asked = []

        // Each button asks for one thing.
        let buttons: [(NSButton, Command)] = [
            (settings.launchAtLoginCheck, .toggleLaunchAtLogin),
            (settings.copyDiagnosticsButton, .copyDiagnostics), (settings.lockCheck, .toggleLock), (settings.snapCheck, .toggleSnap),
            (settings.otherButtonCheck, .toggleOtherButton), (settings.everyDisplayRadio, .showZonesOnPointerDisplayOnly(false)),
            (settings.pointerDisplayRadio, .showZonesOnPointerDisplayOnly(true)), (settings.restoreSizeCheck, .toggleRestoreSize),
            (settings.putBackCheck, .togglePutBack), (settings.editZonesButton, .editZones),
        ]
        for (button, command) in buttons {
            click(button)
            expect(asked.last == command, "“\(button.title)” asks for what it says: \(String(describing: asked.last))")
        }
        expect(asked.count == buttons.count, "and for nothing else")
        expect(Set(buttons.map { $0.0.title }).count == buttons.count && buttons.allSatisfy { !$0.0.title.isEmpty }, "each says something of its own")
        asked = []

        // MARK: The panes

        let corner = CGPoint(x: window.frame.minX, y: window.frame.maxY)
        var heights: [SettingsPane: CGFloat] = [.general: general.height]
        for pane in [SettingsPane.dock, .snapping, .zones, .about] {
            settings.select(pane)
            expect(settings.pane == pane && window.title == pane.title, "switching to a pane shows it, and names the window for it: \(window.title)")
            expect(size().width == general.width, "every pane is as wide as the others: \(size().width)")
            expect(CGPoint(x: window.frame.minX, y: window.frame.maxY) == corner, "and the window's top left corner stays where it is")
            expect(opacity(of: picture(of: frame), at: CGPoint(x: 320, y: 100)) > 0, "and it draws")
            heights[pane] = size().height
        }
        expect(Set(heights.values).count == 5 && heights.values.allSatisfy { $0 > 150 }, "each is as tall as it needs to be: \(heights)")
        expect((heights[.snapping] ?? 0) > (heights[.general] ?? 0) + 100, "which for the pane with most in it is a good deal more")
        settings.select(.zones)
        expect(settings.pane == .zones && size().height == heights[.zones], "switching to the pane on show changes nothing")

        // MARK: The Dock pane

        settings.select(.dock)
        expect(settings.lockCheck.state == .on, "the lock is shown as on")
        expect(settings.dockPopup.itemTitles == ["left (Main)", "right"] && settings.dockPopup.indexOfSelectedItem == 0,
               "the displays are listed, with the chosen one showing: \(settings.dockPopup.itemTitles)")
        expect(settings.dockHint.stringValue == "Click a display to keep the Dock there." && !settings.dockHint.isHiddenOrHasHiddenAncestor,
               "the picture says how it is used")
        expect(settings.dockStatus.stringValue == "Dock is locked to “left”", "and how things stand is said as the menu says it")
        expect(settings.map.shown == usual && settings.map.frame.size == SettingsContent.mapSize, "the picture is of the same displays")
        choose(settings.dockPopup.menu?.items[1])
        expect(asked == [.keepDock(onDisplay: "uuid-2")], "choosing a display from the list asks for the Dock to be kept there: \(asked)")

        // A list is left as it is while what it lists is the same.
        let listed = settings.dockPopup.menu
        settings.show(content(lock: false, status: "Dock is not locked"))
        expect(settings.dockPopup.menu === listed && settings.lockCheck.state == .off && settings.dockStatus.stringValue == "Dock is not locked",
               "a list is not made again for a change elsewhere")
        settings.show(content(chosen: "uuid-2"))
        expect(settings.dockPopup.menu === listed && settings.dockPopup.indexOfSelectedItem == 1, "nor for another choice from it")
        settings.show(content(chosen: nil))
        expect(settings.dockPopup.indexOfSelectedItem == -1, "with no display chosen none shows")
        let away = content(chosen: nil, disconnected: "Studio", dock: "uuid-2", status: "“Studio” is disconnected. Holding the Dock on “right”")
        settings.show(away)
        expect(settings.dockPopup.menu !== listed && settings.dockPopup.itemTitles == ["left (Main)", "right", "Studio (Disconnected)"],
               "a chosen display that is unplugged joins the list: \(settings.dockPopup.itemTitles)")
        expect(settings.dockPopup.indexOfSelectedItem == 2 && settings.dockPopup.menu?.items.last?.isEnabled == false,
               "as the one that shows, and cannot be chosen")
        expect(settings.dockStatus.stringValue == away.statusText, "and the window says where the Dock is held meanwhile")
        let old = listed?.items[1]
        choose(old)
        expect(asked.last == .keepDock(onDisplay: "uuid-2") && asked.count == 2,
               "a line of a list that has since been made again still asks for what it said")
        expect(opacity(of: picture(of: frame), at: CGPoint(x: 320, y: 100)) > 0, "and the pane draws with a display standing in")

        // One display: nothing to choose between.
        let single = content(displays: [left])
        settings.show(single)
        expect(settings.dockPopup.itemTitles == ["left (Main)"] && settings.dockHint.isHiddenOrHasHiddenAncestor && settings.dockHint.stringValue.isEmpty,
               "with one display the picture has nothing to say")
        expect(size().height < (heights[.dock] ?? 0), "and the pane is shorter by that")
        settings.show(usual)
        expect(size().height == heights[.dock] && !settings.dockHint.isHiddenOrHasHiddenAncestor, "which it gets back")

        // The picture, clicked.
        asked = []
        let map = settings.map
        let tiles = usual.tiles(in: map.bounds.size)
        let onLeft = CGPoint(x: tiles[0].frame.midX, y: tiles[0].frame.midY)
        let onRight = CGPoint(x: tiles[1].frame.midX, y: tiles[1].frame.midY)
        let onNothing = CGPoint(x: 8, y: 8)
        expect(map.isFlipped && map.intrinsicContentSize == SettingsContent.mapSize && tiles.count == 2, "the picture is measured from its top left")
        point(at: map, down: onRight, up: onRight)
        expect(asked == [.keepDock(onDisplay: "uuid-2")], "a click on a display in the picture asks for the Dock to be kept there: \(asked)")
        point(at: map, down: onLeft, up: onLeft)
        expect(asked.last == .keepDock(onDisplay: "uuid-1") && asked.count == 2, "the chosen one too, which brings a Dock that got away back to it")
        point(at: map, down: onLeft, up: onRight)
        point(at: map, down: onNothing, up: onRight)
        point(at: map, down: onRight, up: onNothing)
        point(at: map, down: onNothing, up: onNothing)
        expect(asked.count == 2, "a click is one that goes down and comes up on the same display: \(asked)")
        map.mouseUp(with: NSEvent.mouseEvent(with: .leftMouseUp, location: map.convert(onRight, to: nil), modifierFlags: [], timestamp: 0,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
        expect(asked.count == 2, "a button that comes up without having gone down there is no click")

        // MARK: The picture of the displays

        // Where the Dock is drawn on a display.
        let square = CGRect(x: 100, y: 50, width: 200, height: 100)
        expect(DisplayMapView.dock(in: square, at: .bottom) == CGRect(x: 158, y: 138, width: 84, height: 7),
               "a Dock at the bottom is drawn along the middle of the bottom: \(DisplayMapView.dock(in: square, at: .bottom))")
        expect(DisplayMapView.dock(in: square, at: .left) == CGRect(x: 105, y: 79, width: 7, height: 42),
               "one at the left down the middle of the left: \(DisplayMapView.dock(in: square, at: .left))")
        expect(DisplayMapView.dock(in: square, at: .right) == CGRect(x: 288, y: 79, width: 7, height: 42),
               "and one at the right down the middle of the right: \(DisplayMapView.dock(in: square, at: .right))")
        expect(DisplayMapView.dockThickness == 7 && DisplayMapView.dockGap == 5 && DisplayMapView.dockShare == 0.42,
               "as thick, as far from the edge and as long as it is meant to be")

        // A picture by itself, with nobody listening. It is put in a window
        // of its own for the clicks to be measured in.
        let lone = DisplayMapView(frame: CGRect(origin: .zero, size: SettingsContent.mapSize))
        let host = NSWindow(contentRect: CGRect(origin: .zero, size: SettingsContent.mapSize), styleMask: [.borderless],
                            backing: .buffered, defer: true)
        host.isReleasedWhenClosed = false
        host.contentView?.addSubview(lone)
        let body = CGPoint(x: 60, y: 90), other = CGPoint(x: 300, y: 90), well = CGPoint(x: 20, y: 20)
        let empty = opacity(of: picture(of: lone), at: body)
        expect(empty >= 0 && empty < 0.15 && abs(opacity(of: picture(of: lone), at: well) - empty) < 0.01,
               "before anything is known the picture is empty: \(empty)")
        // Nobody is listening to this one. A click on it comes to nothing,
        // before it shows anything and after.
        point(at: lone, down: body, up: body)
        lone.shown = usual
        point(at: lone, down: body, up: body)
        var drawn = picture(of: lone)
        expect(opacity(of: drawn, at: body) > 0.95, "the chosen display is filled in: \(opacity(of: drawn, at: body))")
        expect(opacity(of: drawn, at: other) > 0.15 && opacity(of: drawn, at: other) < 0.5, "another is fainter: \(opacity(of: drawn, at: other))")
        expect(opacity(of: drawn, at: well) < 0.15, "and around them there is nothing: \(opacity(of: drawn, at: well))")

        // The main display has its menu bar, and the Dock is where it is.
        let strip = CGPoint(x: 112, y: 41), atLeftEdge = CGPoint(x: 55.5, y: 75)
        lone.shown = content(chosen: "uuid-2", dock: nil)
        drawn = picture(of: lone)
        let faint = opacity(of: drawn, at: body)
        expect(faint > 0.15 && faint < 0.5 && opacity(of: drawn, at: other) > 0.95, "whichever display is chosen is the one filled in: \(faint)")
        expect(opacity(of: drawn, at: strip) > faint + 0.2, "the main display is marked with its menu bar: \(opacity(of: drawn, at: strip))")
        expect(abs(opacity(of: drawn, at: atLeftEdge) - faint) < 0.05, "and with the Dock nowhere, none is drawn: \(opacity(of: drawn, at: atLeftEdge))")
        lone.shown = content(chosen: "uuid-2", dock: "uuid-1", edge: .left)
        drawn = picture(of: lone)
        expect(opacity(of: drawn, at: atLeftEdge) > 0.95, "a Dock kept at the left is drawn at the left of the display it is on: \(opacity(of: drawn, at: atLeftEdge))")
        expect(abs(opacity(of: drawn, at: body) - faint) < 0.05, "which is not filled in for it")
        lone.shown = content(chosen: "uuid-2", dock: "uuid-2", edge: .right)
        drawn = picture(of: lone)
        expect(abs(opacity(of: drawn, at: atLeftEdge) - faint) < 0.05 && opacity(of: drawn, at: CGPoint(x: 304.5, y: 75)) > 0.95,
               "one at the right at the right of its own")
        // A display standing in for the chosen one, and displays too small
        // for more than a line of their names.
        lone.shown = away
        drawn = picture(of: lone)
        // Along the top of its outline, which is a broken line.
        let outline = (0..<16).map { opacity(of: drawn, at: CGPoint(x: 200 + CGFloat($0), y: 39.7)) }
        expect((outline.max() ?? 0) > 0.95 && (outline.min() ?? 1) < 0.5,
               "a display that holds the Dock for another is outlined, with a broken line: \(outline)")
        expect(opacity(of: drawn, at: other) > 0.15 && opacity(of: drawn, at: other) < 0.5, "and not filled in, not being the chosen one")
        var row: [Display] = []
        for index in 0..<5 {
            row.append(display(UInt32(index + 1), "Display \(index + 1)", x: CGFloat(index) * 3840, y: 0, w: 3840, h: 2160))
        }
        lone.shown = content(displays: row, chosen: "uuid-3", dock: "uuid-1", edge: .right)
        drawn = picture(of: lone)
        expect(opacity(of: drawn, at: CGPoint(x: 180, y: 62)) > 0.95 && opacity(of: drawn, at: CGPoint(x: 180, y: 20)) < 0.15,
               "many displays are drawn small, in their row")
        expect(!host.isVisible, "the picture's window was never shown")

        // MARK: The Snapping pane

        settings.show(usual)
        settings.select(.snapping)
        asked = []
        expect(settings.snapCheck.state == .on && settings.otherButtonCheck.state == .off && settings.restoreSizeCheck.state == .on
            && settings.putBackCheck.state == .on, "the switches say what is on")
        expect(settings.modifierPopup.itemTitles == ["Shift (⇧)", "Control (⌃)", "Command (⌘)"] && settings.modifierPopup.indexOfSelectedItem == 0,
               "the keys to snap with are listed, with the one in use showing")
        expect(settings.everyDisplayRadio.state == .on && settings.pointerDisplayRadio.state == .off, "the zones are shown on every display")
        choose(settings.modifierPopup.menu?.items[2])
        expect(asked == [.snapWhileHolding(.command)], "choosing a key asks for it: \(asked)")
        settings.show(content(modifier: .control, otherButton: true, pointerOnly: true, restores: false, putsBack: false))
        expect(settings.modifierPopup.indexOfSelectedItem == 1 && settings.otherButtonCheck.state == .on
            && settings.restoreSizeCheck.state == .off && settings.putBackCheck.state == .off, "each follows its setting")
        expect(settings.everyDisplayRadio.state == .off && settings.pointerDisplayRadio.state == .on, "one of the two places for zones shows")
        let labels = all(NSTextField.self, in: frame).filter { ["Snap while holding:", "Show zones on:", "Windows:", "Don’t snap windows of:"].contains($0.stringValue) }
        expect(labels.count == 4 && labels.allSatisfy { $0.textColor == .labelColor }, "what the settings are called is there to read: \(labels.map(\.stringValue))")

        // The apps whose windows are left alone.
        expect(settings.appTable.numberOfRows == 0 && settings.addRemove.isEnabled(forSegment: 0) && !settings.addRemove.isEnabled(forSegment: 1),
               "with no app left alone there is one to add and none to take away")
        settings.show(content(excluded: [chess, calculator], running: [editor, calculator]))
        expect(settings.appTable.numberOfRows == 2, "the apps left alone are listed")
        icons = []
        let first = settings.tableView(settings.appTable, viewFor: nil, row: 0) as? NSTableCellView
        let second = settings.tableView(settings.appTable, viewFor: nil, row: 1) as? NSTableCellView
        expect(first?.textField?.stringValue == "Calculator" && second?.textField?.stringValue == "Chess", "by name")
        expect(first?.imageView?.image != nil && icons == [calculator.id, chess.id], "each with its icon, found by its identifier: \(icons)")
        expect(first?.textField?.textColor == .labelColor && first?.imageView?.isEnabled == true, "and there to read")
        expect(settings.tableView(settings.appTable, viewFor: nil, row: 2) == nil && settings.tableView(settings.appTable, viewFor: nil, row: -1) == nil,
               "a row that is not there has no view")
        expect(settings.appTable.selectedRow == -1 && !settings.addRemove.isEnabled(forSegment: 1), "with none selected there is none to take away")
        expect(opacity(of: picture(of: frame), at: CGPoint(x: 320, y: 100)) > 0, "and the pane draws with them in it")

        // Adding one.
        let before = looks
        press(segment: 0, of: settings)
        expect(looks == before + 1, "the plus button first has the apps that are open looked at")
        expect(offered.last?.items.map(\.title) == ["Editor"] && offered.last?.items.first?.isEnabled == true && besides.last === settings.addRemove,
               "then offers those not left alone already: \(String(describing: offered.last?.items.map(\.title)))")
        choose(offered.last?.items.first)
        expect(asked.last == .toggleExclusion(editor), "choosing one asks for it to be left alone: \(String(describing: asked.last))")
        settings.show(content(excluded: [chess, calculator], running: [calculator]))
        press(segment: 0, of: settings)
        expect(offered.last?.items.map(\.title) == ["No Other Apps Are Open"] && offered.last?.items.first?.isEnabled == false,
               "with no other app open the menu says so")

        // Taking one away.
        asked = []
        settings.appTable.selectRowIndexes([1], byExtendingSelection: false)
        expect(settings.addRemove.isEnabled(forSegment: 1), "with an app selected it can be taken away")
        press(segment: 1, of: settings)
        expect(asked == [.toggleExclusion(chess)], "which the minus button asks for: \(asked)")
        settings.show(content(excluded: [chess, calculator, ExcludedApp(id: "com.example.abacus", name: "Abacus")], running: [calculator]))
        expect(settings.appTable.numberOfRows == 3 && settings.appTable.selectedRow == 2 && settings.addRemove.isEnabled(forSegment: 1),
               "when the list changes, the app that was selected stays selected, wherever it now is: \(settings.appTable.selectedRow)")
        press(segment: 1, of: settings)
        expect(asked.last == .toggleExclusion(chess) && asked.count == 2, "and is still the one taken away")
        settings.show(content(excluded: [calculator], running: [calculator]))
        expect(settings.appTable.numberOfRows == 1 && settings.appTable.selectedRow == -1 && !settings.addRemove.isEnabled(forSegment: 1),
               "once it is gone nothing is selected")
        press(segment: 1, of: settings)
        expect(asked.count == 2, "and the minus button takes nothing away")
        settings.show(content(excluded: [calculator], running: [ExcludedApp(id: calculator.id, name: "Rechner")]))
        expect((settings.tableView(settings.appTable, viewFor: nil, row: 0) as? NSTableCellView)?.textField?.stringValue == "Rechner",
               "an app is listed under the name it has now")

        // Snapping switched off.
        settings.appTable.selectRowIndexes([0], byExtendingSelection: false)
        settings.show(content(snap: false, excluded: [calculator]))
        expect(settings.snapCheck.state == .off && settings.snapCheck.isEnabled, "with snapping off its switch is there to switch it on")
        let dimmed: [NSControl] = [settings.modifierPopup, settings.otherButtonCheck, settings.everyDisplayRadio, settings.pointerDisplayRadio,
                                   settings.restoreSizeCheck, settings.putBackCheck, settings.appTable]
        expect(dimmed.allSatisfy { !$0.isEnabled }, "and the rest of the pane is not to be changed")
        expect(!settings.addRemove.isEnabled(forSegment: 0) && !settings.addRemove.isEnabled(forSegment: 1), "nor the list added to or taken from")
        expect(labels.allSatisfy { $0.textColor == .disabledControlTextColor }, "what the settings are called is dimmed with them")
        let off = settings.tableView(settings.appTable, viewFor: nil, row: 0) as? NSTableCellView
        expect(off?.textField?.textColor == .disabledControlTextColor && off?.imageView?.isEnabled == false, "as are the apps in the list")
        expect(settings.lockCheck.isEnabled && settings.editZonesButton.isEnabled && settings.gapSlider.isEnabled && settings.marginSlider.isEnabled,
               "the other panes have nothing to do with it")
        expect(opacity(of: picture(of: frame), at: CGPoint(x: 320, y: 100)) > 0, "and the pane draws dimmed")
        settings.show(content(excluded: [calculator]))
        expect(dimmed.allSatisfy(\.isEnabled) && settings.addRemove.isEnabled(forSegment: 0) && labels.allSatisfy { $0.textColor == .labelColor },
               "switched on again, it all comes back")
        expect(settings.appTable.selectedRow == 0 && settings.addRemove.isEnabled(forSegment: 1), "with the app that was selected still selected")

        // MARK: The Zones pane

        settings.show(usual)
        settings.select(.zones)
        asked = []
        let presets = ZoneLayout.presets
        expect(settings.layoutPopups.count == 2 && settings.layoutPreviews.count == 2, "each display has its list of layouts and a picture")
        expect(settings.layoutPopups.allSatisfy { $0.itemTitles == presets.map(\.title) }, "every layout is in each list")
        expect(settings.layoutPopups.map(\.indexOfSelectedItem) == [1, 2], "with the display's own showing: \(settings.layoutPopups.map(\.indexOfSelectedItem))")
        expect(settings.layoutPopups[0].menu?.items.allSatisfy { $0.image?.size == SettingsWindow.thumbnailSize } == true,
               "and a small picture beside each")
        expect(settings.layoutPreviews.map { $0.image?.size } == [CGSize(width: 71, height: 40), CGSize(width: 71, height: 40)],
               "the larger picture is in the display's shape: \(settings.layoutPreviews.map { $0.image?.size })")
        expect(words().contains("left (Main):") && words().contains("right:"), "the displays are named, the main one marked: \(words())")
        choose(settings.layoutPopups[0].menu?.items[2])
        choose(settings.layoutPopups[1].menu?.items[0])
        expect(asked == [.useLayout("thirds", onDisplay: "uuid-1"), .useLayout("none", onDisplay: "uuid-2")],
               "choosing a layout asks for it on that display: \(asked)")
        let both = size().height
        expect(both == heights[.zones], "the pane is as tall as it was")

        // A list is left as it is while it lists the same, which it does
        // when a layout is chosen from it. When it has to be made again it
        // is still the same button's.
        let kept = settings.layoutPopups
        let lists = kept.map(\.menu)
        let pictured = settings.layoutPreviews[0].image
        settings.show(content(status: "Something else", spacing: ZoneSpacing(gap: 8, margin: 16)))
        expect(settings.layoutPopups.map(\.menu) == lists, "the lists are not made again for a change elsewhere")
        settings.show(content(ids: ["uuid-1": "rows", "uuid-2": "thirds"]))
        expect(settings.layoutPopups.map(\.indexOfSelectedItem) == [6, 2] && settings.layoutPopups.count == 2,
               "another choice shows: \(settings.layoutPopups.map(\.indexOfSelectedItem))")
        expect(settings.layoutPopups == kept && settings.layoutPopups.map(\.menu) == lists,
               "in the list there was, which is not made again for a choice from it")
        expect(settings.layoutPreviews[0].image !== pictured && settings.layoutPreviews[0].image?.size == CGSize(width: 71, height: 40),
               "and the picture beside it is of the layout chosen")
        var renamed = presets
        renamed.append(ZoneLayout(id: "mine", name: "Coding", zones: [CGRect(x: 0, y: 0, width: 1, height: 1)]))
        settings.show(content(layouts: renamed, ids: ["uuid-1": "mine"]))
        expect(settings.layoutPopups[0].itemTitles.last == "Coding" && settings.layoutPopups[0].indexOfSelectedItem == 7,
               "a layout someone made is listed after the presets, under the name they gave it")
        expect(settings.layoutPopups[1].indexOfSelectedItem == -1, "a display with no layout among them shows none")
        expect(settings.layoutPopups == kept && settings.layoutPopups[0].menu !== lists[0] && settings.layoutPopups[1].menu !== lists[1],
               "when the layouts change every list is made again, in the button there was")
        expect(settings.layoutPopups.allSatisfy { $0.menu?.items.allSatisfy { $0.image?.size == SettingsWindow.thumbnailSize } == true },
               "with a small picture beside each line as before")
        choose(lists[0]?.items[3])
        expect(asked.last == .useLayout("wideCenter", onDisplay: "uuid-1") && asked.count == 3,
               "and a line of the list there was before still asks for what it said: \(String(describing: asked.last))")
        expect(size().height == both, "which changes nothing about the pane's height")
        // The same layouts, and another display in the row.
        let again = settings.layoutPopups.map(\.menu)
        settings.show(content(displays: [right, left], layouts: renamed, ids: ["uuid-1": "mine"]))
        expect(settings.layoutPopups == kept && settings.layoutPopups[0].menu !== again[0] && settings.layoutPopups[1].menu !== again[1],
               "a row that comes to hold another display has its list made again, since its lines are about that display")
        choose(settings.layoutPopups[0].menu?.items[1])
        expect(asked.last == .useLayout("halves", onDisplay: "uuid-2") && asked.count == 4,
               "which is the one they then ask about: \(String(describing: asked.last))")

        // Other displays.
        let tall = display(3, "tall", x: 3840, y: 0, w: 1200, h: 1920)
        settings.show(content(displays: [left, right, tall], ids: ["uuid-1": "halves", "uuid-2": "thirds", "uuid-3": "rows"]))
        expect(settings.layoutPopups.count == 3 && settings.layoutPreviews.last?.image?.size == CGSize(width: 25, height: 40),
               "a display that is added gets a row, with a picture in its own shape")
        expect(size().height > both + 30, "and the pane grows by it: \(size().height)")
        expect(opacity(of: picture(of: frame), at: CGPoint(x: 320, y: 100)) > 0, "and it draws")
        settings.show(content(displays: [left]))
        expect(settings.layoutPopups.count == 1 && settings.layoutPreviews.count == 1 && size().height < both - 30, "one that goes loses it")
        expect(settings.layoutPopups == [kept[0]] && kept[1].isHiddenOrHasHiddenAncestor && kept[1].window === window,
               "its list is put out of sight and not taken away, in case it is open")
        expect(words().contains("left (Main):") && !words().contains("right:"), "and its name is not to be seen: \(words())")
        settings.show(content(displays: [], chosen: nil, dock: nil))
        expect(settings.layoutPopups.isEmpty && settings.layoutPreviews.isEmpty && size().height < both - 60,
               "and with no display there are no rows at all: \(size().height)")
        expect(!words().contains("left (Main):") && words().contains("Space between zones:"), "nor their names, though the rest of the pane is there")
        settings.show(usual)
        expect(settings.layoutPopups == kept && size().height == both && !kept[1].isHiddenOrHasHiddenAncestor,
               "they come back with the displays, in the rows there were")
        expect(words().contains("left (Main):") && words().contains("right:"), "under their names")

        // The space around the zones: a slider for the space between
        // them, and one for the space at the edges of the screen.
        asked = []
        window.layoutIfNeeded()
        let gap = settings.gapSlider, margin = settings.marginSlider
        let gapSaid = settings.gapValue, marginSaid = settings.marginValue
        for slider in [gap, margin] {
            expect(slider.minValue == 0 && slider.maxValue == 32 && slider.maxValue == Double(ZoneSpacing.limit),
                   "the space is anything from none to thirty-two points: \(slider.minValue) to \(slider.maxValue)")
            expect(slider.numberOfTickMarks == 33 && slider.allowsTickMarkValuesOnly
                && (0..<slider.numberOfTickMarks).map { slider.tickMarkValue(at: $0) } == (0...32).map(Double.init),
                   "in whole points, there being a mark at each and nowhere else for the slider to stop")
            expect(slider.isContinuous, "and it says where it is all the while it is dragged")
            expect(slider.frame.width == SettingsWindow.sliderWidth && !slider.isHiddenOrHasHiddenAncestor && slider.isEnabled,
                   "it is as wide as it is meant to be, and there to be moved: \(slider.frame.width)")
        }
        expect(gap.doubleValue == 0 && margin.doubleValue == 0 && gapSaid.stringValue == "0 pt" && marginSaid.stringValue == "0 pt",
               "there is none to begin with, which is said beside each: \(gapSaid.stringValue)")
        gap.doubleValue = 8
        click(gap)
        margin.doubleValue = 16
        click(margin)
        expect(asked == [.setGap(8), .setMargin(16)], "moving one asks for where it was moved to: \(asked)")
        let spaced = content(spacing: ZoneSpacing(gap: 8, margin: 16))
        settings.show(spaced)
        expect(gap.doubleValue == 8 && margin.doubleValue == 16 && gapSaid.stringValue == "8 pt" && marginSaid.stringValue == "16 pt",
               "and then it shows, and is said: \(gapSaid.stringValue), \(marginSaid.stringValue)")
        click(gap)
        click(margin)
        expect(asked.count == 2, "a slider that is where it was asks for nothing, however often it says where it is")
        gap.doubleValue = 11.4
        expect(gap.doubleValue == 11, "between two points a slider goes to one of them: \(gap.doubleValue)")
        click(gap)
        expect(asked.last == .setGap(11) && asked.count == 3, "which is what is asked for")
        margin.doubleValue = 40
        click(margin)
        gap.doubleValue = -5
        click(gap)
        expect(Array(asked.suffix(2)) == [.setMargin(32), .setGap(0)] && asked.count == 5,
               "past either end it goes no further than the end: \(asked.suffix(2))")
        settings.show(spaced)
        expect(gap.doubleValue == 8 && margin.doubleValue == 16 && gapSaid.stringValue == "8 pt" && marginSaid.stringValue == "16 pt",
               "a slider that was moved says what is so when the window is shown again, whether or not the move came to anything")
        // What is said beside a slider keeps its place as the amount changes.
        let room = (gapSaid.frame, marginSaid.frame, gap.frame, margin.frame)
        settings.show(content(spacing: ZoneSpacing(gap: 32, margin: 1)))
        window.layoutIfNeeded()
        expect(gap.doubleValue == 32 && margin.doubleValue == 1 && gapSaid.stringValue == "32 pt" && marginSaid.stringValue == "1 pt",
               "from a single point to the most there can be: \(gapSaid.stringValue), \(marginSaid.stringValue)")
        expect(gapSaid.frame == room.0 && marginSaid.frame == room.1 && gap.frame == room.2 && margin.frame == room.3
            && gapSaid.frame.width == marginSaid.frame.width && gapSaid.frame.width >= gapSaid.fittingSize.width,
               "the amount is said in room wide enough for the most, so nothing moves as it changes: \(gapSaid.frame.width)")
        /// Where a view is in the window, whatever it is inside.
        func place(_ view: NSView) -> CGRect { view.convert(view.bounds, to: nil) }
        expect(gapSaid.alignment == .right && marginSaid.alignment == .right
            && place(gapSaid).minX > place(gap).maxX && abs(place(gapSaid).midY - place(gap).midY) < 0.5
            && place(marginSaid).minX > place(margin).maxX && abs(place(marginSaid).midY - place(margin).midY) < 0.5,
               "each amount is just after its own slider and level with it, ending where the most would: "
                + "\(place(gapSaid)) by \(place(gap)), \(place(marginSaid)) by \(place(margin))")
        expect(place(gap).midY > place(margin).midY + 20 && place(gap).minX == place(margin).minX,
               "the slider for the space between zones is above the other, and they begin level")
        expect(size().height == both, "and none of it changes the pane's height")
        // VoiceOver is told what each slider sets, and can move it.
        for (slider, name) in [(gap, "Space between zones:"), (margin, "Space at screen edges:")] {
            let element = NSAccessibility.unignoredDescendant(of: slider) as? NSSliderCell
            expect(element != nil && element === slider.cell && element?.accessibilityRole() == .slider,
                   "it is the slider's cell that stands for it to VoiceOver")
            expect(element?.accessibilityLabel() == name && words().contains(name),
                   "which is called what the setting is called in the window: \(String(describing: element?.accessibilityLabel()))")
            let called = all(NSTextField.self, in: frame).first { $0.stringValue == name }
            let apart = called.map { abs(place($0).midY - place(slider).midY) }
            expect((apart ?? .infinity) < 0.5 && (called.map { place($0).maxX } ?? .infinity) < place(slider).minX,
                   "and those words are before the slider and exactly level with it: \(String(describing: apart))")
            // Level because the row is set by the middle of what is in it.
            // Set by its first line of words, as the rows of the form
            // otherwise are, the words would be a point lower.
            let row = slider.superview.flatMap { line in (line.superview as? NSGridView)?.cell(for: line)?.row }
            expect(row?.rowAlignment == NSGridRow.Alignment.none && row?.yPlacement == .center,
                   "its row being one that is set by its middle: \(String(describing: row?.rowAlignment.rawValue)), \(String(describing: row?.yPlacement.rawValue))")
        }
        settings.show(spaced)
        asked = []
        _ = (gap.cell as? NSSliderCell)?.accessibilityPerformIncrement()
        expect(gap.doubleValue == 9 && asked == [.setGap(9)], "a step up from VoiceOver is one point more, and is asked for: \(gap.doubleValue), \(asked)")
        _ = (margin.cell as? NSSliderCell)?.accessibilityPerformDecrement()
        expect(margin.doubleValue == 15 && asked == [.setGap(9), .setMargin(15)], "and a step down one less: \(margin.doubleValue), \(asked)")
        settings.show(usual)
        asked = []

        // MARK: Names of any length

        // A display calls itself what it likes and a layout is called what
        // someone typed. Neither makes the window wider.
        let long = String(repeating: "A name that goes on and on ", count: 8)
        let wordy = display(4, long, x: 1920, y: 0, w: 1920, h: 1080)
        var lengthy = presets
        lengthy.append(ZoneLayout(id: "long", name: long, zones: [CGRect(x: 0, y: 0, width: 1, height: 1)]))
        settings.show(content(displays: [left, wordy], chosen: "uuid-4", dock: "uuid-4", layouts: lengthy,
                              ids: ["uuid-1": "long", "uuid-4": "long"]))
        window.layoutIfNeeded()
        /// How wide a view is laid out to be, which is what is limited.
        func span(_ view: NSView) -> CGFloat { view.alignmentRect(forFrame: view.frame).width }
        expect(size().width == SettingsWindow.width, "however long a name is, the window is as wide as it was: \(size().width)")
        expect(settings.layoutPopups.count == 2 && settings.layoutPopups.allSatisfy { span($0) == SettingsWindow.listWidth },
               "a list of layouts is as wide as a list may be, and no wider: \(settings.layoutPopups.map(span))")
        expect(settings.layoutPopups[0].titleOfSelectedItem == long && settings.layoutPopups[0].lineBreakMode == .byTruncatingTail,
               "the name that shows in it is cut short at the end")
        let named = all(NSTextField.self, in: frame).first { $0.stringValue == long + ":" }
        expect(named.map(span) == SettingsWindow.nameWidth,
               "nor is what a display is called before its list: \(String(describing: named.map(span)))")
        expect(named?.lineBreakMode == .byTruncatingMiddle && named?.allowsExpansionToolTips == true,
               "it is cut short in the middle, and shown whole when the pointer rests on it")
        settings.select(.dock)
        window.layoutIfNeeded()
        expect(settings.dockPopup.titleOfSelectedItem == long && span(settings.dockPopup) == SettingsWindow.listWidth
            && size().width == SettingsWindow.width, "the list of displays is kept to the same width: \(span(settings.dockPopup))")
        expect(opacity(of: picture(of: frame), at: CGPoint(x: 320, y: 100)) > 0, "and the pane draws with such a name in it")
        settings.select(.zones)
        settings.show(usual)

        // Words that run longer, as they do in other languages, are another
        // matter: they are all to be read, so the window is made wider for
        // them, the same for every pane.
        Words.table = ["Restore a window’s size when dragged out of a zone": String(repeating: "Ein recht langes Wort ", count: 8)]
        let wide = SettingsWindow(icon: { _ in NSImage(size: NSSize(width: 18, height: 18)) }, popUp: { _, _ in })
        Words.table = [:]
        wide.show(usual)
        func width(of settings: SettingsWindow) -> CGFloat { settings.window.map { $0.contentRect(forFrameRect: $0.frame).width } ?? 0 }
        let needed = width(of: wide)
        expect(needed > SettingsWindow.width + 100 && needed < 2000, "a pane that needs more room than usual gets it: \(needed)")
        expect(wide.restoreSizeCheck.fittingSize.width > SettingsWindow.width && wide.restoreSizeCheck.fittingSize.width < needed,
               "enough for the longest of its words: \(wide.restoreSizeCheck.fittingSize.width)")
        for pane in SettingsPane.allCases {
            wide.select(pane)
            expect(width(of: wide) == needed, "and every pane is that wide, so the window keeps its width as they are switched: \(pane)")
        }

        // MARK: The About pane

        do {
            settings.select(.about)
            window.layoutIfNeeded()
            expect(settings.pane == .about && window.title == "About", "the last pane says which Doc Lock this is")
            expect(settings.aboutIcon.image != nil
                && settings.aboutIcon.frame.size == CGSize(width: SettingsWindow.aboutIconSize, height: SettingsWindow.aboutIconSize),
                   "under Doc Lock's icon: \(settings.aboutIcon.frame.size)")
            expect(settings.aboutName.stringValue == "Doc Lock" && settings.aboutVersion.stringValue == "Version 2.0 (3)",
                   "its name, and its version and build: \(settings.aboutVersion.stringValue)")
            expect(settings.aboutVersion.isSelectable, "which can be selected, to be copied into a message")
            expect(settings.aboutCopyright.stringValue == "Copyright © 2026 Byte Alliance" && !settings.aboutCopyright.isHiddenOrHasHiddenAncestor,
                   "and at the foot, whose it is")

            let words = settings.aboutText
            expect(words.string == thisCopy.words && words.string.hasPrefix("Support: support@bytealliance.com\nGitHub: github.com/"),
                   "between them, where to turn about Doc Lock: \(words.string)")
            expect(!words.isEditable && words.isSelectable && !words.drawsBackground, "to be read, selected and copied, and not changed")
            /// The links among the words: the words each is on, and where it leads.
            func links() -> [(words: String, url: URL?)] {
                var found: [(words: String, url: URL?)] = []
                guard let storage = words.textStorage else { return found }
                storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                    if let value { found.append(((storage.string as NSString).substring(with: range), value as? URL)) }
                }
                return found
            }
            expect(links().map(\.words) == ["support@bytealliance.com", "github.com/byte-alliance-com/doc-lock", "Apache License 2.0"],
                   "the two addresses and the name of the licence are links: \(links().map(\.words))")
            expect(links().map(\.url) == [AboutPlace.support.url, AboutPlace.repository.url, AboutPlace.licence.url],
                   "to a message to support, to Doc Lock's page on GitHub and to the licence in full")
            expect(words.delegate === settings, "and a click on one is the window's to hear of")

            // One thing under another, down the middle.
            let column: [NSView] = [settings.aboutIcon, settings.aboutName, settings.aboutVersion, words, settings.aboutCopyright]
            let placed = column.map { $0.convert($0.bounds, to: nil) }
            expect(placed.allSatisfy { abs($0.midX - SettingsWindow.width / 2) <= 0.5 }, "each is in the middle of the pane: \(placed.map(\.midX))")
            expect(zip(placed, placed.dropFirst()).allSatisfy { $0.minY >= $1.maxY }, "one under another, from the icon down: \(placed)")
            expect(words.frame.width == SettingsWindow.aboutWidth, "the words run as wide as they are meant to: \(words.frame.width)")
            let needed = words.layoutManager.flatMap { layout in words.textContainer.map { layout.usedRect(for: $0).height } } ?? 0
            // Three lines, with room between each two.
            expect(needed > 55 && needed < 90 && words.frame.height == needed.rounded(.up),
                   "and their view is as tall as they need at that width: \(words.frame.height) for \(needed)")
            /// Whether anything is drawn in a picture.
            func drawn(_ picture: NSBitmapImageRep?) -> Bool {
                guard let picture else { return false }
                return stride(from: 0, to: picture.pixelsHigh, by: 2).contains { y in
                    stride(from: 0, to: picture.pixelsWide, by: 2).contains { (picture.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.5 }
                }
            }
            expect(drawn(picture(of: words)), "the words are drawn")
            expect(opacity(of: picture(of: frame), at: CGPoint(x: 320, y: 100)) > 0, "and so is the pane")

            // Links. AppKit opens a link itself unless it is told the click
            // has been dealt with, so it is always told that.
            asked = []
            expect(settings.textView(words, clickedOnLink: AboutPlace.support.url, at: 0) && asked == [.follow(.support)],
                   "a click on the address asks for a message to support: \(asked)")
            expect(settings.textView(words, clickedOnLink: AboutPlace.repository.url, at: 0) && asked == [.follow(.support), .follow(.repository)],
                   "one on the other address for Doc Lock's page on GitHub: \(asked)")
            expect(settings.textView(words, clickedOnLink: AboutPlace.licence.url, at: 0)
                && asked == [.follow(.support), .follow(.repository), .follow(.licence)], "and one on the licence for the licence: \(asked)")
            expect(settings.textView(words, clickedOnLink: URL(fileURLWithPath: "/Applications"), at: 0) && asked.count == 3,
                   "a link that is not one of the pane's own is not followed, and AppKit is still told that it was dealt with")
            expect(settings.textView(words, clickedOnLink: URL(string: "https://github.com/byte-alliance-com")!, at: 0) && asked.count == 3,
                   "not even one to a page beside one of its own")
            expect(settings.textView(words, clickedOnLink: AboutPlace.licence.url.absoluteString, at: 0) && asked.count == 3,
                   "nor is anything that is not an address")
            // Nor a link the words on show do not have, even to a place Doc Lock leads to elsewhere.
            Words.table = ["Licensed under the %1": "Licensed"]
            settings.show(content(about: AboutContent(version: "2.0", build: "4", copyright: thisCopy.copyright)))
            Words.table = [:]
            expect(links().map(\.url) == [AboutPlace.support.url, AboutPlace.repository.url],
                   "words with no licence named in them have a link fewer: \(links().map(\.words))")
            expect(settings.textView(words, clickedOnLink: AboutPlace.licence.url, at: 0) && asked.count == 3,
                   "and only a link that is on show is followed")
            expect(settings.textView(words, clickedOnLink: AboutPlace.support.url, at: 0) && asked.last == .follow(.support) && asked.count == 4,
                   "as one that is still there is")
            expect(settings.textView(words, clickedOnLink: AboutPlace.repository.url, at: 0) && asked.last == .follow(.repository) && asked.count == 5,
                   "and so is the other")
            settings.show(usual)
            window.layoutIfNeeded()
            asked = []

            // Whose it is need not be said.
            let whole = size()
            let bare = AboutContent(version: "2.1", build: "4", copyright: nil)
            settings.show(content(about: bare))
            window.layoutIfNeeded()
            expect(settings.aboutVersion.stringValue == "Version 2.1 (4)", "another version is said as that one")
            expect(settings.aboutCopyright.isHidden && settings.aboutCopyright.stringValue.isEmpty,
                   "with nothing to say of whose it is, nothing is said")
            expect(size().height < whole.height - 10 && size().width == whole.width,
                   "and the pane is shorter by that line: \(size().height) after \(whole.height)")
            expect(words.string == thisCopy.words && links().count == 3, "the words and their links are the same")

            // The window is told how things stand every few seconds while
            // it is open. What is selected among the words, to be copied,
            // is not lost to that.
            let selected = NSRange(location: 4, length: 9)
            words.setSelectedRange(selected)
            settings.show(content(lock: false, snap: false, about: bare))
            settings.show(content(status: "Dock is not locked", about: bare))
            expect(words.selectedRange() == selected && settings.dockStatus.stringValue == "Dock is not locked",
                   "while they stay the same they are left as they are: \(words.selectedRange())")

            // Words that run longer, as in another language, make the pane
            // taller and not wider.
            let short = words.frame.height
            Words.table = ["Support: %1": String(repeating: "Bei Fragen schreibe bitte an %1. ", count: 6)]
            let longer = AboutContent(version: "2.1", build: "5", copyright: nil)
            settings.show(content(about: longer))
            let said = longer.words
            Words.table = [:]
            window.layoutIfNeeded()
            expect(words.string == said && words.string != thisCopy.words, "what is said about another copy is said in the words of the moment")
            expect(links().map(\.words) == ["support@bytealliance.com", "github.com/byte-alliance-com/doc-lock", "Apache License 2.0"]
                && links().first?.url == AboutPlace.support.url, "the address is a link where it first comes among them: \(links().map(\.words))")
            expect(words.frame.height >= short + 30 && words.frame.width == SettingsWindow.aboutWidth && size().width == SettingsWindow.width,
                   "more words take more lines, at the same width: \(words.frame.height) after \(short)")
            let lengthy = words.layoutManager.flatMap { layout in words.textContainer.map { layout.usedRect(for: $0).height } } ?? 0
            expect(words.frame.height == lengthy.rounded(.up), "all of which are in view: \(words.frame.height) for \(lengthy)")

            settings.show(usual)
            window.layoutIfNeeded()
            expect(size() == whole && settings.aboutVersion.stringValue == "Version 2.0 (3)" && !settings.aboutCopyright.isHidden
                && words.frame.height == needed.rounded(.up), "and shown the first again, the pane is as it was")
            settings.select(.zones)
        }

        // MARK: Lists that open

        var opened: [Bool] = []
        settings.onMenu = { opened.append($0) }
        let menus = [settings.updateFrequencyPopup.menu, settings.dockPopup.menu, settings.modifierPopup.menu]
            + settings.layoutPopups.map(\.menu)
        expect(menus.count == 5 && menus.allSatisfy { $0 != nil && $0?.delegate === settings }, "every list in the window is the window's to hear from")
        if let menu = settings.updateFrequencyPopup.menu {
            menu.delegate?.menuWillOpen?(menu)
            expect(opened == [true], "a list that opens says so")
            menu.delegate?.menuDidClose?(menu)
            expect(opened == [true, false], "and says when it has closed")
        }
        settings.show(content(excluded: [chess], running: [editor]))
        press(segment: 0, of: settings)
        expect(offered.last?.delegate === settings && offered.last?.items.map(\.title) == ["Editor"], "the menu of apps to add is another such")
        settings.show(usual)

        // MARK: A list made again by one of its own lines

        // As in the app: what a line asks for is done and the window shown
        // again before the line has been dealt with. The display that is
        // chosen here takes the place of one that is unplugged, whose line
        // goes from the list, so the list is made again by its own line.
        var chosen: String?
        var missing: String? = "Studio"
        var between: CGFloat = 10
        var asks = 0
        var ids = ["uuid-1": "halves", "uuid-2": "thirds"]
        func current() -> SettingsContent {
            content(chosen: chosen, disconnected: missing, ids: ids, spacing: ZoneSpacing(gap: between, margin: 0))
        }
        let live = SettingsWindow(icon: { _ in NSImage(size: NSSize(width: 18, height: 18)) }, popUp: { _, _ in })
        weak var replaced: NSMenu?
        var keptMeanwhile: Bool?
        live.onCommand = { [unowned live] command in
            switch command {
            case .keepDock(let uuid):
                chosen = uuid
                missing = nil
            case .setGap(let points):
                between = points
                asks += 1
            case .useLayout(let id, let uuid):
                ids[uuid] = id
            default:
                break
            }
            live.show(current())
            keptMeanwhile = replaced != nil
        }
        live.show(current())
        expect(live.dockPopup.itemTitles == ["left (Main)", "right", "Studio (Disconnected)"] && live.dockPopup.indexOfSelectedItem == 2,
               "a list with a display that is unplugged in it: \(live.dockPopup.itemTitles)")
        var line: NSMenuItem?
        autoreleasepool {
            replaced = live.dockPopup.menu
            line = live.dockPopup.item(at: 1)
        }
        autoreleasepool { choose(line) }
        expect(live.dockPopup.itemTitles == ["left (Main)", "right"] && live.dockPopup.indexOfSelectedItem == 1,
               "choosing a display from it makes the list again without the one that is gone: \(live.dockPopup.itemTitles)")
        expect(keptMeanwhile == true, "and the list there was is kept until the line chosen from it has been dealt with")
        expect(line?.title == "right" && line?.representedObject as? Command == .keepDock(onDisplay: "uuid-2"),
               "as is the line, with what it asks for")

        // A slider that is dragged, as in the app: each point it comes to
        // is asked for, done and shown before it comes to the next, and
        // it says where it is many times at each.
        expect(live.gapSlider.doubleValue == 10 && live.gapValue.stringValue == "10 pt", "a slider that starts somewhere")
        for points in [10, 11, 11, 11, 12, 12, 13, 13, 13] {
            live.gapSlider.doubleValue = Double(points)
            click(live.gapSlider)
            expect(live.gapSlider.doubleValue == Double(points) && live.gapValue.stringValue == "\(points) pt" && between == CGFloat(points),
                   "is where it was dragged to, with that said beside it and done: \(live.gapValue.stringValue)")
        }
        expect(asks == 3, "and asked for each point it came to once: \(asks)")
        expect(live.marginSlider.doubleValue == 0 && live.marginValue.stringValue == "0 pt", "the other slider has nothing to do with it")

        // A list that is open when another takes its place, as one does
        // when a display is unplugged just then, is still there to be
        // chosen from, and its line to be dealt with.
        weak var open: NSMenu?
        autoreleasepool {
            if let menu = live.dockPopup.menu {
                open = menu
                line = menu.items[0]
                live.menuWillOpen(menu)
            }
        }
        autoreleasepool { live.show(content(displays: [left], chosen: "uuid-1")) }
        expect(live.dockPopup.itemTitles == ["left (Main)"] && open != nil && open !== live.dockPopup.menu,
               "a list that is open is kept when another takes its place: \(live.dockPopup.itemTitles)")
        keptMeanwhile = nil
        autoreleasepool {
            replaced = open
            if let menu = open { live.menuDidClose(menu) }
            choose(line)
        }
        expect(keptMeanwhile == true && chosen == "uuid-1", "until it has closed and the line chosen from it has been dealt with")
        line = nil
        expect(open == nil, "and no longer than that")

        // A layout chosen for a display leaves the display's list as it is.
        live.select(.zones)
        let unchanged = live.layoutPopups.map(\.menu)
        choose(live.layoutPopups[1].menu?.items[4])
        expect(ids["uuid-2"] == presets[4].id && live.layoutPopups.map(\.indexOfSelectedItem) == [1, 4],
               "a layout chosen from a display's list shows in it: \(live.layoutPopups.map(\.indexOfSelectedItem))")
        expect(live.layoutPopups.map(\.menu) == unchanged, "and the list it was chosen from is the one still there")
        expect(live.window?.isVisible == false, "that window was never shown either")

        // MARK: Coming to the front, and nobody listening

        let seen = looks
        settings.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: window))
        expect(looks == seen + 1, "when the window comes to the front, what it shows is looked at again")
        expect(!window.isVisible, "the window was never shown")

        let silent = SettingsWindow(icon: { _ in NSImage(size: NSSize(width: 18, height: 18)) }, popUp: { _, _ in })
        silent.show(content(excluded: [calculator]))
        silent.select(.dock)
        let quiet = silent.map
        let place = usual.tiles(in: quiet.bounds.size)[1].frame
        point(at: quiet, down: CGPoint(x: place.midX, y: place.midY), up: CGPoint(x: place.midX, y: place.midY))
        click(silent.lockCheck)
        choose(silent.dockPopup.menu?.items[1])
        silent.appTable.selectRowIndexes([0], byExtendingSelection: false)
        press(segment: 0, of: silent)
        press(segment: 1, of: silent)
        silent.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: silent.window))
        if let menu = silent.dockPopup.menu {
            silent.menuWillOpen(menu)
            silent.menuDidClose(menu)
        }
        expect(silent.textView(silent.aboutText, clickedOnLink: AboutPlace.support.url, at: 0), "a link clicked there is dealt with too")
        expect(silent.shown == content(excluded: [calculator]) && silent.pane == .dock && silent.appTable.selectedRow == 0,
               "a window with nobody listening shows what it was given, whatever is done in it")
        expect(silent.window?.isVisible == false, "and was never shown either")
    }

    print("View tests ran.")
}
