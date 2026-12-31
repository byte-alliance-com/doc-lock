// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit

/// A window for choosing each display's zone layout, and for making and
/// changing layouts. What it does is decided by `ZoneEditorModel` and, on the
/// canvas, by `ZoneCanvasModel`; this shows them and passes on what is done
/// with the mouse and keyboard.
final class ZoneEditor: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    let model: ZoneEditorModel
    /// The displays connected now.
    private let screens: () -> [EditorScreen]
    /// Set while the list's selection is being changed by this code, rather
    /// than by a click.
    private var settingSelection = false

    let displayPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    let table = NSTableView()
    let addRemove = NSSegmentedControl()
    let canvas = ZoneCanvas()
    let nameField = NSTextField()
    let resetButton = NSButton()
    let hint = NSTextField(wrappingLabelWithString: "")

    init(store: ZoneLayoutStore, screens: @escaping () -> [EditorScreen]) {
        model = ZoneEditorModel(store: store)
        self.screens = screens
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 540),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = say("Edit Zones")
        window.minSize = NSSize(width: 680, height: 420)
        window.isReleasedWhenClosed = false
        // Not something for macOS to bring back when Doc Lock next starts,
        // nor to keep a picture of on disk meanwhile.
        window.isRestorable = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 880, height: 540))
        window.contentView = content
        super.init(window: window)
        build(in: content)
        // A layout chosen for the display in the Settings window, say,
        // while this is open.
        model.onOutsideChange = { [weak self] in self?.showLayouts() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    /// Reads the displays and layouts again, and goes to the display with
    /// this UUID if it is given and connected. Showing the window is left to
    /// the caller.
    func load(display uuid: String?) {
        model.setScreens(screens(), preferring: uuid)
        showDisplays()
        showLayouts()
    }

    // MARK: - Building the window

    private func build(in content: NSView) {
        let displayLabel = NSTextField(labelWithString: say("Display:"))
        displayPopup.target = self
        displayPopup.action = #selector(displayChosen)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("layout"))
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 30
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        addRemove.segmentCount = 2
        addRemove.trackingMode = .momentary
        addRemove.segmentStyle = .smallSquare
        addRemove.setImage(NSImage(named: NSImage.addTemplateName), forSegment: 0)
        addRemove.setImage(NSImage(named: NSImage.removeTemplateName), forSegment: 1)
        addRemove.setToolTip(say("Make a copy of this layout to edit"), forSegment: 0)
        addRemove.setToolTip(say("Delete this layout"), forSegment: 1)
        addRemove.target = self
        addRemove.action = #selector(addOrRemove)

        canvas.onChange = { [weak self] zones in self?.zonesChanged(zones) }

        let nameLabel = NSTextField(labelWithString: say("Name:"))
        nameField.placeholderString = say("Layout name")
        nameField.delegate = self
        resetButton.title = say("Reset to One Zone")
        resetButton.bezelStyle = .rounded
        resetButton.target = self
        resetButton.action = #selector(resetZones)
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        let views: [NSView] = [displayLabel, displayPopup, scroll, addRemove, canvas, nameLabel, nameField, resetButton, hint]
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        nameLabel.setContentHuggingPriority(.required, for: .horizontal)
        resetButton.setContentHuggingPriority(.required, for: .horizontal)
        hint.setContentCompressionResistancePriority(.required, for: .vertical)

        NSLayoutConstraint.activate([
            displayLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            displayLabel.firstBaselineAnchor.constraint(equalTo: displayPopup.firstBaselineAnchor),
            displayPopup.leadingAnchor.constraint(equalTo: displayLabel.trailingAnchor, constant: 8),
            displayPopup.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            displayPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),

            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            scroll.topAnchor.constraint(equalTo: displayPopup.bottomAnchor, constant: 16),
            scroll.widthAnchor.constraint(equalToConstant: 240),
            scroll.bottomAnchor.constraint(equalTo: addRemove.topAnchor, constant: -1),
            addRemove.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            addRemove.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),

            canvas.leadingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: 20),
            canvas.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            canvas.topAnchor.constraint(equalTo: scroll.topAnchor),
            canvas.bottomAnchor.constraint(equalTo: nameField.topAnchor, constant: -16),

            nameLabel.leadingAnchor.constraint(equalTo: canvas.leadingAnchor),
            nameLabel.firstBaselineAnchor.constraint(equalTo: nameField.firstBaselineAnchor),
            nameField.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 8),
            nameField.trailingAnchor.constraint(equalTo: resetButton.leadingAnchor, constant: -16),
            nameField.bottomAnchor.constraint(equalTo: hint.topAnchor, constant: -10),
            resetButton.trailingAnchor.constraint(equalTo: canvas.trailingAnchor),
            resetButton.centerYAnchor.constraint(equalTo: nameField.centerYAnchor),

            hint.leadingAnchor.constraint(equalTo: canvas.leadingAnchor),
            hint.trailingAnchor.constraint(equalTo: canvas.trailingAnchor),
            hint.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])
    }

    // MARK: - Displays

    @objc private func screensChanged() {
        // This also arrives when nothing about the displays changed, and then
        // whatever the mouse is doing on the canvas is left alone.
        let connected = screens()
        if connected == model.screens { return }
        model.setScreens(connected)
        showDisplays()
        showLayout()
    }

    private func showDisplays() {
        displayPopup.removeAllItems()
        // Added as menu items: a pop-up button asked to add a title it already
        // has moves the old item instead, and two displays may share a name.
        for screen in model.screens {
            displayPopup.menu?.addItem(NSMenuItem(title: screen.name, action: nil, keyEquivalent: ""))
        }
        if let index = model.screenIndex { displayPopup.selectItem(at: index) }
        displayPopup.isEnabled = model.screens.count > 1
    }

    @objc private func displayChosen() {
        model.chooseScreen(at: displayPopup.indexOfSelectedItem)
        showLayout()
    }

    // MARK: - Layouts

    /// Lists the layouts again, after one was made or deleted.
    private func showLayouts() {
        // Reloading selects a row of its own accord, which is not a choice.
        settingSelection = true
        table.reloadData()
        settingSelection = false
        showLayout()
    }

    /// Selects and shows the layout of the display picked at the top.
    private func showLayout() {
        if let row = model.selectedRow {
            settingSelection = true
            table.selectRowIndexes([row], byExtendingSelection: false)
            table.scrollRowToVisible(row)
            settingSelection = false
        }
        let layout = model.layout
        canvas.show(layout?.zones ?? [], editable: model.canEdit, screenSize: model.canvasSize)
        nameField.stringValue = layout?.title ?? ""
        nameField.isEnabled = model.canEdit
        resetButton.isEnabled = model.canEdit
        addRemove.setEnabled(model.canAdd, forSegment: 0)
        addRemove.setEnabled(model.canEdit, forSegment: 1)
        hint.stringValue = model.hint
    }

    /// Draws the selected row again, after its layout's name or zones changed.
    private func showRow() {
        if let row = model.selectedRow {
            table.reloadData(forRowIndexes: [row], columnIndexes: [0])
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        model.layouts.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        // The list may ask about a row that has just been deleted.
        guard model.layouts.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier("layoutCell")
        let cell = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView ?? makeCell(id)
        cell.textField?.stringValue = model.layouts[row].title
        cell.imageView?.image = Self.thumbnail(of: model.layouts[row], size: CGSize(width: 32, height: 20))
        return cell
    }

    private func makeCell(_ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let image = NSImageView()
        let text = NSTextField(labelWithString: "")
        text.lineBreakMode = .byTruncatingTail
        for view in [image, text] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
        }
        cell.imageView = image
        cell.textField = text
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 32),
            image.heightAnchor.constraint(equalToConstant: 20),
            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if settingSelection { return }
        model.select(row: table.selectedRow)
        showLayout()
    }

    @objc private func addOrRemove() {
        if addRemove.selectedSegment == 0 {
            model.addCopy()
            showLayouts()
            window?.makeFirstResponder(nameField)
            nameField.currentEditor()?.selectAll(nil)
        } else {
            model.deleteLayout()
            showLayouts()
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        // The field is left as typed: putting the tidied name back into it
        // would take away a space the moment it was typed.
        model.rename(to: nameField.stringValue)
        showRow()
    }

    private func zonesChanged(_ zones: [CGRect]) {
        model.setZones(zones)
        showRow()
    }

    @objc private func resetZones() {
        model.resetZones()
        showLayout()
        showRow()
    }

    /// Shift changes which way a click on the canvas splits a zone. Whatever
    /// has the keyboard passes the news up to here, the window's controller.
    override func flagsChanged(with event: NSEvent) {
        canvas.shiftChanged(event.modifierFlags.contains(.shift))
        super.flagsChanged(with: event)
    }

    /// A small picture of a layout for the list.
    static func thumbnail(of layout: ZoneLayout, size: CGSize) -> NSImage {
        // Drawn when shown, so the colors follow light and dark mode.
        NSImage(size: size, flipped: true) { rect in
            NSColor.secondaryLabelColor.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
            NSColor.controlAccentColor.withAlphaComponent(0.75).setFill()
            for zone in layout.zones {
                let r = CGRect(x: rect.minX + zone.minX * rect.width, y: rect.minY + zone.minY * rect.height,
                               width: zone.width * rect.width, height: zone.height * rect.height)
                NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 1.5, yRadius: 1.5).fill()
            }
            return true
        }
    }
}

