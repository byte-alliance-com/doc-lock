// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit

/// The Settings window: every setting that is not wanted often enough to be
/// in the menu, in four panes, and a fifth that says which Doc Lock this is
/// and where to turn about it. What it shows is decided in
/// SettingsModel.swift. This shows it, and passes on what is done with it
/// as commands, the same ones the menu sends. A change takes effect as it is
/// made, so there is nothing to confirm or to cancel.
final class SettingsWindow: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate,
                            NSTextViewDelegate {
    /// How wide the window is unless a pane needs more, and how wide the
    /// small words under a setting may run, in points.
    static let width: CGFloat = 640
    static let captionWidth: CGFloat = 390
    /// How wide the name of a display may run before a setting of its
    /// own, and a list of displays or of layouts, whose names are whatever
    /// the displays say and the person typed. However long those are, the
    /// window stays the width it was.
    static let nameWidth: CGFloat = 240
    static let listWidth: CGFloat = 260
    /// The size of the small pictures of layouts in the lists of them.
    static let thumbnailSize = CGSize(width: 24, height: 15)
    /// How wide the sliders for the space around zones are.
    static let sliderWidth: CGFloat = 220
    /// How wide the words of the About pane run, and how large Doc Lock's
    /// icon is above them.
    static let aboutWidth: CGFloat = 420
    static let aboutIconSize: CGFloat = 80

    /// Called with whatever is asked for.
    var onCommand: (Command) -> Void = { _ in }
    /// Called when what is shown may be out of date and is about to matter:
    /// as the window comes to the front, and before the apps that are open
    /// are listed.
    var onLook: () -> Void = {}
    /// Called with true as one of the window's lists opens, and with false
    /// when it has closed. Only one of them can be open at a time.
    var onMenu: (Bool) -> Void = { _ in }

    /// What the window shows.
    private(set) var shown: SettingsContent?
    /// The apps in the list, in its order.
    private var apps: [ExcludedApp] = []
    /// An app's icon, by the app's identifier.
    private let icon: (String) -> NSImage
    /// Opens a menu beside a view.
    private let popUp: (NSMenu, NSView) -> Void
    private let renderer = MenuRenderer()
    private let panel: NSWindow
    private let tabs = PaneSwitcher()
    /// The panes, in the order of `SettingsPane`.
    private var panes: [NSView] = []

    // General.
    let launchAtLoginCheck = NSButton(checkboxWithTitle: say("Launch at login"), target: nil, action: nil)
    /// How often to look for a newer version.
    let updateFrequencyPopup = NSPopUpButton()
    let copyDiagnosticsButton = NSButton(title: say("Copy Diagnostics"), target: nil, action: nil)
    /// The rows about looking for a newer version, which are only there if
    /// this copy of Doc Lock has somewhere to ask.
    private var updateRows: [NSGridRow] = []

    // The Dock.
    let lockCheck = NSButton(checkboxWithTitle: say("Lock the Dock to one display"), target: nil, action: nil)
    let dockPopup = NSPopUpButton()
    let map = DisplayMapView()
    let dockHint = SettingsWindow.caption("", width: SettingsContent.mapSize.width)
    let dockStatus = NSTextField(wrappingLabelWithString: "")
    private var dockHintRow: NSGridRow?

    // Snapping.
    let snapCheck = NSButton(checkboxWithTitle: say("Snap windows to zones"), target: nil, action: nil)
    let modifierPopup = NSPopUpButton()
    let otherButtonCheck = NSButton(checkboxWithTitle: say("Right or middle click toggles zones during a drag"),
                                    target: nil, action: nil)
    let everyDisplayRadio = NSButton(radioButtonWithTitle: say("Every display"), target: nil, action: nil)
    let pointerDisplayRadio = NSButton(radioButtonWithTitle: say("The display under the pointer"), target: nil, action: nil)
    let restoreSizeCheck = NSButton(checkboxWithTitle: say("Restore a window’s size when dragged out of a zone"),
                                    target: nil, action: nil)
    let putBackCheck = NSButton(checkboxWithTitle: say("Put windows back when a display returns"), target: nil, action: nil)
    let appTable = NSTableView()
    /// The plus opens a menu of the apps that are open, to add one to the
    /// list. The minus takes the selected one away.
    let addRemove = NSSegmentedControl()
    /// What the settings of the Snapping pane are called. They are dimmed
    /// with the settings while snapping is off.
    private var snapLabels: [NSTextField] = []

    // Zones.
    /// A display's row: what the display is called, a picture of the layout
    /// it uses, and the list of layouts to choose from.
    private struct DisplayRow {
        let row: NSGridRow
        let title: NSTextField?
        let preview: NSImageView
        let popup: NSPopUpButton
    }
    /// The rows made so far, and how many of them have a display in them.
    /// A row is made the first time there is a display to put in it, and
    /// after that only changed and hidden, never taken away: a list that is
    /// open stays there to be chosen from, whatever becomes of its display
    /// meanwhile.
    private var displayRows: [DisplayRow] = []
    private var displaysListed = 0
    /// Each display's list of layouts and the picture of the one it uses,
    /// in the order the displays are listed in.
    var layoutPopups: [NSPopUpButton] { displayRows.prefix(displaysListed).map(\.popup) }
    var layoutPreviews: [NSImageView] { displayRows.prefix(displaysListed).map(\.preview) }
    let editZonesButton = NSButton(title: say("Edit Zones…"), target: nil, action: nil)
    /// How much space to leave between zones, and at the edges of the
    /// screen: a slider for each, with what it is set to said beside it.
    let gapSlider = SettingsWindow.spaceSlider()
    let marginSlider = SettingsWindow.spaceSlider()
    let gapValue = SettingsWindow.spaceValue()
    let marginValue = SettingsWindow.spaceValue()
    private let zonesForm = Form()
    private var editRow: NSGridRow?

    // About.
    let aboutIcon = NSImageView()
    let aboutName = NSTextField(labelWithString: "Doc Lock")
    let aboutVersion = NSTextField(labelWithString: "")
    /// Where to turn about Doc Lock, with its links.
    private let aboutWords = LinkedText(width: SettingsWindow.aboutWidth)
    var aboutText: NSTextView { aboutWords.view }
    /// The links among those words as they are on show.
    private var aboutLinks: [AboutLink] = []
    let aboutCopyright = NSTextField(labelWithString: "")

    /// The buttons that each ask for one thing, and for those that are
    /// switches, what says whether they are on.
    private lazy var buttons: [(button: NSButton, command: Command, isOn: KeyPath<SettingsContent, Bool>?)] = [
        (launchAtLoginCheck, .toggleLaunchAtLogin, \.launchAtLogin),
        (copyDiagnosticsButton, .copyDiagnostics, nil),
        (lockCheck, .toggleLock, \.lockEnabled),
        (snapCheck, .toggleSnap, \.snapEnabled),
        (otherButtonCheck, .toggleOtherButton, \.otherButtonToggles),
        (restoreSizeCheck, .toggleRestoreSize, \.restoresSize),
        (putBackCheck, .togglePutBack, \.putsWindowsBack),
        (editZonesButton, .editZones, nil),
    ]
    /// What is switched off with snapping.
    private lazy var snapControls: [NSControl] = [modifierPopup, otherButtonCheck, everyDisplayRadio, pointerDisplayRadio,
                                                  restoreSizeCheck, putBackCheck, appTable]

    /// - Parameters:
    ///   - icon: Finds an app's icon by the app's identifier.
    ///   - popUp: Opens a menu beside a view, and comes back when it has
    ///     closed.
    init(icon: @escaping (String) -> NSImage, popUp: @escaping (NSMenu, NSView) -> Void) {
        self.icon = icon
        self.popUp = popUp
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 300),
                         styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        // Not something for macOS to bring back when Doc Lock next starts,
        // nor to keep a picture of on disk meanwhile.
        panel.isRestorable = false
        super.init(window: panel)
        panel.delegate = self
        renderer.onCommand = { [weak self] in self?.onCommand($0) }
        map.onChoose = { [weak self] in self?.onCommand(.keepDock(onDisplay: $0)) }
        for (button, _, _) in buttons {
            button.target = self
            button.action = #selector(pressed(_:))
        }

        panes = [generalPane(), dockPane(), snappingPane(), zonesPane(), aboutPane()]
        tabs.tabStyle = .toolbar
        // The window is made to fit each pane as it is switched to, which
        // is all the movement there should be.
        tabs.transitionOptions = []
        for (pane, view) in zip(SettingsPane.allCases, panes) {
            let controller = NSViewController()
            controller.view = view
            let item = NSTabViewItem(viewController: controller)
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbolName, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        panel.contentViewController = tabs
        panel.toolbarStyle = .preference
        tabs.onSwitch = { [weak self] in self?.paneChanged(to: $0) }
        paneChanged(to: pane)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: - The panes

    /// The pane on show.
    private(set) var pane = SettingsPane.general

    /// Switches to a pane, as a click in the toolbar does.
    func select(_ pane: SettingsPane) {
        tabs.selectedTabViewItemIndex = pane.rawValue
    }

    private func paneChanged(to pane: SettingsPane) {
        self.pane = pane
        panel.title = pane.title
        fit(animated: panel.isVisible)
    }

    /// Makes the window as tall as the pane on show needs and as wide as
    /// the widest pane needs, with its top left corner kept where it is.
    private func fit(animated: Bool) {
        let size = NSSize(width: panes.reduce(Self.width) { max($0, $1.fittingSize.width) },
                          height: panes[pane.rawValue].fittingSize.height)
        var frame = panel.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: panel.frame.minX, y: panel.frame.maxY - frame.height)
        if frame != panel.frame { panel.setFrame(frame, display: true, animate: animated) }
    }

    /// A form, or whatever else a pane holds, in the middle of it.
    private static func pane(holding grid: NSView) -> NSView {
        let pane = NSView()
        grid.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(grid)
        // The window is made to fit the pane, but for a moment as panes are
        // switched it does not. So what gives the pane its size is wanted
        // very much, and not demanded.
        let sizing = [
            pane.widthAnchor.constraint(greaterThanOrEqualToConstant: width),
            grid.leadingAnchor.constraint(greaterThanOrEqualTo: pane.leadingAnchor, constant: 24),
            grid.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -26),
        ]
        sizing.forEach { $0.priority = NSLayoutConstraint.Priority(999) }
        NSLayoutConstraint.activate(sizing + [
            grid.centerXAnchor.constraint(equalTo: pane.centerXAnchor),
            grid.topAnchor.constraint(equalTo: pane.topAnchor, constant: 24),
        ])
        return pane
    }

    /// Keeps a list to `listWidth`. What is chosen in it is cut short at
    /// the end if it is longer than that, and the open list shows it whole.
    private static func limit(_ popup: NSPopUpButton) {
        popup.lineBreakMode = .byTruncatingTail
        popup.widthAnchor.constraint(lessThanOrEqualToConstant: listWidth).isActive = true
    }

    /// Small words that go under a setting, to say more about it.
    private static func caption(_ text: String, width: CGFloat = captionWidth) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .secondaryLabelColor
        field.isSelectable = false
        field.preferredMaxLayoutWidth = width
        field.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        return field
    }

    private func generalPane() -> NSView {
        let form = Form()
        copyDiagnosticsButton.bezelStyle = .rounded
        form.add(say("Startup:"), launchAtLoginCheck)
        updateRows = [
            form.add(say("Updates:"), updateFrequencyPopup, above: 16),
            form.add(nil, Self.caption(say("How often Doc Lock looks for a newer version. Nothing is installed until you choose Update Now.")), above: 5),
        ]
        form.rule()
        form.add(say("Diagnostics:"), copyDiagnosticsButton)
        form.add(nil, Self.caption(say("Puts a record of what Doc Lock has done since it started on the clipboard, to paste into a message to support. It names no display, app or window.")), above: 5)
        return Self.pane(holding: form.grid)
    }

    private func dockPane() -> NSView {
        let form = Form()
        dockStatus.isSelectable = false
        dockStatus.preferredMaxLayoutWidth = SettingsContent.mapSize.width
        dockStatus.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsContent.mapSize.width).isActive = true
        Self.limit(dockPopup)
        form.add(nil, lockCheck)
        form.add(say("Keep Dock on:"), dockPopup, above: 16)
        form.add(nil, map).rowAlignment = .none
        dockHintRow = form.add(nil, dockHint, above: 5)
        form.rule()
        form.add(say("Status:"), dockStatus)
        return Self.pane(holding: form.grid)
    }

    private func snappingPane() -> NSView {
        let form = Form()
        for radio in [everyDisplayRadio, pointerDisplayRadio] {
            radio.target = self
            radio.action = #selector(showZonesChosen(_:))
        }

        appTable.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app")))
        appTable.headerView = nil
        appTable.rowHeight = 24
        appTable.style = .fullWidth
        appTable.dataSource = self
        appTable.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = appTable
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.widthAnchor.constraint(equalToConstant: 300).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 104).isActive = true

        addRemove.segmentCount = 2
        addRemove.trackingMode = .momentary
        addRemove.setImage(NSImage(named: NSImage.addTemplateName), forSegment: 0)
        addRemove.setImage(NSImage(named: NSImage.removeTemplateName), forSegment: 1)
        addRemove.setToolTip(say("Add an app that is open"), forSegment: 0)
        addRemove.setToolTip(say("Remove the selected app"), forSegment: 1)
        addRemove.target = self
        addRemove.action = #selector(addOrRemove)

        form.add(nil, snapCheck)
        form.add(say("Snap while holding:"), modifierPopup, above: 16)
        form.add(nil, otherButtonCheck, above: 10)
        form.add(say("Show zones on:"), everyDisplayRadio, above: 16)
        form.add(nil, pointerDisplayRadio, above: 7)
        form.rule()
        form.add(say("Windows:"), restoreSizeCheck)
        form.add(nil, putBackCheck, above: 8)
        form.rule()
        let list = form.add(say("Don’t snap windows of:"), scroll)
        list.rowAlignment = .none
        list.yPlacement = .top
        form.add(nil, addRemove, above: 6).rowAlignment = .none
        snapLabels = form.labels
        return Self.pane(holding: form.grid)
    }

    private func zonesPane() -> NSView {
        editZonesButton.bezelStyle = .rounded
        // The displays are listed above this, once they are known.
        editRow = zonesForm.add(nil, editZonesButton)
        zonesForm.add(nil, Self.caption(say("Each display keeps its own layout, and gets it back when it is connected again.")),
                      above: 5)
        zonesForm.rule()
        let spaces = [
            (say("Space between zones:"), gapSlider, gapValue),
            (say("Space at screen edges:"), marginSlider, marginValue),
        ]
        for (title, slider, value) in spaces {
            let row = zonesForm.add(title, Self.line(slider, value))
            row.rowAlignment = .none
            row.yPlacement = .center
            slider.target = self
            slider.action = #selector(spaceChosen(_:))
            // A slider says only how far along it is, so VoiceOver is told
            // what the setting is called. It is the cell that stands for a
            // slider there, and a name given to the slider itself is not
            // one the cell has.
            slider.cell?.setAccessibilityLabel(title)
        }
        return Self.pane(holding: zonesForm.grid)
    }

    /// A slider for an amount of space: from none to the most there may
    /// be, with a mark for every point.
    private static func spaceSlider() -> NSSlider {
        let slider = NSSlider(value: 0, minValue: 0, maxValue: Double(ZoneSpacing.limit), target: nil, action: nil)
        // Only the marks can be chosen, so the amount is a whole number of
        // points however the slider is moved.
        slider.numberOfTickMarks = Int(ZoneSpacing.limit) + 1
        slider.allowsTickMarkValuesOnly = true
        // It says where it is all the while it is dragged, and not only
        // once it is let go. The window is shown again whenever Doc Lock
        // has looked at the Mac, which would otherwise put a slider that
        // is being dragged back where it was.
        slider.isContinuous = true
        slider.widthAnchor.constraint(equalToConstant: sliderWidth).isActive = true
        return slider
    }

    /// Where the amount a slider is set to is said. It is as wide as the
    /// most there may be needs, and the amount ends where that would, so
    /// nothing beside it moves as the amount changes.
    private static func spaceValue() -> NSTextField {
        let field = NSTextField(labelWithString: SettingsContent.spaceText(ZoneSpacing.limit))
        field.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        field.alignment = .right
        field.widthAnchor.constraint(equalToConstant: ceil(field.fittingSize.width)).isActive = true
        field.stringValue = ""
        return field
    }

    /// A slider with what it is set to beside it.
    private static func line(_ slider: NSSlider, _ value: NSTextField) -> NSStackView {
        let line = NSStackView(views: [slider, value])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = 8
        return line
    }

    /// Not a form: what the About panel of an app says, one thing under
    /// another down the middle.
    private func aboutPane() -> NSView {
        aboutIcon.image = NSApplication.shared.applicationIconImage
        aboutIcon.imageScaling = .scaleProportionallyUpOrDown
        NSLayoutConstraint.activate([
            aboutIcon.widthAnchor.constraint(equalToConstant: Self.aboutIconSize),
            aboutIcon.heightAnchor.constraint(equalToConstant: Self.aboutIconSize),
        ])
        aboutName.font = .systemFont(ofSize: 20, weight: .semibold)
        for small in [aboutVersion, aboutCopyright] {
            small.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            small.textColor = .secondaryLabelColor
        }
        // To be copied into a message to support.
        aboutVersion.isSelectable = true
        aboutText.delegate = self

        let column = NSStackView(views: [aboutIcon, aboutName, aboutVersion, aboutText, aboutCopyright])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = 4
        column.setCustomSpacing(10, after: aboutIcon)
        column.setCustomSpacing(18, after: aboutVersion)
        column.setCustomSpacing(18, after: aboutText)
        return Self.pane(holding: column)
    }

    // MARK: - Showing

    /// Shows `content`, and fits the window to it. Bringing the window
    /// forward is left to the caller.
    ///
    /// The switches and the sliders are set every time, since a click
    /// changes one whether or not what it asked for came about. The lists
    /// are only made again when what they list has changed, so that one
    /// that is open stays as it is.
    func show(_ content: SettingsContent) {
        let before = shown
        shown = content
        for (button, _, isOn) in buttons {
            if let isOn { button.state = content[keyPath: isOn] ? .on : .off }
        }

        // General.
        updateRows.forEach { $0.isHidden = !content.offersUpdates }
        list(content.frequencyEntries, in: updateFrequencyPopup, unless: before?.frequencyEntries, selecting: content.frequencyIndex)

        // The Dock.
        list(content.dockEntries, in: dockPopup, unless: before?.dockEntries, selecting: content.dockIndex)
        map.shown = content
        dockHint.stringValue = content.dockHint ?? ""
        dockHintRow?.isHidden = content.dockHint == nil
        dockStatus.stringValue = content.statusText

        // Snapping.
        list(content.modifierEntries, in: modifierPopup, unless: before?.modifierEntries, selecting: content.modifierIndex)
        everyDisplayRadio.state = content.pointerDisplayOnly ? .off : .on
        pointerDisplayRadio.state = content.pointerDisplayOnly ? .on : .off
        snapControls.forEach { $0.isEnabled = content.snapEnabled }
        snapLabels.forEach { $0.textColor = content.snapEnabled ? .labelColor : .disabledControlTextColor }
        if before?.excludedApps != content.excludedApps || before?.snapEnabled != content.snapEnabled {
            listApps(content.excludedApps)
        }
        showAddRemove()

        // Zones.
        if before?.zoneRows != content.zoneRows || before?.layouts != content.layouts {
            listDisplays(content.zoneRows, layouts: content.layouts, after: before)
        }
        gapSlider.doubleValue = Double(content.spacing.gap)
        gapValue.stringValue = content.gapText
        marginSlider.doubleValue = Double(content.spacing.margin)
        marginValue.stringValue = content.marginText

        // About.
        if before?.about != content.about { showAbout(content.about) }

        fit(animated: false)
    }

    /// Says which Doc Lock this is and where to turn about it. The words
    /// that lead somewhere are links.
    private func showAbout(_ about: AboutContent) {
        aboutVersion.stringValue = about.versionText
        aboutCopyright.stringValue = about.copyright ?? ""
        // With nothing to say it takes up no room.
        aboutCopyright.isHidden = about.copyright == nil

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.paragraphSpacing = 10
        let words = NSMutableAttributedString(string: about.words, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style,
        ])
        aboutLinks = about.links
        for link in aboutLinks { words.addAttribute(.link, value: link.place.url, range: link.range) }
        aboutWords.show(words)
    }

    /// Lists `entries` in a pop-up button, unless they are `listed` there
    /// already, and shows which of them is chosen. Each line carries its
    /// own command, so that one chosen from a list that has since been
    /// made again still asks for what it said. `images` are only asked for
    /// if the list is made, and go beside its lines.
    private func list(_ entries: [MenuEntry], in popup: NSPopUpButton, unless listed: [MenuEntry]?, selecting index: Int?,
                      images: @autoclosure () -> [NSImage] = []) {
        if listed != entries {
            let menu = NSMenu()
            menu.delegate = self
            renderer.fill(menu, with: entries)
            for (item, image) in zip(menu.items, images()) { item.image = image }
            // The list that was there is kept until whatever is going on
            // now is over. This may be what one of its own lines asked
            // for, and then AppKit is not done with that line or its menu.
            if let old = popup.menu { _ = Unmanaged.passRetained(old).autorelease() }
            popup.menu = menu
        }
        popup.selectItem(at: index ?? -1)
    }

    /// Lists the displays in the Zones pane again, each with its layout.
    /// `before` is what the pane showed until now. A display's list is
    /// only made again if it is to be another list, or the layouts
    /// pictured in it have changed: choosing a layout from it changes
    /// neither.
    private func listDisplays(_ rows: [ZoneRow], layouts: [ZoneLayout], after before: SettingsContent?) {
        while displayRows.count < rows.count { displayRows.append(makeDisplayRow()) }
        displaysListed = rows.count
        // What the rows list now, for as many of them as had a display.
        var listed: [ZoneRow] = []
        if let before, before.layouts == layouts { listed = before.zoneRows }
        lazy var small = layouts.map { ZoneEditor.thumbnail(of: $0, size: Self.thumbnailSize) }
        for (index, (made, row)) in zip(displayRows, rows).enumerated() {
            made.title?.stringValue = row.title
            made.preview.image = ZoneEditor.thumbnail(of: row.layout, size: row.previewSize)
            list(row.entries, in: made.popup, unless: index < listed.count ? listed[index].entries : nil,
                 selecting: row.index, images: small)
        }
        // A row with no display in it takes up no room.
        for (index, made) in displayRows.enumerated() { made.row.isHidden = index >= rows.count }
        editRow?.topPadding = rows.isEmpty ? 0 : 16
    }

    /// Adds a row for one more display, under those there are, to be filled in.
    private func makeDisplayRow() -> DisplayRow {
        let preview = NSImageView()
        preview.widthAnchor.constraint(equalToConstant: SettingsContent.previewRoom.width).isActive = true
        let popup = NSPopUpButton()
        Self.limit(popup)
        let line = NSStackView(views: [preview, popup])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = 10
        let row = zonesForm.insert("", line, at: displayRows.count, above: 12)
        row.rowAlignment = .none
        row.yPlacement = .center
        let title = row.cell(at: 0).contentView as? NSTextField
        // A display may call itself anything, at any length. Its name is cut
        // short in the middle, which leaves the end that tells two of a
        // kind apart, and can be read in full by resting the pointer on it.
        title?.lineBreakMode = .byTruncatingMiddle
        title?.allowsExpansionToolTips = true
        title?.widthAnchor.constraint(lessThanOrEqualToConstant: Self.nameWidth).isActive = true
        return DisplayRow(row: row, title: title, preview: preview, popup: popup)
    }

    // MARK: - The apps left alone

    /// Lists the apps again, and keeps the one that was selected selected
    /// if it is still among them.
    private func listApps(_ listed: [ExcludedApp]) {
        let selected = apps.indices.contains(appTable.selectedRow) ? apps[appTable.selectedRow].id : nil
        apps = listed
        appTable.reloadData()
        let row = apps.firstIndex { $0.id == selected }
        appTable.selectRowIndexes(row.map { IndexSet(integer: $0) } ?? IndexSet(), byExtendingSelection: false)
    }

    /// The minus button takes the selected app away, so it needs one.
    private func showAddRemove() {
        let enabled = shown?.snapEnabled == true
        addRemove.setEnabled(enabled, forSegment: 0)
        addRemove.setEnabled(enabled && appTable.selectedRow >= 0, forSegment: 1)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        apps.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        // The list may ask about a row that has just gone.
        guard apps.indices.contains(row) else { return nil }
        let id = NSUserInterfaceItemIdentifier("appCell")
        let cell = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView ?? makeCell(id)
        let enabled = shown?.snapEnabled == true
        cell.textField?.stringValue = apps[row].name
        cell.textField?.textColor = enabled ? .labelColor : .disabledControlTextColor
        cell.imageView?.image = icon(apps[row].id)
        cell.imageView?.isEnabled = enabled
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
            image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 18),
            image.heightAnchor.constraint(equalToConstant: 18),
            text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 7),
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        showAddRemove()
    }

    @objc private func addOrRemove() {
        if addRemove.selectedSegment == 0 {
            // Which apps are open is looked into now, and not before.
            onLook()
            let menu = NSMenu()
            menu.delegate = self
            renderer.fill(menu, with: shown?.addEntries ?? [])
            popUp(menu, addRemove)
        } else if apps.indices.contains(appTable.selectedRow) {
            // Not with nothing selected, whatever sent this.
            onCommand(.toggleExclusion(apps[appTable.selectedRow]))
        }
    }

    // MARK: - Lists that open

    // Every list the window opens is a menu, and says here that it opens
    // and that it has closed.

    /// The list that is open. It is held on to for as long as it is, so
    /// that it is still there to be chosen from if another has taken its
    /// place in the window meanwhile, as happens when a display is
    /// unplugged just then.
    private var openList: NSMenu?

    func menuWillOpen(_ menu: NSMenu) {
        openList = menu
        onMenu(true)
    }

    func menuDidClose(_ menu: NSMenu) {
        // The line chosen from it is dealt with after this, so it is kept
        // for that long too.
        _ = Unmanaged.passRetained(menu).autorelease()
        openList = nil
        onMenu(false)
    }

    // MARK: - Links

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        // Only where the words on show lead, which is where Doc Lock was
        // built to lead. What is passed on is which of those places it is,
        // never an address.
        if let url = link as? URL, let place = aboutLinks.first(where: { $0.place.url == url })?.place {
            onCommand(.follow(place))
        }
        // Whatever was clicked, AppKit is told that it has been dealt with,
        // so that it opens nothing by itself.
        return true
    }

    // MARK: - What is done

    @objc private func pressed(_ sender: NSButton) {
        if let command = buttons.first(where: { $0.button === sender })?.command { onCommand(command) }
    }

    @objc private func showZonesChosen(_ sender: NSButton) {
        onCommand(.showZonesOnPointerDisplayOnly(sender === pointerDisplayRadio))
    }

    @objc private func spaceChosen(_ sender: NSSlider) {
        let points = CGFloat(sender.doubleValue)
        let between = sender === gapSlider
        // A slider says where it is the whole time it is dragged, and only
        // a point more or less is anything to ask for.
        guard points != (between ? shown?.spacing.gap : shown?.spacing.margin) else { return }
        onCommand(between ? .setGap(points) : .setMargin(points))
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // The apps that are open, and whether Doc Lock starts at login, may
        // have changed while the window was not being looked at.
        onLook()
    }
}

