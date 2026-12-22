# Doc Lock

An app that keeps the macOS Dock on the monitor of your choice. This fixes
the annoying behavior of macOS of moving the dock to a new display whenever you
push the pointer against the bottom of the screen.

## Build and run

Requires macOS 14 or later and the Xcode command line tools.

```sh
./build.sh            # builds build/Doc Lock.app
./build.sh install    # builds and copies it to /Applications
./build.sh dist       # builds a notarized build/DocLock-<version>.dmg
open "build/Doc Lock.app"
```

On first launch macOS asks for **Accessibility** access (System Settings →
Privacy & Security → Accessibility). Doc Lock needs it to watch pointer movement
and to find out which display the Dock is on.

## Using it

Click the padlock-on-a-display icon in the menu bar.

- **Lock Dock** toggles the lock on / off. The icon shows a closed or open padlock.
- **Keep Dock On** lists the connected displays. Pick the display where you want
  the dock and Doc Lock moves the Dock there and holds it.
- **Launch at Login** starts Doc Lock when you log in.
- **About...** shows the version.

If the chosen display is unplugged, Doc Lock holds the Dock wherever it lands and
goes back to the chosen display when it returns.

## How it works

The Dock moves when it sees the pointer pushed against the bottom edge of
another display. Doc Lock installs an event tap and drops mouse-moved events in a
10-point strip along the bottom of every display except the chosen one, so the
Dock never sees the push. Clicks and drags are not touched, so anything at the
bottom of those screens can still be clicked. Hover effects in that strip will
not update while the lock is on.

When you select a new display, Doc Lock will briefly push the pointer against
that display's bottom edge itself until the dock relocates and then restore the
pointer to its previous location.

The tap is not installed when only one display is connected.

## Limitations

- Only a Dock positioned at the bottom of the screen is handled.
- "Displays have separate Spaces" must be on in System Settings → Desktop &
  Dock → Mission Control. With it off, macOS keeps the Dock on the main display.

## Support

Email support@bytealliance.com.

## Layout

- `Sources/DocLock/DockGuard.swift`: the event tap and the Dock-summoning push
- `Sources/DocLock/Displays.swift`: display list and guard-strip geometry
- `Sources/DocLock/DockLocator.swift`: finds the Dock through the Accessibility API
- `Sources/DocLock/AppDelegate.swift`: menu bar item, menu, settings, About panel
- `icon.png`: the app icon artwork
- `menu-locked.svg`, `menu-unlocked.svg`, `menu-attention.svg`: the menu bar icon artwork
- `Scripts/make-menu-icons.swift`: turns that artwork into menu-bar-sized images
- `Scripts/make-icon.swift`: turns `icon.png` into the app icon, cutting away its white background

## License

Copyright © 2026 Byte Alliance.

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE). The
license text is also bundled inside the app at
`Doc Lock.app/Contents/Resources/LICENSE`.
