// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit

/// Turns the lines of a menu into a real menu, and what is chosen from it
/// back into a command. What the lines of the menu bar menu are is decided
/// in MenuModel.swift, and those of the menus in the Settings window in
/// SettingsModel.swift.
final class MenuRenderer: NSObject {
    /// Called with whatever is chosen.
    var onCommand: (Command) -> Void = { _ in }

    /// Replaces everything in `menu` with `entries`.
    func fill(_ menu: NSMenu, with entries: [MenuEntry]) {
        menu.removeAllItems()
        // Every line says for itself whether it can be chosen.
        menu.autoenablesItems = false
        for entry in entries { menu.addItem(item(for: entry)) }
    }

    private func item(for entry: MenuEntry) -> NSMenuItem {
        switch entry {
        case .separator:
            return .separator()
        case .note(let title):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            return item
        case .command(let title, let command, let checked, let key):
            let item = NSMenuItem(title: title, action: #selector(chosen(_:)), keyEquivalent: key)
            item.target = self
            item.representedObject = command
            item.state = checked ? .on : .off
            return item
        }
    }

    @objc private func chosen(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? Command else { return }
        onCommand(command)
    }
}

/// The menu bar Doc Lock would have if it showed one. It never does, being an
/// app with no icon in the Dock, but it is where macOS looks up what a key
/// pressed with Command means. Without it the zone editor's name field would
/// have no Cut, Copy, Paste, Select All or Undo, and no window of Doc Lock's
/// a Command-W.
enum HiddenMenuBar {
    static func make() -> NSMenu {
        let bar = NSMenu()
        add("Edit", to: bar, [
            ("Undo", Selector(("undo:")), "z", .command),
            ("Redo", Selector(("redo:")), "z", [.command, .shift]),
            ("Cut", #selector(NSText.cut(_:)), "x", .command),
            ("Copy", #selector(NSText.copy(_:)), "c", .command),
            ("Paste", #selector(NSText.paste(_:)), "v", .command),
            ("Select All", #selector(NSText.selectAll(_:)), "a", .command),
        ])
        add("Window", to: bar, [
            ("Close", #selector(NSWindow.performClose(_:)), "w", .command),
        ])
        return bar
    }

    /// Adds a menu of commands that go to whatever has the keyboard.
    private static func add(_ title: String, to bar: NSMenu,
                            _ commands: [(title: String, action: Selector, key: String, modifiers: NSEvent.ModifierFlags)]) {
        let menu = NSMenu(title: title)
        for command in commands {
            let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: command.key)
            item.keyEquivalentModifierMask = command.modifiers
            menu.addItem(item)
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        bar.addItem(item)
    }
}