private extension SettingsPane {
    /// The symbol that stands for the pane in the toolbar.
    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .dock: return "dock.rectangle"
        case .snapping: return "macwindow.on.rectangle"
        case .zones: return "rectangle.split.3x1"
        case .about: return "info.circle"
        }
    }
}

/// The panes of the window, switched between in its toolbar.
private final class PaneSwitcher: NSTabViewController {
    /// Called with the pane that has been switched to.
    var onSwitch: ((SettingsPane) -> Void)?

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        // The panes are in the order of `SettingsPane`.
        if let pane = SettingsPane(rawValue: selectedTabViewItemIndex) { onSwitch?(pane) }
    }
}

/// Words, some of which lead somewhere when they are clicked, in a view of
/// a width that is given and as tall as the words then need. They can be
/// selected, to be copied.
private final class LinkedText {
    let view: NSTextView
    private let storage = NSTextStorage()
    private let layout = NSLayoutManager()
    private let container: NSTextContainer
    private let height: NSLayoutConstraint

    init(width: CGFloat) {
        container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        // The words run from one side of the view to the other.
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 0), textContainer: container)
        height = view.heightAnchor.constraint(equalToConstant: 0)
        view.isEditable = false
        // Which is also what lets a link be clicked.
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        // How large it is is settled here, and not by the view itself.
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([view.widthAnchor.constraint(equalToConstant: width), height])
    }

    /// Shows `words`, and makes the view as tall as they need.
    func show(_ words: NSAttributedString) {
        storage.setAttributedString(words)
        layout.ensureLayout(for: container)
        height.constant = ceil(layout.usedRect(for: container).height)
    }
}

