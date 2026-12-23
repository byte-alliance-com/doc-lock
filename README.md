# Doc Lock

An app that keeps the macOS Dock on the display of your choice. This fixes the
annoying behavior where macOS will move the Dock to a new display whenever you
push the pointer against the bottom of the screen.

## Build and run

Requires macOS 14 or later and the Xcode command line tools.

```sh
./build.sh            # builds build/Doc Lock.app
./build.sh install    # builds and copies it to /Applications
./build.sh dist       # builds a notarized build/DocLock-<version>.dmg
./build.sh test       # runs the tests, which need no displays
open "build/Doc Lock.app"
```

The build script names the certificate it will use to sign the app. You can set
`CODESIGN_IDENTITY` to choose another one (use `-` for an ad hoc signature).

`./build.sh dist` needs more: a "Developer ID Application" certificate in your
keychain, since an ad hoc signature will not do, and notarization credentials
saved once with `xcrun notarytool store-credentials doclock-notary` (set
`NOTARY_PROFILE` to use another name). It uploads the disk image to Apple to be
notarized.

NOTE: On first launch, macOS will ask for **Accessibility** access
(System Settings → Privacy & Security → Accessibility). Doc Lock needs this in
order to monitor for pointer movement and to determine which display the Dock is on.

## Using it

Click the padlock-on-a-display icon in the menu bar.

- **Lock Dock** toggles the lock on / off.
- **Keep Dock On** lists the connected displays. Pick the display where you want
  the Dock and Doc Lock moves the Dock there and pins it when Lock Dock is on.
- **Launch at Login** starts Doc Lock when you log in.
- **About...** shows the version.

The menu bar icon provides status at a quick glance. The first line of the menu
will give you a status description with more details:

- A closed padlock: the Dock is being held on its display.
- An open padlock: the Dock is not being held.
  - Lock Dock is turned off
  - Only one display is connected
  - The Dock is on the left/right edge of the display
  - The Dock is on another display and Doc Lock is about to move it
- A warning:
  - Doc Lock has no Accessibility access
  - The lock could not be started
  - The Dock is on the wrong display but Doc Lock cannot move it

If the chosen display is unplugged, Doc Lock holds the Dock wherever it lands until
the chosen display is reconnected. Upon reconnection, if the lock is on, Doc
Lock restores the Dock to the previously chosen display once the Mac has been
idle for a few seconds.

## How it works

The Dock moves when it sees the pointer pushed against the bottom edge of
another display. Doc Lock installs an event tap and drops mouse-moved events in a
10-point strip along the bottom of every display except the chosen one (and the
one the Dock is on, if that is another), so the Dock never sees the push. Clicks
and scrolling are not touched, so anything at the bottom of those screens can
still be clicked. Hover effects in that strip will not update while the lock is
on.

The Dock also comes over when something is dragged against that edge, so that it
can be dropped on the Dock. Drags are never dropped, or whatever is being
dragged would stop following the pointer. Instead, a drag in the last 2 points
above the edge is reported as being 3 points above it, which keeps the Dock
away. The pointer itself is not moved, and the drop lands where the pointer is.

One movement is let through each time the pointer reaches a bottom corner, so
hot corners keep working. Where the corners of two displays touch they count as
one corner.

The tap is not installed when only one display is connected, when the lock is
turned off, or when the Dock is positions on the left or right of the display.

### Moving the Dock

When you select a new display or turn the lock on, if the Dock is somewhere
else then Doc Lock pushes the pointer against that display's bottom edge for
a fraction of a second, which brings the Dock over, and then restores the
pointer to its previous location.

The Dock can still get away in a few circumstances. Doc Lock then brings it back
the same way, without being asked, but takes care not to get in your way:

- It waits until there has been no input for a few seconds, and stops the
  moment the mouse moves or you scroll.
- A click made during any push is dropped, because it would land on the Dock,
  and the push stops. Likewise, a scroll begun during a push is dropped,
  because it would scroll whatever is under the pointer at that edge.
- Each try that fails is followed by a longer one. After three failures in a
  row it stops trying until something changes:
  - The displays change
  - The Mac wakes or is unlocked
  - The Dock comes back by itself
  - You pick a display or turn the lock off and on
- It does not push while a mouse button is held down, the screen is locked,
  another user is active, a display is asleep or a screen saver is running, for
  a moment after the displays change, the Mac wakes or Accessibility access is
  granted, or while its own menu, About panel or an alert is open.

## Limitations

- Only a Dock positioned at the bottom of the screen is handled.
- "Displays have separate Spaces" must be on in System Settings → Desktop &
  Dock → Mission Control. With it off, macOS keeps the Dock on the main display.
- The Dock cannot be moved to a display whose whole bottom edge is covered by
  another display, because there is nowhere to push the pointer. The menu says
  so when that display is chosen.

## Support

Email support@bytealliance.com.

## Layout

- `build.sh`: builds, signs, tests and packages the app
- `Resources/Info.plist`: the app's name, identifier and version
- `Sources/DocLock/main.swift`: starts the app
- `Sources/DocLock/DockGuard.swift`: the event tap and the Dock-summoning push
- `Sources/DocLock/Geometry.swift`: which display the Dock is on, guard strips and their corners, and where a drag against the edge is reported
- `Sources/DocLock/RetryPolicy.swift`: how often and how hard to try moving the Dock
- `Sources/DocLock/Displays.swift`: the list of connected displays
- `Sources/DocLock/DockLocator.swift`: finds the Dock through the Accessibility API
- `Sources/DocLock/AppDelegate.swift`: menu bar item, menu, settings, About panel, and deciding when to move the Dock
- `Tests/main.swift`: tests for `Geometry.swift` and `RetryPolicy.swift` against made-up display layouts
- `icon.png`: the app icon artwork
- `menu-locked.svg`, `menu-unlocked.svg`, `menu-attention.svg`: the menu bar icon artwork
- `Scripts/make-menu-icons.swift`: turns that artwork into menu-bar-sized images
- `Scripts/make-icon.swift`: turns `icon.png` into the app icon, cutting away its white background

## License

Copyright © 2026 Byte Alliance.

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE). The
license text is also bundled inside the app at
`Doc Lock.app/Contents/Resources/LICENSE`.
