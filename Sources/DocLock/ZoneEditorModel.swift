// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

// What the zone editor's window does, with no dependency on a window, so it
// can be tested with made-up displays (see Tests/EditorTests.swift). The
// window that shows it is in ZoneEditor.swift.

import CoreGraphics
import Foundation

/// A display as the editor lists it.
struct EditorScreen: Equatable {
    let uuid: String
    let name: String
    let bounds: CGRect
    /// The size of the part windows may use, which gives the canvas its shape.
    let usable: CGSize
}

/// The editor's choices: a display, and the layout that display uses. Choosing
/// a layout puts it to use on the display straight away, as does every change
/// to it.
///
/// Which layout that is can change behind the editor's back: one can be
/// chosen for the display in the Settings window while the editor is open.
/// So the layout shown is kept here, and changes only when the window is
/// told to show another. A change is then never made to a layout other than
/// the one on show.
final class ZoneEditorModel {
    static var presetHint: String { say("Built-in layouts can’t be changed. Click + to make a copy you can edit.") }
    static var customHint: String {
        say("Click a zone to split it in two side by side, or hold Shift to split it top and bottom. Drag a line between zones to move it. Right-click a zone to merge or delete it.")
    }
    /// The shape of the canvas while there is no display to take it from.
    static let fallbackSize = CGSize(width: 16, height: 10)
    static var unnamed: String { say("Untitled Layout") }

    private let store: ZoneLayoutStore
    private(set) var screens: [EditorScreen] = []
    private(set) var layouts: [ZoneLayout] = []
    private var screenUUID: String?
    /// The id of the layout shown: the one the display used when last read.
    private var shownID: String?
    /// True while the store is being changed from here, which is no news.
    private var writing = false
    /// Called when the layouts, or the one to show, were changed by
    /// something else, so that the window can show them as they now are.
    var onOutsideChange: () -> Void = {}

    init(store: ZoneLayoutStore) {
        self.store = store
        read()
        store.listen { [weak self] in self?.storeChanged() }
    }

    /// Reads the layouts, and which of them the display uses.
    private func read() {
        layouts = store.all
        shownID = screen.map { store.layout(forDisplay: $0.uuid, bounds: $0.bounds).id }
    }

    /// Changes the store, and takes what is shown from it afterwards.
    private func write(_ change: () -> Void) {
        writing = true
        change()
        writing = false
        read()
    }

    /// The store says something may have changed. If that was not done from
    /// here, and it changes what is shown, the window is told.
    private func storeChanged() {
        if writing { return }
        let before = (layouts, shownID)
        read()
        if layouts != before.0 || shownID != before.1 { onOutsideChange() }
    }

    // MARK: - Displays

    /// Takes the displays connected now. Stays on the display it was on, or
    /// goes to `preferred` if that is given and connected, or else the first.
    func setScreens(_ screens: [EditorScreen], preferring preferred: String? = nil) {
        self.screens = screens
        let wanted = [preferred, screenUUID].compactMap { $0 }
        screenUUID = wanted.first { uuid in screens.contains { $0.uuid == uuid } } ?? screens.first?.uuid
        read()
    }

    /// The display whose layout is being chosen, if any is connected.
    var screen: EditorScreen? {
        screens.first { $0.uuid == screenUUID }
    }

    var screenIndex: Int? {
        screens.firstIndex { $0.uuid == screenUUID }
    }

    func chooseScreen(at index: Int) {
        guard screens.indices.contains(index) else { return }
        screenUUID = screens[index].uuid
        read()
    }

    // MARK: - Layouts

    /// The row of the layout the display uses, if a display is connected.
    var selectedRow: Int? {
        layouts.firstIndex { $0.id == shownID }
    }

    /// The layout the display uses.
    var layout: ZoneLayout? {
        selectedRow.map { layouts[$0] }
    }

    /// True if the layout shown is one someone made, which can be changed.
    var canEdit: Bool {
        layout.map { !$0.isPreset } ?? false
    }

    var hint: String {
        canEdit ? Self.customHint : Self.presetHint
    }

    var canvasSize: CGSize {
        screen?.usable ?? Self.fallbackSize
    }

    /// Puts the layout in a row to use on the display.
    func select(row: Int) {
        guard layouts.indices.contains(row), let screen else { return }
        write { store.choose(layouts[row].id, forDisplay: screen.uuid) }
    }

    /// True if a copy of the layout shown can be made: there is a layout,
    /// and room for one more.
    var canAdd: Bool {
        layout != nil && store.canAdd
    }

    /// Makes a copy of the layout shown, to be changed, and puts it to use.
    func addCopy() {
        guard let layout, let screen else { return }
        write {
            if let copy = store.duplicate(layout) { store.choose(copy.id, forDisplay: screen.uuid) }
        }
    }

    /// Deletes the layout shown, if it is one someone made: the store keeps
    /// the built-in ones whatever it is asked.
    func deleteLayout() {
        guard let layout else { return }
        write { store.delete(id: layout.id) }
    }

    func rename(to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces).cut(to: ZoneLayoutStore.longestName)
        change { $0.name = trimmed.isEmpty ? Self.unnamed : trimmed }
    }

    func setZones(_ zones: [CGRect]) {
        change { $0.zones = zones }
    }

    /// Starts the layout shown again from a single zone filling the display.
    func resetZones() {
        setZones([CGRect(x: 0, y: 0, width: 1, height: 1)])
    }

    /// Changes the layout shown, if it is one someone made: the store keeps
    /// the built-in ones as they are whatever it is asked.
    private func change(_ alter: (inout ZoneLayout) -> Void) {
        guard var layout else { return }
        alter(&layout)
        write { store.update(layout) }
    }
}