/// A form of two columns: what a setting is called, and the setting.
private final class Form {
    let grid = NSGridView(numberOfColumns: 2, rows: 0)

    init() {
        grid.rowSpacing = 0
        grid.columnSpacing = 8
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
    }

    /// What the settings are called, from the top down.
    var labels: [NSTextField] {
        (0..<grid.numberOfRows).compactMap { grid.cell(atColumnIndex: 0, rowIndex: $0).contentView as? NSTextField }
    }

    /// Adds a setting under those before it, `above` points below them,
    /// with what it is called, if anything, before it.
    @discardableResult
    func add(_ title: String?, _ control: NSView, above: CGFloat = 12) -> NSGridRow {
        insert(title, control, at: grid.numberOfRows, above: above)
    }

    /// Puts a setting in as the row at `index`.
    @discardableResult
    func insert(_ title: String?, _ control: NSView, at index: Int, above: CGFloat) -> NSGridRow {
        var cells = [NSGridCell.emptyContentView, control]
        if let title {
            let label = NSTextField(labelWithString: title)
            label.alignment = .right
            cells[0] = label
        }
        let row = grid.insertRow(at: index, with: cells)
        row.topPadding = index == 0 ? 0 : above
        return row
    }

    /// A line across the form.
    func rule() {
        let line = NSBox()
        line.boxType = .separator
        let row = grid.addRow(with: [line])
        grid.mergeCells(inHorizontalRange: NSRange(location: 0, length: 2),
                        verticalRange: NSRange(location: grid.numberOfRows - 1, length: 1))
        row.rowAlignment = .none
        row.cell(at: 0).xPlacement = .fill
        row.topPadding = 16
        row.bottomPadding = 4
    }
}