/// Draws a layout in the shape of its display and, for a layout someone
/// made, edits it with the mouse, as `ZoneCanvasModel` decides.
final class ZoneCanvas: NSView {
    private(set) var model = ZoneCanvasModel()
    /// Called with the zones after each change made with the mouse.
    var onChange: (([CGRect]) -> Void)?

    private var trackingArea: NSTrackingArea?
    /// What the menu last opened offers, by the tag of each of its items.
    private var choices: [ZoneCanvasModel.Choice] = []

    override var isFlipped: Bool { true }

    func show(_ zones: [CGRect], editable: Bool, screenSize: CGSize) {
        // A menu still open belongs to the zones it was opened on.
        choices = []
        change { $0.show(zones, editable: editable, screenSize: screenSize); return false }
    }

    func shiftChanged(_ shift: Bool) {
        change { $0.shiftChanged(shift); return false }
    }

    /// Lets the model act, draws it again if that changed anything, and
    /// passes the zones on if `act` says they are to be saved.
    private func change(_ act: (inout ZoneCanvasModel) -> Bool) {
        let before = model
        model.viewSize = bounds.size
        let save = act(&model)
        if model != before {
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
        if save { onChange?(model.zones) }
    }

    // MARK: - Mouse

    private func point(_ event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    private func shift(_ event: NSEvent) -> Bool {
        event.modifierFlags.contains(.shift)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited,
                                                         .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        model.viewSize = bounds.size
        for (rect, cursor) in model.cursorRects {
            addCursorRect(rect, cursor: cursor == .leftRight ? .resizeLeftRight : .resizeUpDown)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        change { $0.pointerMoved(to: point(event), shift: shift(event)); return false }
    }

    override func mouseExited(with event: NSEvent) {
        change { $0.pointerLeft(); return false }
    }

    override func mouseDown(with event: NSEvent) {
        change { $0.mouseDown(at: point(event), shift: shift(event)) }
    }

    override func mouseDragged(with event: NSEvent) {
        change { $0.mouseDragged(to: point(event)); return false }
    }

    override func mouseUp(with event: NSEvent) {
        change { $0.mouseUp(at: point(event), shift: shift(event)) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        model.viewSize = bounds.size
        choices = model.choices(at: point(event))
        if choices.isEmpty { return nil }
        let menu = NSMenu()
        for (index, choice) in choices.enumerated() {
            // Deleting comes last, set apart from the merges if there are any.
            if choice == choices.last, index > 0 { menu.addItem(.separator()) }
            let item = NSMenuItem(title: choice.title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        return menu
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard choices.indices.contains(sender.tag) else { return }
        let choice = choices[sender.tag]
        change { $0.apply(choice) }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        model.viewSize = bounds.size
        let screen = model.screenRect
        let accent = NSColor.controlAccentColor
        NSColor.underPageBackgroundColor.setFill()
        let desk = NSBezierPath(roundedRect: screen, xRadius: 6, yRadius: 6)
        desk.fill()
        NSColor.separatorColor.setStroke()
        desk.stroke()

        for (i, zone) in model.zones.enumerated() {
            let r = model.viewRect(zone).insetBy(dx: 3, dy: 3)
            let path = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            accent.withAlphaComponent(model.litZone == i ? 0.3 : 0.18).setFill()
            path.fill()
            accent.withAlphaComponent(0.8).setStroke()
            path.lineWidth = 1.5
            path.stroke()
            drawCentered("\(i + 1)", in: r, size: min(28, r.height / 3, r.width / 2), color: .labelColor)
        }
        if model.zones.isEmpty {
            drawCentered(model.editable ? say("No zones. Click Reset to One Zone to start again.") : say("No zones"),
                         in: screen, size: 13, color: .secondaryLabelColor)
        }

        if let line = model.splitLine { drawLine(from: line.from, to: line.to, width: 2, dashed: true) }
        if let line = model.dividerLine { drawLine(from: line.from, to: line.to, width: 4, dashed: false) }
    }

    private func drawLine(from start: CGPoint, to end: CGPoint, width: CGFloat, dashed: Bool) {
        let path = NSBezierPath()
        path.move(to: start)
        path.line(to: end)
        path.lineWidth = width
        path.lineCapStyle = .round
        if dashed { path.setLineDash([6, 4], count: 2, phase: 0) }
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }

    private func drawCentered(_ text: String, in rect: CGRect, size: CGFloat, color: NSColor) {
        guard size >= 8 else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: color.withAlphaComponent(0.7),
        ]
        let string = text as NSString
        let measured = string.size(withAttributes: attributes)
        guard measured.width <= rect.width else { return }
        string.draw(at: CGPoint(x: rect.midX - measured.width / 2, y: rect.midY - measured.height / 2),
                    withAttributes: attributes)
    }
}
