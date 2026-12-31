# Doc Lock

A suite of utilities to make life more pleasant under macOS.

Doc Lock started life as an app to keep the macOS Dock on the display of your
choice. This fixes the annoying behavior where macOS will move the Dock to a
new display whenever you push the pointer against the bottom edge of the screen.

Version 2 added the ability to snap windows into zones: divide each display into
regions and windows will automatically resize and reposition to that region when
moved. This extends the macOS ability to tile windows with much more powerful
layout options, especially when working with large external monitors.

## Build and run

Requires macOS 14 or later and the Xcode command line tools.

```sh
./build.sh            # builds build/Doc Lock.app
./build.sh install    # builds and copies it to /Applications
./build.sh dist       # builds a notarized build/DocLock-<version>.dmg
./build.sh test       # runs the tests and checks the translations
./build.sh coverage   # runs them and checks how much of the code they cover
./build.sh mutate     # checks that every condition in the logic is tested
./build.sh trial      # tries the update installer and the release build on made-up apps
open "build/Doc Lock.app"
```

The build script names the certificate it will use to sign the app. You can set
`CODESIGN_IDENTITY` to choose another one (use `-` for an ad hoc signature).

`./build.sh dist` needs more: a "Developer ID Application" certificate in your
keychain, since an ad hoc signature will not do, and notarization credentials
saved once with `xcrun notarytool store-credentials doclock-notary` (set
`NOTARY_PROFILE` to use another name). It uploads the disk image to Apple to be
notarized. See [Publishing a release](#publishing-a-release) for the rest.

NOTE: On first launch, macOS will ask for **Accessibility** access
(System Settings → Privacy & Security → Accessibility). Doc Lock needs this in
order to monitor for pointer movement, to determine which display the Dock is on,
and to move and resize the windows you snap.

## Using it

Click the padlock-on-a-display icon in the menu bar.

- **Lock Dock** toggles the lock on / off.
- **Snap Windows to Zones** toggles window snapping on / off.
- **Settings…** opens the [Settings window](#settings).
- **Check for Updates…** looks for a newer version of Doc Lock. See [Updates](#updates).
- **Quit** exits Doc Lock.

More lines appear at the top when they are of use:
- **Set Up Accessibility Access…** if necessary permissions are missing.
- **Update Available** once a newer one has been found.
- **Update Now** to fetch the newer version and install it.

Status and common issues:
- A closed padlock: the Dock is being held on its display.
- An open padlock: the Dock is not being held.
  - Lock Dock is turned off
  - Only one display is connected
  - The Dock is on another display and Doc Lock is about to move it
- A warning:
  - Doc Lock has no Accessibility access
  - The lock could not be started
  - The Dock is on the wrong display but Doc Lock cannot move it

If the Dock is pinned to a display and that display is then unplugged, Doc Lock
holds the Dock on whichever display it lands until the chosen display is reconnected.
Upon reconnection, if the lock is on, Doc Lock restores the Dock to the previously
chosen display once the Mac has been idle for a few seconds.

macOS knows each monitor by an identifier that can change when the monitor is
moved to another port or adapter. Doc Lock then recognizes the chosen display
by its maker, model and serial number.

Two monitors of the same model that report the same serial number, or none,
cannot be told apart until Doc Lock has seen them connected at the same time.
One of them connected on its own while the chosen one remains unplugged is
taken for the chosen one: e.g., the same model of monitor at home and at the
office both hold the Dock. If both monitors are connected at the same time
then they will be recognized as two distinct monitors, and only the one that
was chosen will hold the Dock.

## Settings

The **Settings…** window has five panes.

- **General**:
  - Toggle launching Doc Lock at login
  - Set how often Doc Lock checks for [updates](#updates)
  - **Copy Diagnostics** (see [Support](#support))
- **Dock**:
  - Turn the lock on or off
  - Choose which display to pin the Dock to
- **Snapping**:
  - Turn window snapping on or off
  - See [Snapping windows](#snapping-windows)
- **Zones**:
  - Choose a layout for each display
  - Open the [zone editor](#editing-zones)
  - Set the padding around snapped windows
- **About**:
  - Application version
  - License information

## Snapping windows

When dragging a window by its title bar, press the selected modifier key (Shift
by default) to show the zones. The selected zone under the cursor will be
highlighted. Let go of the mouse to move the window into that zone, which will
size and position the window into the selected zone.

Drop a window on the border between two zones and it spans both.

Full-screen windows and windows that cannot be moved or resized are left alone.
A window whose minimum size is larger than its zone will resize to its
minimum size when released.

Each display has its own layout. Preset zone layouts include:
- Halves
- Thirds
- Wide Center
- Two-Thirds and One-Third
- Grid (2 × 2)
- Top and Bottom
- None

Custom zones can be created using the [zone editor](#editing-zones).
Doc Lock tries to pick a sensible default based on the aspect ratio of the
display: a typical 16:9 monitor gets Halves, an ultrawide gets Thirds and
a display turned on its side in portrait mode gets Top and Bottom.
The selected layout is remembered for each monitor, so a monitor that is
unplugged and plugged in again gets it back, even after a restart.

The options are in the Snapping and Zones panes of the Settings window:

- **Snap while holding**: the modifier key.
- **Right or middle click toggles zones during a drag** (off by default): a
  right or middle click while dragging a window shows the zones without the
  modifier key, and another click hides them. macOS stops dragging a window
  when the right button is clicked, so from then until you let go Doc Lock
  moves the window itself. The click still reaches the app under the pointer.
- **Show zones on**: every display, or only the one under the pointer.
- **Restore a window’s size when dragged out of a zone** (on by default): a
  window dragged out of its zone gets back the size it had before it was
  snapped.
- **Put windows back when a display returns** (on by default): when a monitor
  is unplugged and plugged in again, such as a laptop leaving and returning to
  its dock, the windows that were in zones on it are put back in them. A
  snapped window is also refitted when the Dock moves to or from its display.
- **Don’t snap windows of**: apps whose windows are never snapped.
- **Space between zones** and **Space at screen edges**: the gap left between
  snapped windows and around the edge of the screen, from 0 to 32 points.

## Editing zones

**Edit Zones…** in the Zones pane of the Settings window opens the editor.
Pick a display at the top; choosing a layout in the list puts it to use on
that display straight away.

The built-in layouts cannot be changed. Click **+** to make a copy of the
selected layout, give it a name, and edit it on the canvas:

- Click a zone to split it in two, side by side. Hold Shift to split it top
  and bottom instead.
- Drag the line between zones to move it. It snaps to quarters, thirds, the
  middle and the edges of other zones.
- Right-click a zone to merge it with a neighbor that shares a whole side
  with it, or to delete it. A deleted zone leaves a gap that windows do not
  snap to.
- **Reset to One Zone** starts again from a single zone filling the display.
- **−** deletes the layout. Displays that used it go back to their default
  layout.

Note: All changes are saved as you make them.

## Updates

**Check for Updates…** checks the servers for the latest release. If it is
newer than the copy you are running, a window shows what is new in it, and
**Update Now** downloads it, verifies it, and replaces the currently installed
version.

Doc Lock also checks by itself once a day; change how often, or turn it off,
in the General pane. Nothing is downloaded or installed until you choose
**Update Now**.

An update is installed only if it is signed with the same Developer ID as
the copy you are running and it has been notarized by Apple.
See [secure_updates.md](secure_updates.md) for a full list of everything
that is checked prior to installing the update.

## How it works - the technical details

The Dock moves when it sees the pointer pushed against its edge of another
display: the bottom edge, or the left or right side if that is where the Dock
is kept. Doc Lock installs an event tap and drops mouse-moved events in a
10-point strip along that edge of every display except the chosen one (and the
one the Dock is on, if that is another), so the Dock never sees the push. Clicks
and scrolling are not touched, so anything at that edge of those screens can
still be clicked. Hover effects in that strip will not update while the lock is
on.

The Dock also comes over when something is dragged against that edge, so that it
can be dropped on the Dock. Drags are never dropped, or whatever is being
dragged would stop following the pointer. Instead, a drag in the last 2 points
before the edge is reported as being 3 points short of it, which keeps the Dock
away. The pointer itself is not moved, and the drop lands where the pointer is.

One movement is let through each time the pointer reaches a corner at either
end of a strip, so hot corners keep working. Where the corners of two displays
touch they count as one corner.

The tap is not installed when only one display is connected or when the lock is
turned off. It sees mouse events only, never the keyboard. Move the Dock to
another edge in System Settings and Doc Lock guards that edge instead.

Snapping only watches the mouse buttons and the modifier keys, and never
changes or withholds an event. It uses the Accessibility API to find the
window being dragged and to move and resize it.

### Moving the Dock

When you select a new display or turn the lock on, if the Dock is somewhere
else then Doc Lock pushes the pointer against that display's edge, the one the
Dock is kept at, for a fraction of a second, which brings the Dock over, and
then restores the pointer to its previous location.

The Dock can still get away in a few circumstances. Doc Lock then brings it back
the same way, without being asked, but takes care not to get in your way:

- It waits until there has been no input for a few seconds, and stops the
  moment the mouse moves or you scroll.
- A click made during a push is dropped, because it would land on the Dock,
  and so is a scroll, because it would scroll whatever is under the pointer at
  that edge.
- Each try that fails is followed by a longer one. After three failures in a
  row it stops trying until something changes:
  - The displays change
  - The Mac wakes or is unlocked
  - The Dock comes back by itself
  - You pick a display or turn the lock off and on
- It does not push while a mouse button is held down, the screen is locked,
  another user is active, a display is asleep or a screen saver is running, for
  a moment after the displays change, the Mac wakes or Accessibility access is
  granted, or while you are in its own menu, Settings window, zone editor or
  an alert.

## Limitations

- "Displays have separate Spaces" must be on in System Settings → Desktop &
  Dock → Mission Control. With it off, macOS keeps the Dock on the main display.
- The Dock cannot be moved to a display whose edge, the one the Dock is kept
  at, is wholly covered by another display, because there is nowhere to push
  the pointer. The menu and the Settings window say so when that display is
  chosen.
- A window gets its old size back, and is put back when its display returns,
  only if its app reports its windows' moves to the Accessibility API, as
  nearly every app does, and only while Doc Lock keeps running.
- Monitors of the same model with the same serial number, or none, are told
  apart only once they have been connected at the same time. Until then one is
  taken for the other: for the Dock, for its zone layout and for the windows
  to put back.
- **Update Now** installs only the newest release, and a release cannot be
  skipped.
- Where macOS is set to allow apps from the App Store only, it may refuse an
  update's disk image. The new version then has to be installed by hand.
- Quitting Doc Lock while it is installing an update can leave the update's
  disk image open, out of sight, until the Mac restarts.

## Languages

Doc Lock supports English, German, French, Spanish and Japanese.
To add a language, copy `Resources/de.lproj` under the new language's code
and translate the right-hand side of each line.

## Support

Email support@bytealliance.com with any questions.

**Copy Diagnostics** in the General pane of the Settings window will copy a
short record of what Doc Lock has done since it started onto your clipboard.
Paste into your message to help troubleshoot issues. This report is kept in
memory only and is never sent anywhere by itself, nor does it contain any
identifying information.

## Publishing a release

`./build.sh dist` makes the release's disk image. Besides the certificate and
the notarization credentials, it needs:

- everything it builds from to be committed;
- the ten-character team ID of your "Developer ID Application" certificate set
  as `RELEASE_TEAM` in `build.sh`. A copy of Doc Lock only takes updates
  signed by the team that signed it.

The result is `build/DocLock-<version>.dmg`, and its SHA-256 is printed last.
For **Update Now** to take it, attach it under that name to a GitHub release
that is:

- in a repository anyone can read;
- tagged with the version number, with or without a `v` before it: `v2.1` or
  `2.1`;
- published, and marked neither as a draft nor as a pre-release.

The release's description is shown in the app as the release notes. Each line
of it is shown as a line of its own, so write a paragraph or a list item on
one line.

A copy built from this code and signed with another certificate refuses the
updates published here. Set `DLUpdateFeedURL`, `DLReleasesPageURL` and
`DLDownloadsURL` in `Resources/Info.plist` to your own repository, or remove
them to leave updates out.

## Code layout

- `build.sh`: builds, signs, tests and packages the app
- `Sources/DocLock/`: the app. The logic is handed its displays, clock,
  windows and events, so it can be tested with made-up ones; the views draw;
  the rest is the calls to macOS. `build.sh` lists which file is which.
- `Tests/`: the tests, and in `Tests/Trial/` the trial of the update installer
- `Scripts/`: the icon makers, the translation check, the mutation test and
  the trials
- `Resources/`: `Info.plist` and the translations
- `icon.png`, `menu-*.svg`: the app icon and menu bar icon artwork
- `secure_updates.md`: what an update has to pass before it is installed
- `RELEASE_NOTES.md`: what is new in this version

## License

Copyright © 2026 Byte Alliance.

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE). The
license text is also bundled inside the app at
`Doc Lock.app/Contents/Resources/LICENSE`.