/// The displays as they are arranged, with the Dock on the one it is on. A
/// click on a display chooses it to keep the Dock on. Where each display is
/// drawn, and which is at a point, is decided in SettingsModel.swift.
final class DisplayMapView: NSView {
    /// How thick the Dock is drawn, how far from the edge of its display,
    /// and how much of that edge it runs along.
    static let dockThickness: CGFloat = 7
    static let dockGap: CGFloat = 5
    static let dockShare: CGFloat = 0.42

    /// What is drawn.
    var shown: SettingsContent? {
        didSet { needsDisplay = true }
    }
    /// Called with the UUID of a display that is clicked.
    var onChoose: (String) -> Void = { _ in }
    /// The UUID of the display the mouse button went down on.
    private var pressed: String?

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { SettingsContent.mapSize }

    // MARK: - Mouse

    private func display(at event: NSEvent) -> String? {
        shown?.display(at: convert(event.locationInWindow, from: nil), in: bounds.size)
    }

    override func mouseDown(with event: NSEvent) {
        pressed = display(at: event)
    }

    override func mouseUp(with event: NSEvent) {
        // A click is on the display the button went down on, and came up on.
        if let display = display(at: event), display == pressed { onChoose(display) }
        pressed = nil
    }

    // MARK: - Drawing

