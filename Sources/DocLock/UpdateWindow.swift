// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit

/// The window about a newer version: that there is one and what is new in
/// it, how putting it in place is coming on, and that it has been. What it
/// says is decided in Updater.swift.
final class UpdateWindow: NSWindowController, NSWindowDelegate {
    /// How wide the words may run, and how tall the part with what is new
    /// is, in points.
    static let textWidth: CGFloat = 440
    static let notesHeight: CGFloat = 220
    /// How far the words of a list stand in from its dots.
    static let itemIndent: CGFloat = 14

    private let heading = NSTextField(labelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let notes = NSTextView()
    private let scroll = NSScrollView()
    /// The spinner and, beside it, what is going on.
    private let status = NSStackView()
    private let buttons = NSStackView()
    private let stack = NSStackView()
    /// The buttons there have been, from the one the Return key presses.
    /// They are made once and used again, shown or hidden. A press of one
    /// may be what changes what the window says, and the button has to
    /// outlast its own press.
    private var made: [NSButton] = []
    /// What each button that is shown does, in the order the content gave
    /// them.
    private var actions: [UpdateAction] = []
    /// Called when a button is pressed.
    var onAction: (UpdateAction) -> Void = { _ in }
    /// Called when the window is closed, by a button or by the person.
    var onClose: () -> Void = {}

    init() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: Self.textWidth + 48, height: 200),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Doc Lock"
        window.isReleasedWhenClosed = false
        // Not something for macOS to bring back when Doc Lock next starts,
        // nor to keep a picture of on disk meanwhile.
        window.isRestorable = false
        super.init(window: window)
        window.delegate = self

        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 2)
        heading.lineBreakMode = .byWordWrapping
        heading.maximumNumberOfLines = 0
        heading.preferredMaxLayoutWidth = Self.textWidth
        detail.preferredMaxLayoutWidth = Self.textWidth
        detail.isSelectable = false
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        // What is new is someone else's words. They are shown, and can be
        // selected and copied, and that is all: nothing in them is a link,
        // and nothing can be typed or dropped among them.
        notes.isEditable = false
        notes.isSelectable = true
        notes.importsGraphics = false
        notes.isAutomaticLinkDetectionEnabled = false
        notes.drawsBackground = false
        notes.textContainerInset = NSSize(width: 6, height: 8)
        notes.isVerticallyResizable = true
        notes.isHorizontallyResizable = false
        notes.autoresizingMask = [.width]
        notes.textContainer?.widthTracksTextView = true
        scroll.documentView = notes
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.widthAnchor.constraint(equalToConstant: Self.textWidth).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: Self.notesHeight).isActive = true

        status.orientation = .horizontal
        status.alignment = .centerY
        status.spacing = 8
        [spinner, detail].forEach(status.addArrangedSubview)
        // The row of buttons is as wide as the words, and the buttons are
        // gathered at the right of it, as in a dialog.
        buttons.orientation = .horizontal
        buttons.distribution = .gravityAreas
        buttons.spacing = 12
        [heading, status, scroll, buttons].forEach(stack.addArrangedSubview)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(20, after: scroll)
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 22, right: 24)
        stack.widthAnchor.constraint(equalToConstant: Self.textWidth + 48).isActive = true
        buttons.widthAnchor.constraint(equalToConstant: Self.textWidth).isActive = true
        window.contentView = stack
    }

    required init?(coder: NSCoder) { nil }

    /// What the window says now.
    var shown: (heading: String, detail: String, notes: String, busy: Bool, buttons: [String]) {
        (heading.stringValue, status.isHidden ? "" : detail.stringValue, scroll.isHidden ? "" : notes.string, !spinner.isHidden,
         buttonViews.map(\.title))
    }

    /// The buttons that are shown, from the one the Return key presses.
    var buttonViews: [NSButton] {
        made.filter { !$0.isHidden }
    }

    /// Says `content`, and fits the window to it. Bringing the window
    /// forward is left to the caller.
    func show(_ content: UpdateContent) {
        heading.stringValue = content.heading
        detail.stringValue = content.detail
        status.isHidden = content.detail.isEmpty
        spinner.isHidden = !content.busy
        if content.busy {
            spinner.startAnimation(nil)
        } else {
            spinner.stopAnimation(nil)
        }
        notes.textStorage?.setAttributedString(Self.text(of: content.notes))
        notes.scroll(.zero)
        scroll.isHidden = content.notes.isEmpty

        actions = content.buttons.map(\.action)
        for (index, button) in content.buttons.enumerated() {
            if index == made.count {
                let view = NSButton(title: "", target: self, action: #selector(pressed(_:)))
                view.bezelStyle = .rounded
                view.tag = index
                // The first is the one the Return key presses, and stands
                // at the far right, where macOS puts that one: each one
                // after it goes to the left of those before.
                view.keyEquivalent = index == 0 ? "\r" : ""
                made.append(view)
                buttons.insertView(view, at: 0, in: .trailing)
            }
            made[index].title = button.title
        }
        for (index, view) in made.enumerated() { view.isHidden = index >= actions.count }
        buttons.isHidden = content.buttons.isEmpty
        stack.layoutSubtreeIfNeeded()
        window?.setContentSize(stack.fittingSize)
    }

    /// What is new, set out: headings in bold, and the words of a list
    /// standing in from its dots.
    static func text(of lines: [NotesLine]) -> NSAttributedString {
        let size = NSFont.systemFontSize
        let listed = NSMutableParagraphStyle()
        listed.headIndent = itemIndent
        listed.tabStops = [NSTextTab(textAlignment: .natural, location: itemIndent)]
        let text = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size),
                                                             .foregroundColor: NSColor.labelColor]
            var words = line.text
            switch line.kind {
            case .heading:
                attributes[.font] = NSFont.boldSystemFont(ofSize: size)
            case .item:
                attributes[.paragraphStyle] = listed
                words = "•\t" + words
            case .text, .space:
                break
            }
            text.append(NSAttributedString(string: (index == 0 ? "" : "\n") + words, attributes: attributes))
        }
        return text
    }

    @objc private func pressed(_ sender: NSButton) {
        // Not a button that is no longer shown.
        guard actions.indices.contains(sender.tag) else { return }
        onAction(actions[sender.tag])
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}
