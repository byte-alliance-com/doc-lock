// Copyright 2026 Byte Alliance
// SPDX-License-Identifier: Apache-2.0

import AppKit

/// The window that asks for Accessibility access and says what it is for.
/// What it says is decided in SetupModel.swift.
final class SetupWindow: NSWindowController {
    /// How wide the words may run, in points.
    static let textWidth: CGFloat = 420

    private let heading = NSTextField(labelWithString: "")
    private let body = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)
    private let stack = NSStackView()
    /// Called when the button is pressed.
    var onButton: () -> Void = {}

    init() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: Self.textWidth + 48, height: 200),
                              styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.title = "Doc Lock"
        window.isReleasedWhenClosed = false
        // Not something for macOS to bring back when Doc Lock next starts,
        // nor to keep a picture of on disk meanwhile.
        window.isRestorable = false
        super.init(window: window)

        heading.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 2)
        heading.lineBreakMode = .byWordWrapping
        heading.maximumNumberOfLines = 0
        heading.preferredMaxLayoutWidth = Self.textWidth
        body.preferredMaxLayoutWidth = Self.textWidth
        body.isSelectable = false
        button.bezelStyle = .rounded
        button.keyEquivalent = "\r"
        button.target = self
        button.action = #selector(pressed)

        [heading, body, button].forEach(stack.addArrangedSubview)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(20, after: body)
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 22, right: 24)
        stack.widthAnchor.constraint(equalToConstant: Self.textWidth + 48).isActive = true
        window.contentView = stack
    }

    required init?(coder: NSCoder) { nil }

    /// What the window says now.
    var shown: (heading: String, body: String, button: String) {
        (heading.stringValue, body.stringValue, button.title)
    }

    /// Says `content`, and fits the window to it. Bringing the window
    /// forward is left to the caller.
    func show(_ content: SetupContent) {
        heading.stringValue = content.heading
        body.stringValue = content.body.joined(separator: "\n\n")
        button.title = content.button
        stack.layoutSubtreeIfNeeded()
        window?.setContentSize(stack.fittingSize)
    }

    @objc private func pressed() {
        onButton()
    }
}