    /// Where the Dock is drawn on a display that is drawn in `frame`.
    static func dock(in frame: CGRect, at edge: DockEdge) -> CGRect {
        let along = (edge.isLevel ? frame.width : frame.height) * dockShare
        switch edge {
        case .bottom:
            return CGRect(x: frame.midX - along / 2, y: frame.maxY - dockGap - dockThickness, width: along, height: dockThickness)
        case .left:
            return CGRect(x: frame.minX + dockGap, y: frame.midY - along / 2, width: dockThickness, height: along)
        case .right:
            return CGRect(x: frame.maxX - dockGap - dockThickness, y: frame.midY - along / 2, width: dockThickness, height: along)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let well = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor.quaternaryLabelColor.withAlphaComponent(0.06).setFill()
        well.fill()
        NSColor.separatorColor.setStroke()
        well.stroke()
        // Before anything is known, an empty picture.
        guard let shown else { return }
        for tile in shown.tiles(in: bounds.size) { draw(tile, dockAt: shown.dockEdge) }
    }

    private func draw(_ tile: DisplayTile, dockAt edge: DockEdge) {
        // A little apart from its neighbours.
        let frame = tile.frame.insetBy(dx: 1.5, dy: 1.5)
        let shape = NSBezierPath(roundedRect: frame, xRadius: 5, yRadius: 5)
        (tile.isChosen ? NSColor.selectedContentBackgroundColor : NSColor.secondaryLabelColor.withAlphaComponent(0.22)).setFill()
        shape.fill()
        if tile.standsIn {
            // Not the chosen display: outlined, and not filled.
            let outline = NSBezierPath(roundedRect: frame.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4)
            outline.lineWidth = 2
            outline.setLineDash([5, 3], count: 2, phase: 0)
            NSColor.controlAccentColor.setStroke()
            outline.stroke()
        }
        if tile.isMain {
            // The menu bar, which is how System Settings marks the main display.
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            NSColor.white.withAlphaComponent(tile.isChosen ? 0.85 : 0.6).setFill()
            CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: 5).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        if tile.hasDock {
            (tile.isChosen ? NSColor.white.withAlphaComponent(0.92) : NSColor.controlAccentColor).setFill()
            NSBezierPath(roundedRect: Self.dock(in: frame, at: edge), xRadius: 3, yRadius: 3).fill()
        }

        // Its name in the middle: on two lines if it needs them and there
        // is the height for them, cut short if there is still no room for
        // all of it, and clear of a Dock at the side.
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: tile.isChosen ? .semibold : .regular),
            .foregroundColor: tile.isChosen ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor,
            .paragraphStyle: style,
        ]
        let name = tile.name as NSString
        let dock = Self.dockGap + Self.dockThickness
        let line = name.size(withAttributes: attributes).height
        let lines: CGFloat = frame.height - 2 * dock >= 2 * line ? 2 : 1
        let width = max(frame.width - 8 - (tile.hasDock && !edge.isLevel ? 2 * dock : 0), 0)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let height = min(name.boundingRect(with: CGSize(width: width, height: lines * line), options: options,
                                           attributes: attributes).height, lines * line)
        name.draw(with: CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height),
                  options: options, attributes: attributes)
    }
}
